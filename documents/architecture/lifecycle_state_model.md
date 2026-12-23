# Lifecycle State Model

**Status**: Authoritative source
**Supersedes**: lifecycle-state claims embedded in provider and demo narratives
**Referenced by**: [documents index](../README.md), [readiness](readiness.md), [durable state](durable_state.md), [cluster lifecycle](../engineering/cluster_lifecycle.md), [harness workflow](harness_workflow.md)

> **Purpose**: Describe the implemented plan, authority, ownership, recovery, and closure boundaries, with
> the owning source modules providing the exact types and signatures.

## TL;DR

One admitted project plan determines forward execution, topology, snapshot membership, and reverse traversal.
The root process owns the durable lifecycle state. Children receive authenticated, bounded grants for their
local work and return observations; they receive no protected store, signing key, journal, or command authority.
Readiness, ownership, and closure are opaque evidence produced by the boundary that verifies them.

Production and each generative Harness run have distinct scope indices. Plan, frame, resource, operation,
broker generation, fence, and record version are retained at the boundaries where they authorize effects.
Stable serialized bytes identify state for verification; they cannot reconstruct those authorities by themselves.

The [development-plan index](../../DEVELOPMENT_PLAN/README.md) owns phase status and dated gate evidence.
[Ownership invariant](ownership_invariant.md) defines the four clauses every managed backend must hold.
[Composition methodology](composition_methodology.md) explains how a project authors the plan.

## Current Status

The root coordinator drives public Production and Harness lifecycle commands, authenticated forward descent,
child-first reverse traversal, failed-Up unwind, recovery, and terminal closure. The implementation is split
by authority ownership:

| Boundary | Source owner | Retained evidence |
|---|---|---|
| Plan admission and projections | ProjectPlan (`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/ProjectPlan.hs`) | Exact scope, finalized specification, configuration, canonical root, and plan |
| Installed identity and invocation | Authority (`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Authority.hs`) | Installed executable, protected-store origin, live root, and closed verb |
| Mode, lease, recovery, and migration | Lifecycle.Mode (`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`) | Project/store/epoch, snapshot and lease versions, exact recovery lineage |
| Journals, sessions, fences, and receipts | Lifecycle.Session (`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Session.hs`) | Exact operation, broker generation, journal version, and terminal state |
| Root command entry | Command.LifecycleEntry (`core/hostbootstrap-core/src/HostBootstrap/Command/LifecycleEntry.hs`) | One root store, admitted plan and catalog, and verb-specific terminal continuation |
| Recursive catalog | Lifecycle.RootedPlan (`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/RootedPlan.hs`) | Exact parent/child edges and independently reproducible child plans |
| Rooted execution | Lifecycle.Rooted (`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Rooted.hs`) | Catalog-selected sessions, signed grants, observations, and receipt order |
| Reverse traversal | Teardown (`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Teardown.hs`) | Same-plan reverse forest and complete settlement evidence |
| Durable multi-record publication | Lifecycle.Transaction (`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Transaction.hs`) | Canonical target roles, exact predecessors, and idempotent successors |

Catalog construction refuses a root authority whose broker epoch differs from the retained root plan.

The linked modules are the signature reference. This document describes their contracts without maintaining
a second set of illustrative signatures that can drift from the compiled API.

The descriptive reconciler-refusal types have one declaration home in the private
reconcile-error-internal leaf library. Public Reconcile reexports the same
constructors and selectors. Private policy can share these values without importing
the main library; the vocabulary depends only on base and text and carries no
plan, ownership, lifecycle or effect authority.

Direct Colima derives its local profile, 128-bit namespace key and home path through
the private Backend.Names policy. The admitted project, lifecycle profile, provider
resource/frame and canonical plan root all contribute to the domain-separated digest.
Production and separate Harness runs have separate keys and projected homes. The
public profile predicate delegates to the same project validator; the shared default
profile returns the production Conflict detail. Full key lineage in the protected
stage refuses a short-profile collision instead of adopting the other scope. These
pure projections grant no effect authority; the prepared public adapter still binds
them to its admitted plan, budget and closed backend.

Root command entry carries the original executable-verified `InstalledProjectIdentity` from Command
through the private Entry brackets into `authorizeRootProject`. Before reserving an invocation, the
gate compares its name with the retained root project and uses that verified name for the existing
plan and snapshot project checks. A mismatch returns `AuthorityStoreNotOurs` without consuming the
invocation; the scope, plan, frame, broker, verb and phase indices remain attached to their evidence.
The same identity continues into the Session reservation bridge under its one protected entry.
Live journal/source/current-cursor checks precede the leaf comparison and one-use reservation;
recorded project text cannot supply its own independent comparator.

The provider-wall reservation retains its gate's plan, operation, session, fence, attempt and journal
version. `preparePlanOwnedProviderWallCall` compares the reservation's recorded plan digest and
provider operation key with the exact supplied plan and provider resource before preparing a wall call.
Two provider operations with the same fence cannot use each other's reservation. The reservation's
constructor remains hidden and every type index is nominal; its gate admission still has the producer
boundary described below.

These boundaries fall short of the contracts below:

- The recoverable-open map (see [Cross-process authority handoff](#cross-process-authority-handoff)) discards a
  compare-and-swap store failure and reports it as a token or map conflict. The
  [recursive-lifecycle-command phase](../../DEVELOPMENT_PLAN/phase-17-recursive-lifecycle-command.md) owns this
  gap.

## Plan and operation algebra

`StepPlan` is the validated authoring graph. Scope finalization joins a project's codec, service registry,
plan builder, and child projector into one `FinalizedProjectSpec`. `withProjectPlan` admits that specification,
its validated configuration, canonical root, and lifecycle profile together and generates a fresh plan identity.
A recovered plan instead reproduces the exact persisted snapshot under a verified recovered profile.

Generic budget admission reads the optional `BudgetCfg` resource projection from that plan's retained
validated configuration. It carries the same plan indices through fit, partition, slice and prepared-wall
planning; it accepts no separate envelope and grants no provider mutation authority. The
[resource-budgeting guide](../engineering/resource_budgeting.md) owns this planning contract and its
current production-adoption boundary.

Reconstruction and independent-input refinement are pure joins. Their mismatch diagnostic reports the
recovered profile's expected specification/configuration digest followed by the candidate's observed
digest. Successful reconstruction retains the existing local plan identity and exact persisted bytes.

`withRecoveredProductionLifecycleProfile` purely checks the retained project's name, store identity,
epoch coordinates, canonical bytes and binding evidence from one Open package. Its profile retains the
admitted local plan identity. The bridge checks supplied evidence; the protected opener establishes
that evidence against the store before this pure join.

The single `PlannedResource` representation and its seven resource-family tags live in
`Plan.Resource` (`core/hostbootstrap-core/internal/plan-resource/HostBootstrap/Plan/Resource.hs`),
inside the Cabal-private `plan-resource-internal` library. That leaf depends only on `base` and `text`.
It retains the plan digest, operation key, and frame, with all five identity indices nominal.
`Lifecycle.Plan` (`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs`) owns validated-graph
projection, resource minting, and the readers; public facades re-export the same opaque identity.

The admitted `ProjectPlan` derives its non-empty forward order, topology, stable snapshot, and verb-indexed
reverse projection from one representation. It rejects duplicate or missing keys, inconsistent edges,
non-contiguous frame segments, and invalid descent structure before execution. `withCurrentFrame` joins the
plan-derived topology to the descriptive binary context and generates matching frame evidence. Decoded
context fields alone grant no lifecycle authority.

Canonical snapshot format 10 frames the exact root with a big-endian 64-bit byte count and big-endian
32-bit `Char` code points. The kernel exports `IndexedPlanSnapshot` abstractly; the public stable view
is descriptive. Existing-bound structural refusal preserves the snapshot record key and kernel reason
in `ModeMalformedCanonicalSnapshot`, before callbacks or protected-record mutation. Structural
admission accepts only an absolute root. Reconciliation consumes that same admitted `ProjectPlan`;
the plan kernel alone owns the canonical encoder.

Provider probe descriptions are included in each step's canonical bytes. They describe the target and
grant no authority or readiness evidence. Version 9 snapshots are refused before callbacks or protected
record mutation; they are not silently reinterpreted as version 10.
Canonical snapshot version 11 records each descent with its destination frame, so configless recovery reads
the parent edges directly and refuses conflicting parents, undeclared destinations, cycles, and a root that
has a parent. Version 10 remains admitted for recovery and keeps its linear interpretation.
Recovery therefore keeps a shared parent for any number of child frames, independent of step order: two
destinations declared from one frame both recover that frame as their parent, and a frame named as the
destination of two different frames refuses as having conflicting parents. The forest driver walks the
retained edges in postorder, settling each child before its parent even if a step in the child is listed
earlier in the snapshot. The step algebra accepts each `descendsTo` destination under its declared parent
and requires exactly one incoming edge for each child. `descendsVia` keeps the inferred linear destination.
The plan derives topology and canonical snapshot rows from those same edges. Immediate projection selects
the exact child under the supplied parent and carries that edge's lift. Linear plans keep their canonical
encoding, including an explicitly retained empty child frame.
The rooted catalog retains a separate root-relative path and composed lift for each child. Teardown visits
sibling subtrees in reverse admission order and settles each child before releasing its parent.
The public operator entry admits sibling plans through the same topology. Public Up visits the declared
sibling routes in order, and Destroy settles the reverse sibling order before the parent releases.
The bare live-gate plan supplies its Direct provider description to both the plan declaration and
the backend constructor, so the recorded target and the target used for provisioning share one source.
The demo's root VM plan likewise retains the selected Incus, Lima, or WSL2 target and its canonical
host root. Its VM action checks the retained description against its selected provider and configuration
before provisioning, and constructs the backend from the admitted description. Child-local plans are
independently projected in their own frames and do not reconstruct the host-only target.
For the demo Direct route, the root plan declares the canonical root and configured base image;
the reservation checks the host's selected image and constructs its backend from that declaration.

Share probe descriptions retain the exact host and guest paths as plan data; they do not themselves
establish a share identity or readiness.

For a root provider observation, the backend derives the owner from the admitted plan, resource, and
generation in the exact current protected record, then independently observes the described provider.
It retains the native identity and can recheck that identity and the protected record. This observation
does not itself grant a lifecycle operation; grant-time integration remains a separate plan obligation.

The worked demo's copy-source node declares its share probe from the same planned share its backend uses: the
profile's durable root under the canonical project root and the selected provider's guest projection of it.
The copy-source executor recomputes that share and refuses a declaration naming any other host or guest path.
The same node declares its guest alias: the stable Docker-visible alias path and its link target, which plan
admission requires to be that share's guest path. The root recovers the declaration only from the exact alias
probe identity, and the executor refuses any alias declaration other than the one its backend reconciles.
A root alias observation takes the alias, its share, the share's provider and the guest frame from that plan,
requires the exact alias and share records to be current on both sides of the guest call, and ships the
read-only symbolic-link observation to the plan-described guest frame. It reports only the identity the
guest's record bound; a replaced or removed link refuses and is not repaired, and a Direct provider has no
guest alias frame.

A root share observation reconstructs the provider and share binding from the same admitted plan and the
exact current provider and share records, then observes the host source, the provider, and the guest target
without preparing a mutation. Incus and guest-VM observations reenter an existing provider store and
directory lease and refuse rather than create either. Host/guest correspondence comes from the provider's
own configuration or mount: the Incus share device, the one writable Lima mount whose location is the
declared host source and whose mount point is the guest target, or the WSL2 DrvFs mount of the host source's
drive. A guest is sampled only while its owned instance is observed running, so a stopped guest is refused
rather than started; WSL2 is observed in its running-distribution listing before each guest command.
The forward root coordinator observes the root plan's own declared share this way before every child-frame
grant: `observePlannedRootShare` derives the share identity from the plan's copy-source node, reads the exact
provider and share records from the protected store at that moment, and a missing, foreign, released or
unready share refuses the grant. A plan that declares no share is unaffected. After the share, the same gate
observes each guest alias the plan declares: the alias identities come from the plan's own alias probes, the
alias and share records are read at that moment, and a missing, replaced or removed alias refuses the grant.
A root Docker observation accepts only a Docker resource of the admitted plan in the root's own frame, requires
its record to be current around the daemon query, and takes the daemon identity from one bounded line; a
Docker resource in a child frame is behind that frame's boundary and is refused rather than observed.
Across that boundary the frame holding a cluster answers one closed, read-only object request: the cluster's
state directory and name and one workload's namespace, kind and name. It derives the kubeconfig from the
cluster's own state, applies nothing, and reports only the object's UID and resource version.
A frame with `kubectl` queries through that kubeconfig. A provider guest has only the container engine, so there the
query runs in the cluster's own control-plane node, with the node's administrator kubeconfig.
The object-store node declares that object in the admitted plan: the cluster's state directory as the provider
guest sees it, the cluster's name, and the `object-store` Deployment's namespace, kind and name, which the root
recovers only from the exact object-store identity. The registry node declares its `registry` Deployment the same way, and the cluster node declares its
`kube-system` namespace, whose UID the cluster's own API server assigned at creation and so identifies the cluster. The
chart node declares one workload its admitted chart lists among its effects, in the chart's namespace. Before every child grant
the root observes each cluster, object store, registry and chart workload the granted node depends on, through the route its own plan's share provider fixes: shipped to that provider's
guest, or read in the root's own frame. The cluster and the registry have managed records, which must be current and
unreleased on both sides of the query, and a recheck refuses a changed UID or resource version. The object store and
the chart workload have no managed record, so for them the cluster's answer for the declared object is the whole
observation. An undeclared store behind a guest frame is refused.
A Direct host descends only into a container, whose paths the root cannot name, so on a plan with an admitted Direct
provider the root reads objects of its own frame only. The Direct chain declares one object, its registry Deployment,
at the cluster's state directory as its container sees it; the root does not read it, and the reverse that releases the
registry record runs in that container. The chain's other cluster workloads declare none and are left to their nodes'
readiness probes.
A child reverse releases an owned registry record only after removing the Deployment that the retained plan declares
for `project:deploy-registry`, holding the hosting cluster's lock: the delete succeeds, or the cluster has no node left.
A VM chain's declaration names the state directory as the provider guest sees it, and the container running the reverse
mounts it elsewhere. Where the declared directory is absent in the executing frame, the release uses that frame's own
state directory for the same cluster name, resolved as the cluster's release resolves it from the retained plan.
Otherwise the record stays owned; the live reverse reports the node retained and goes on, and a recovered batch stops.
The root, on the release of `core:deploy-kind` in a frame, also releases the owned records of the operations that retain
a cluster object in that frame, because the cluster's deletion removed them. A recovered batch releases the cluster before
the registry, so the registry's proof of removal holds there. A preserved step's own resource, such as the Docker daemon's,
is no member of a recovered record set; its record is only ever succeeded by a newer start. The set's verifier passes
over exactly that record: the `core:ensure-docker` coordinate under the daemon adapter, owned by a step the snapshot
preserves. Every other unexpected record refuses the set.
A declared empty terminal frame has no grant to prepare. The root proves from its own catalog that the exact
selected frame has no node and no descent and opens it already `settled`; the frame then closes, and the forward
report kernel accepts completion only from that root-issued stage.
Each grant is then prepared against the node's plan-derived prerequisites, its resource dependencies and itself.
The node's own released record is not one of them, because that is what a destroy leaves and the settlement
decides its replacement: a strictly newer generation, or for a resource whose generation cannot advance (a cluster,
provider, share or guest alias), the same generation and operation
([rationale](../../DEVELOPMENT_PLAN/rationale.md#a-recreated-resource-reacquires-its-released-record-at-its-stable-generation)).
A released dependency still refuses. The others are
rechecked against the root's retained or current rows in the protected entry that publishes Unknown; a root
refusal there closes the frame's operation session and answers with the signed refusal, so failed-Up cleanup
still opens.

An executing step receives `StepExecution`, containing its own operation identity and validated dependency
prefix. Its own and projected prepared gates come from the interpreter's journal admission. A step cannot
choose an unrelated plan operation or replace its dependency set with caller-supplied observations.
The private root plan projection derives resource coordinates from the admitted node: ordinary resources
use their resource-bearing prefix, chart workloads select their declared cluster, and provider guest aliases
select their declared durable share. A provider declaration can place its resource in the immediate child
frame. The coordinates identify the same resource whether it already exists or is newly acquired; they do
not establish its current existence or readiness. The execution package carries the same admitted resource
identities, kinds and frames, so local descriptor construction and resource lookup include declared
project providers. A private root probe identity binds the plan digest, resource frame, operation and
closed resource family, including the synthetic alias and chart workload. The family is a typed case for
root-side dispatch, not a caller-supplied string; it is descriptive and cannot itself prove readiness or
authorize a grant. For a chart workload, the root can reconstruct the declared workload and cluster
inputs from that identity and the same admitted plan; this reconstruction does not observe the cluster.
The root can derive the complete ordered prerequisite identity set from the admitted node and select
retained protected observations without accepting raw coordinates. Separately, the journal preparation
entry can recheck prerequisite ownership and physical record versions. Grant preparation has not yet
adopted the plan-derived selection, and neither selection establishes that a backend is ready. Root-owned
backend probes, backend conditional versions and their adoption at grant preparation remain outstanding.
`withPreparedOperation` traverses the resource-bearing prefix and runs its registered probes
inside preparation. The in-VM Docker daemon is the one member that carries no precondition edge: the image
build holds it through a polled `Ready`, and no later node seals it. The sealed set is an implementation detail, not an argument a caller can retain
and present later.

`withPreparedZeroDependencyOperation` and `withPreparedZeroDependencyPhaseTransition` are pure entries
for descriptors with no dependencies. They derive the empty set internally, accept no retained set,
and refuse a descriptor that declares any edge. No dependency probe IO is needed in this branch. The
phase entry also preserves the managed receipt and transition checks. Provider start, provision and
phase callers and the existing Colima cleanup caller use these explicit zero-edge paths.

`withPreparedOperation` validates the gate's plan, operation, attempt and journal version before
running any dependency probe. It owns the traversal of the descriptor's complete ordered snapshot and
jointly returns the matching prepared pair only after every required observation succeeds. Missing or
duplicate members and failed observations refuse without delivering the pair. Chart and provider-share
preparation use the same fresh implementation, with one probe per required member and no earlier sealed set.

Generic `withPreparedPhaseTransition` takes a snapshot in IO and validates its exact managed receipt and
transition before canonical operation preparation. It retains full nonempty-dependency capability;
the pure zero-edge entry does not replace it. Cluster and guest-alias preparation pass their actual
complete snapshots directly. The traversal and empty-set producers are private, so callers cannot
retain an authoritative set outside preparation.

`completePreparedPhaseTransition` is the sole public producer of `PhaseAdvance`. It consumes that
opaque prepared package, retains its matched handle/receipt/transition, checks the observed generation
and yields the target-phase handle and receipt. The generation-check helper is module-private.
Completion is pure; the supplied gate's journal admission and phase/call binding belong to its producer.
The separately owned public gate-producer gap remains recorded in [Current Status](#current-status).

Provider-share preparation also uses the canonical operation entry. The precondition-set type and
its representation remain private to preparation; the public surface consists of the generic fresh
operation/phase family and the explicit pure zero-edge operation/phase family.

## Opaque capabilities

Provider-bound execution retains one strong backend and one managed Running provider. Its producer
checks the ownership receipt and compares the origin resource key, generation, semantic fingerprint,
and backend realization before entering the continuation. A mismatch returns the corresponding complete
`ConflictDetail` without running a provider command. The bound route retains the resolved tools;
Incus guest execution checks UUID and nonce around the guest command, and Direct has no guest route.

A consumer reports one generation for its provider, the provider's durable share and the guest alias for every
incarnation. The owner claim stamped on the instance and the share's binding are minted from that generation, so a
retained provider that a later `up` observes at another generation is refused as under another claim. The prepared gate's
fence is not that generation: it rotates whenever a later lifecycle command fences the permits of a session of the plan
that is still open, which the next `down` does.

A guest-alias declaration requires canonical absolute POSIX paths. The alias cannot equal or be a
segment-wise ancestor of its target, or lie at or beneath the target's alias authority directory.
Preparation joins the strong alias backend's provider generation, the provider-derived managed share,
and the alias plan digest before probing the share. Any mismatch returns its complete conflict
without entering the probe or continuation; a failed fresh share probe prevents sealing the call.

The node alias route receives planned resources and managed handles from its caller and compares
their keys before deriving its declared projection. It takes the projected gate once; preparation
owns generation/origin/plan agreement and the fresh share probe. The node supplies no prior commit
proof, so a retained recorded link settles Repaired. Private alias observations carry ownership
outcomes; settlement obtains generation from its prepared handle, while the indexed result retains
only descriptive generation metadata for its public view.


The lifecycle and reconcile modules keep constructors for handles, readiness, ownership receipts, prepared
operations, and settlement evidence private. Nominal roles prevent coercion across scope, plan, frame,
resource, and broker identities. Rank-2 continuations contain newly introduced identities.

Production preparation takes its dependency evidence from backend reprobes: the `DependencyProbe` registered
for each member — `runningProviderDependencyReprobe`, `providerShareDependencyReprobe`, or
`reprobeClusterReadiness` — runs again inside `withOperationPreconditions`; for a cluster, a different
control-plane or worker container identity is a conflict rather than a retryable not-ready result. `Ready` is
plan/resource/dependency-indexed evidence minted by `awaitPlanReady` from a closed backend `Probe`; polling is
bounded and classifies ready, retryable not-ready, failure, conflict, and unsupported behavior explicitly. That
`Ready` path has no production caller. Its successful `BackendReady` report supplies the generation and
versions, with zero versions refused before `Ready` is constructed. Probe construction and observation
live in the Cabal-private readiness kernel, which shares the single planned-resource identity. Public
`Readiness` specializes its generic-config probe to `HostConfig` and retains the polling and validation.
Dependency probes have a nominal readiness index and retain their runtime kind. Public producers require
backend-minted evidence, and traversal refuses an absent or different kind on a readiness-bearing edge;
[readiness](readiness.md#current-status) describes the producers.
`ObservedReady` is descriptive compatibility evidence and is not accepted as plan-indexed authority.

Managed provider, share, cluster, and guest-alias wrappers retain their backend origin. The prepared adapter
consumes the matching gate, current handle, and matched dependency observations; settlement verifies that the returned
observation belongs to that exact operation. A readiness value or receipt from another backend cannot be
substituted merely because its fields would have the same shape.

`discoverProvider` mints `ProviderCapability` only from a matching managed Running handle and its
bound executor. The opaque capability retains that handle, the selected provider and the complete
discovery report. Its accessors expose provider kind, discovery, the managed handle's runtime
`Word64` generation and lift context. Scope, plan, provider, backend and fresh capability indices
remain nominal; the fresh capability identity is contained by the rank-2 continuation.

The capability carries no guest executor or arbitrary argv runner. The narrower strong alias backend
takes its retained lift context to reach the provider frame. This descriptive capability does not
replace prepared mutation authority or the alias backend's ownership checks.

Some convenience actions return `IO ()` and the demo's `changed` wrapper reports only that they returned.
That wrapper does not claim idempotence, ownership, or readiness. Managed effects and destructive release
still pass through their prepared adapters and exact settlement evidence. The effect-indexed service DSL
is a separate, stricter handler boundary described in [composition methodology](composition_methodology.md).

## Ownership and idempotence

The four ownership clauses are exclusive entry, a durable origin record, binding to the created object's
identity, and conditional release of that same identity. The [ownership seam](ownership_seam.md) supplies
POSIX and Windows primitives and ships transactions to the frame that owns an object. A pathname, successful
probe, conventional resource name, or observed absence does not by itself satisfy the clauses.

`ReconcileResult` separates a managed handle, its ownership receipt, and `ChangeView` from an unmanaged
foreign observation. In ordinary reconciliation, `BackendCreated` accepts a positive newly created
generation, which may differ from the observed handle's generation, and retains it in both the managed
handle and receipt. Zero refuses. Repair and adoption keep the exact observed generation; a replacement
requires a fresh observation rather than being treated as the same managed resource. Phase verification
then compares its supplied generation with the managed handle's retained generation.

`PriorCommitProof` comes from a verified `Committed` or `AdoptionCommitted` journal record.
`completePreparedUnchanged` rechecks the exact preparation, resource key, generation, and receipt operation
before returning `Unchanged`; intent and observed-only records cannot establish that prior commit.

The resource carrier keeps canonical settlement bytes and their expected predecessor beside in-process
managed evidence. The root writes the exact resource member before acknowledging its operation journal.
Fresh publication requires absence; exact post-write retry converges; a phase or release transition requires
the byte-identical predecessor at the next version. Release retains a tombstone rather than erasing the
stable membership that recovery needs.

`VerifiedResourceRecordBundle` verifies one canonical member's plan, frame, resource, generation, operation,
record version, phase, adapter revision, and disposition. Owned and released members have disjoint folds.
`VerifiedResourceRecordSet` independently reads the protected namespace and compares complete, duplicate-free
membership against the bound snapshot. Missing, extra, malformed, or wrongly bound members refuse the set, apart from
the preserved Docker daemon's own record, which is no member.

`withPlannedReboundManagedResourceEvidence` takes the rebound resource kind and identity from its
`PlannedResource` and preserves the observed generation and observation version. Its receipt passes through
`rebindOwnershipReceipt`, whose runtime key and generation comparisons protect that cross-identity bridge.
A receipt recovered from a verified durable bundle can name another generation of the same planned resource
and must pass the same checks. Shared nominal identity fixes a resource's key; receipt-key refusal is
therefore exercised through the cross-identity public bridges, not a fabricated different key at the same
identity.

Every receipt producer rejects an empty operation at its ingress, including durable resource-record
rendering/parsing and persisted-journal verification. Receipt validation compares key and generation; it
does not repeat an unreachable empty-operation check. The planned rebinding bridge preserves the handle's existing phase. The dependency owner supplies
sealed phase authority only after a fresh package probe; running-provider recovery checks the actual
native observation separately from the already checked logical package generation. The
[host providers phase](../../DEVELOPMENT_PLAN/phase-15-host-providers-and-the-lift.md) records the
phase-specific recovery and its negative-client and runtime validation.

## Sessions, fences, and terminal acknowledgement

This page is the architectural home of the session, journal, fence, prepare, and terminal-acknowledgement
protocol that every lifecycle invocation runs; Lifecycle.Session (`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Session.hs`)
implements it, and [harness workflow](harness_workflow.md) summarizes what the Harness path relies on.

| Term | Meaning |
|---|---|
| Broker generation | The `BrokerEpoch` of one root invocation's broker, allocated from the installed project's protected monotonic counter. A session record names the generation it was opened under, and recovery reopens a recorded generation only while it is still the allocated one (see [Recovery and migration](#recovery-and-migration)) |
| Fence epoch | A `FenceEpoch`, produced only by a durable `FenceObserved` record reached through `FenceIntentRecorded` and `FenceOutcomeUnknown`. A crash between records resumes the same proposed epoch; rotation proposes the next epoch only from the current observed one, and a permit issued under a superseded fence is refused |
| Project journal state | `OpenProject` admits sessions and plan-revision recovery; `ClosingProject` carries a positive Closing epoch and admits only the close of that epoch; `ClosedProject` admits nothing |
| Closing epoch | The positive value `beginClosingProject` writes when it moves the journal from Open to Closing against the caller's exact permit version. Resuming the same persisted epoch is idempotent; a different epoch is refused as a second close |

**Fence establishment and rotation.** The persisted protocol is
`FenceIntentRecorded` → `FenceOutcomeUnknown` → `FenceObserved`. Resuming either unsettled phase uses
its recorded epoch; a different positive caller proposal cannot replace it. Re-establishment over an
observed record returns that observed epoch. `currentFence` yields a token only from `FenceObserved`;
it returns `SessionFenceUnsettled` naming either unsettled phase, or `SessionFenceMissing` naming a plan
with no fence record.

Rotation advances the retained epoch and refuses its maximum `Word64` value with `SessionFenceInvalid`
instead of wrapping to zero, preserving the refused fence record. `fenceOldPermits` first completes an
unsettled establishment at its persisted epoch, then rotates it; another successful call rotates again.
A prepare presenting the superseded token returns `SessionFenceSuperseded` with the presented and live
epochs. An unsettled live fence refuses prepare before its operation record changes.

`FenceEpoch scope planId` and `OldPermitsFenced scope planId` have nominal scope and plan parameters
and private constructors. Neither a held token nor a held fence set can be re-indexed through `coerce`.
`currentFence`, `establishInitialFence`, `rotateFence` and `fenceOldPermits` take an actual
`ProjectPermit scope planId`, read its privately retained journal coordinate and return values at its
indices. The permit retains that coordinate alongside its transaction version without a public digest
reader. This binds outputs to the supplied witness; it does not authenticate an admitted `ProjectPlan`
or make permit indices generative. The fence set, verified session manifest, and recovery interpretation
carry the same protected-entry index. The admitted current broker adds a nominal broker-generation index.

Recovery obtains its internal permit by opening the project journal before fencing. An Open/Idle
journal is read-only; absent state creates coordinator/project bookkeeping, and published Applying
targets are redone before fencing enumerates outstanding operations. Closing, corrupt or unreadable
state can refuse before fence mutation. That administrative pre-open calls no session-allocation or prepare API,
interpreter or backend; redo can materialize already-published operation/session targets. Fencing still precedes the complete manifest and recorded-session
interpreter, with current-broker readmission last. The existing post-manifest open obtains a fresh
permit if coordinator recovery advanced its version.

`ProjectPermit`, `ClosingProjectPermit`, `ClosedProjectPermit`, `OperationSession` and
`OperationAdvance` have nominal scope and plan parameters. An already typed value cannot be re-indexed
with `coerce`. `OperationAdvance` keeps its result parameter representational, so a compatible newtype
payload coercion remains lawful.

This value boundary does not authenticate runtime plan identity. The generic `openProjectJournal`
accepts raw plan text and lets its caller instantiate the result's scope and plan parameters. Nominal
roles do not join that text to a canonical plan or make those parameters generative; higher admission
bridges retain their separate plan and authority checks. Durable version checks supply the independent
concurrency guarantee.

`VerifiedAllSessionsClosed scope planId` also has nominal scope and plan roles, so a held observation
cannot be re-indexed through `coerce`. Its generic `verifyAllSessionsClosed` producer still accepts raw
plan text with caller-selected result indices. The observation authenticates neither those indices nor
a store identity; consumers must still compare its plan text with their bound lease. The abstract
module export is held by the export inventory and the dedicated constructor-forgery fixture.

**Session admission.** `openOperationSession` opens one session against the live broker generation only when
the journal is Open, the caller's `ProjectPermit` is the current journal version, and no older session for the
plan is still Open, including one that registered no operation. Opening and closing a session each advance the
shared project-journal version and return its sole successor permit, so a session open and a close of the
project contend on one record version and exactly one wins.

Session's private numeric reader accepts only canonical ASCII unsigned decimal within `Word64`: at most
20 digits, no sign, radix prefix, parentheses or whitespace, and no leading zero except `0`. It parses
through a bounded `Integer` and requires the `showWord` round trip, so overflow cannot wrap. Each caller
keeps its own positivity rule; a Closing epoch must be positive. The shared helper also reads existing
fence and gate fields; numeric admission is separate from their text transport.

Prepared and Session share tab-separated UTF-8 field transport, preserving exact field spelling without
trimming. Strict decoding returns `[]` for malformed UTF-8. The round-trip domain is a nonempty list of
delimiter-free fields: empty bytes cannot distinguish an empty list from one empty field. `encodeFields`
performs text transport. The private fixture writer uses that encoding to seed caller-selected phase
fields for adversarial tests.

Eligible prepare and recovery-abandon writes require a canonically decoded recorded fence and attempt.
Missing, invalid or noncanonical required fields return `SessionRecordCorrupt "operation record"`
before the operation transaction or callback. The exact registered initial shape
`["IntentRecorded", sid, "0"]` has an implicit attempt of `0`: it may prepare attempt `1` or be abandoned
in recovery. A later record missing its required attempt does not inherit that exception. These checks
admit the numeric fields; they do not replace the whole operation-payload codec.

**Intent registration.** `IntentOrigin` exposes only `NoHistory`, accepted when the operation record is
absent. `readReleasedIntentOrigin` derives the exact operation key from the retained operation session
and operation name, reads its `Released` phase, and retains the protected-store identity, key and physical
record version in a private variant. `AdoptionReleased` and other phases yield no such origin.

Registration re-reads that same location under the existing protected permit/session checks. A different
store or key, absence, changed phase or changed physical version returns `SessionIntentOriginRefused`
before intent/session-membership mutation. Success retains the existing atomic transaction, sorted
membership and successor permit. The observation authenticates neither a complete operation payload nor
backend history and grants no effect authority before registration revalidates it.

This is same-key admission, not an old-key-to-new-key rollover. An absent new target uses `NoHistory`'s
checked-absence path; a distinct acquisition key and root-owned absence protocol remain separate.
Chain continues to register with `NoHistory`; this boundary adds no root-side reacquisition consumer.

**Recorded phase classification.** A private closed `RecordedPhase` vocabulary covers the 43
`Reconcile.PersistedJournalPhase` names plus `StepObservedTerminal` and `RecoveryAbandoned`. Decoding
uses exact enum-derived names, without trimming or aliases, and classification handles every constructor.
The seven recognized unresolved outcomes explicitly yield `UnknownDisposition`:
`ReservationOutcomeUnknown`, `EffectOutcomeUnknown`, `TeardownOutcomeUnknown`, `AdoptionOutcomeUnknown`,
`AdoptionTeardownOutcomeUnknown`, `RepairEffectOutcomeUnknown` and `PhaseEffectOutcomeUnknown`.
Unrecognized text separately fails decoding and reaches the same public disposition. Recognition alone
therefore cannot turn an unresolved outcome into permission to continue or treat it as settled.

Before a restarted Down or Destroy runs that preflight over its recursive catalog, the root asks each
unresolved operation's declared recovery observer, in the operation's own frame, whether its effect landed:
in-process for the root frame, and as a shipped, authority-free recovery-observation act for a descended frame,
along the route the catalog composes from the root frame through every frame above it. Only an answer admitted against the row's exact operation, record version,
attempt, observer identity and revision is kept; a lost, malformed or foreign answer leaves the operation
unresolved. The root then records an admitted absence under a fresh protected entry and the current broker,
over the exact snapshot only: the manifest still lists the operation in an open session, the record keeps its
version and bytes, the attempt is the observed one, and the plan's fence is the one the row was written under.
The successor is that family's fenced-retryable absence (`EffectAbsent`, `ReservationAbsent` or
`AdoptionObservedAbsent`) at the same session, fence and attempt, so the shared preflight admits it and the
recorded-session interpreter abandons it under its new fence before the requested Destroy continues. An observer
that allows a delayed effect cannot report absence. Managed presence, a foreign effect, an inconclusive answer,
and repair, managed-phase or teardown rows each refuse without writing, and the preflight then refuses with the
admitted answer named in that operation's refusal. A replayed snapshot finds another version and refuses.

The six `Continuable` phases are `IntentRecorded`, `AdoptionIntentRecorded`, `RepairIntentRecorded`,
`PhaseIntentRecorded`, `ReservationRetryFenced` and `Reserved`. This means eligibility for current-fence
prepare checks before the next backend call; it does not claim that no earlier call occurred. The nine
`FencedRetryable` phases remain `ReservationAbsent`, `EffectAbsent`, `AdoptionObservedAbsent`,
`RepairObservedOriginal`, `PhaseObservedFrom`, `EffectRetryFenced`, `AdoptionRetryFenced`,
`RepairRetryFenced` and `PhaseRetryFenced`. Same-identity ordinary and adopted teardown observations
return to `Committed` and `AdoptionCommitted`, not a separate teardown-presence retry phase.

`ObservedManaged`, `AdoptionObservedManaged`, `RepairObservedTarget` and `PhaseObservedTo` classify as
`Settled`, alongside the committed and released phases. `RepairObservedAbsent`, `PhaseObservedAbsent`
and `AdoptionTeardownObservedForeign` classify as `TerminalDisposition`, alongside the existing terminal
branches. Neither disposition grants further effect authority. Classifying an observed success writes
no `Committed` state and mints no `PriorCommitProof` or ownership receipt.

**Prepare.** The common Chain interpreter enters `withLifecyclePrepareEntry` before initial journal
bookkeeping and before each node's intent registration, projected preparations and own preparation.
The actual cursor retains the acquisition journal's original Mode-owned live validator through fresh,
resumed and successor values. Under the same protected entry as the accepted writes, that fixed
boundary checks command/cursor origin, verb and frame, the actual descriptor frame, live Mode/epoch,
the private broker allocation, the bound lease and the retained snapshot binding. Snapshot identity
consists of its specification, plan, configuration and canonical bytes. Frozen lease data refuses on
state before lease version comparison; bound records still require the exact physical version.
An authority refusal retains its typed cause in `SessionAuthorityFailure`. No registration, unknown
record or accepted callback follows refusal, and initial refusal precedes journal/session bookkeeping.
Settlement and cleanup retain their existing entry checks for already-prepared work.

The lower Session prepare retains the session/epoch broker comparison and re-reads the journal under the
exclusive protected entry. After the shared project-journal permit check, it requires an Open session,
canonically decodes that record's durable broker marker, and compares it with the presented broker epoch.
Malformed marker text returns `SessionRecordCorrupt "session"`; disagreement returns
`SessionBrokerEpochMismatch durableMarker presentedEpoch`. It also revalidates project state, current
fence and recorded phase. A closed session with a live permit returns `SessionNotOpen`; a stale permit
retains its earlier refusal priority.

A valid maximum `Word64` attempt returns `SessionAttemptExhausted opKey` before addition, transaction or
callback. Its rendered diagnostic is `session: operation <op> has exhausted its attempt counter`.
The existing fresh-retry-fence check keeps priority: a retry without an older recorded fence still
returns `SessionRetryNeedsFreshFence` before exhaustion. Maximum-minus-one advances to maximum exactly.
Recovery abandonment does not increment the attempt and preserves a valid maximum value.

The requested pre-call phase must decode to exactly one of `ReservationOutcomeUnknown`,
`EffectOutcomeUnknown`, `AdoptionOutcomeUnknown`, `RepairEffectOutcomeUnknown`, `PhaseEffectOutcomeUnknown`,
`TeardownOutcomeUnknown` or `AdoptionTeardownOutcomeUnknown`. An arbitrary `UnknownDisposition` is not
enough, because undecodable text has that disposition too. This request check follows numeric,
retry-fence and exhaustion checks and precedes the transaction or callback. Success durably records
the requested unknown phase before the callback and consumes the journal version; that version cannot
authorize a second prepare or close. The gate comes from this journal admission (see
[Current Status](#current-status) for the separately owned public producer gap).

**Settlement.** `acknowledgeOutcome` retains its gate plan/session and durable record/version checks.
After the shared journal-permit check it requires an Open session and the live observed fence. A gate
from a superseded fence returns `SessionFenceSuperseded presentedFence liveFence`. The recorded phase
must be one of the seven recognized unknowns above; the presented outcome must classify as `Settled`,
`TerminalDisposition` or `FencedRetryable`. Another pair returns
`SessionOutcomePhaseRefused opKey recorded presented`, rendered as
`session: operation <op> refuses outcome phase <presented> from <recorded>`.

This is Session's phase-category admission policy, distinct from Reconcile's family-specific graph
edges. It refuses pre-call rewinds and unresolved target phases without claiming every cross-family
pair is a lawful Reconcile edge. A successful acknowledgement returns `OperationAdvance`, whose
eliminator yields the adapter's result only together with the sole successor permit. A delayed result
cannot settle a newer attempt.

**Terminal acknowledgement.** `closeOperationSession` proves every operation the session registered has
settled before it compare-and-swaps the session record to Closed. Prepare and close exclude each other
through the shared project-journal permit, not by both consuming the session record's version. Each
successful transition returns the sole successor permit. In the rooted path the root publishes the terminal receipt before it signs
`FrameComplete`, and returns `ReceiptRecorded` only after an idempotent `ReceiptConfirm` that matches the
session predecessor and durably records the report's canonical acknowledgement (see
[Cross-process authority handoff](#cross-process-authority-handoff)). A later teardown invocation receives a
fresh per-edge token and session.

For a successful current-frame callback, Chain settles its own gate and the projected gates the callback
took. A declared projection left untaken keeps that successful session open. A returned non-success
observation or synchronous callback exception terminalizes every gate the node opened, including untaken
projections, and closes the exact session before reporting the observation or rethrowing the original
exception value. The exception retains its type above Chain; the root command entry may render it at its
operator boundary. A secondary terminal-settlement or close failure reports both that failure and the
original callback exception. Such unresolved settlement remains recoverable rather than being acknowledged.

A listed operation whose record is absent is not settled. Both `unsettledOperations` and the recovery
classifier `classifySessionOperations` return `SessionOperationUnregistered name`, so neither session
close nor `recoverAbandonedSessions` can silently discard that member. The listed session remains Open
on this refusal. Independent session/operation enumeration and exact membership remain in place; this
member check adds no rollback guarantee for unrelated recovery work.

Production reverse entry holds the project run-liveness lock while it recovers cataloged child journals,
before opening any new child session. It fences and interprets a complete manifest when sessions remain open;
unknown effects refuse rather than being replayed. The rooted operation-session identity includes its observed
fence, so a recovered invocation opens a distinct session and retains the closed predecessor as evidence.
Harness same-run rotation verifies the operator and source root before allocating its next broker generation.
Its settled-destroy closure carries the source epoch and bound-lease record version; a different generation
or version refuses before mutation. Restarted snapshot admission also compares the bound lease's project,
store, mode and epoch with the root and retained plan.

Abandoned Harness recovery checks the journaled acquisitions in the root snapshot against the records
owned by its root and physical child plans. The archived catalog supplies each child address. Rehydration
retains that address and the exact predecessor, so subsequent release publication settles the same row.
Only the currently allocated broker can finish a pending release, and an incomplete or conflicting resource
set refuses before those writes.
An explicitly declared empty child keeps its incoming edge in the recovered topology. It contributes no
operation keys, and recovery reads its identity from the existing canonical snapshot encoding.

Root-local reverse work and failed-Up unwind each open a fresh operation session, register intent, and pass a
prepared gate to the callback before its effect. Under the live cursor entry the owner records the exact
outcome kind and detail before acknowledging the journal and closing the session. A detail record without
its matching acknowledged phase grants no settlement. If a child descent fails, the still-live forward
Chain closes its exact session before unwind; a close refusal remains a refusal.

Committed reverse-root recovery holds run liveness and verifies the source commitment, complete session
manifest, exact continuation receipts, target generation, mode and lease, and operator before recovering an
open target session. It rejects unknown operation outcomes and inconsistent or missing terminal details
before fencing. After interpretation it rechecks provenance and session closure. The root driver reuses an
authenticated released, foreign, or refused outcome instead of calling that operation again; an observed
failure remains retryable. A child that refuses before its effect runs reports the refusal as an observed
failure; a child that stops without reporting leaves the operation unknown. The owner attributes a missing
legacy outcome detail from independent retained evidence before publishing the matching record. Ambiguous
or missing evidence leaves the protected image intact and keeps the effect unresolved.

## Typed lifecycle transitions

Forward and reverse execution use the same plan. Reverse projection validates the complete frame forest and
visits children before the resources containing them. A failed or incomplete traversal cannot produce
`DestroySettled`. Preserve-on-reverse nodes retain their declared policy; managed release consumes the exact
receipt and reverse identity of the acquiring node.

Visiting children before their container has a precondition on one node kind. A `down` stops a provider
frame and leaves everything inside it retained; the `destroy` that follows cannot unwind those children
through a frame that is no longer running. A provider node under `destroy` that still has children
therefore begins in a **pre-descent reachability** state, and the root reverse driver discharges it by
invoking that node's own declared reverse with `ReachFrame` — the same callback that stops and deletes the
provider is the one asked to open it, so no second declaration can disagree with the first. Only the root
holds the project's callbacks: a frame serving its own children's reverse refuses a reachability step
rather than reporting it released. Failed, foreign, or refused reachability retains its observation and
leaves the provider and children outstanding; retry offers reachability again before any child descent.
Only a successful reachability attempt exposes the children, and the provider's ordinary teardown is
authorized only after those children settle. The same handler is used by failed-Up unwind.

Each operation records its durable unknown state before an effect whose answer could be lost. The result
then settles that same operation, fence, generation, and journal version. A delayed result cannot settle a
newer attempt. Unknown outcomes remain recoverable rather than being guessed as success or absence.

Recovery enumerates session and operation records independently, then checks their exact membership.
An operation record's persisted session identity determines its encoded key prefix; the complete suffix
is decoded as the operation identity. ASCII case and literal underscores are escaped injectively, while
namespaces, dotted tokens, and relation paths retain their structure. Complete identity tuple fields use
`recordTupleSeparator` (`...`), absent from the identity codec's image, so one field's namespace or path
cannot become another field's boundary. Re-encoding must reproduce the observed key; payload/key or
noncanonical-suffix disagreement refuses recovery, including rows already marked closed.

Production transaction targets check that same canonical project encoding: the mode key names the
project, the lease joins its project and run with `recordTupleSeparator`, and the reverse-root intent
retains its fixed `.production` suffix. Exact expectations and payload checks still bind all targets to
one project generation; historical or mixed-identity keys cannot authorize completion.

Project/run-derived keys and project-wide liveness names share this codec. Durable run identities admit
only bounded ASCII letters, digits and hyphen. Invalid or expanded-overlong addresses refuse before
coordinator recovery or durable effects. Fixed lowercase keys, cryptographic digest components and
already serialized RecordKey fields are not encoded again. The protected store's `hbps2` identity
envelope admits the current key epoch before any records are read; incompatible historical rows stay
untouched rather than being probed under an ambiguous old-key fallback. The
[ownership invariant](ownership_invariant.md) owns the storage, encoding and flush contract.

Reverse-journal and cursor helpers retain the enclosing scope, plan, broker generation, and result type
across GADT branches. Explicit local result signatures make those index relationships compiler-independent.
The reverse-target entry compares the root, mode, recovered-profile and rebuilt-plan broker epochs before
admission. Its pure comparison functions retain the distinct refusal for each mismatch.

The reverse-root intent codec likewise fixes its field-list, unsigned-integer, and reverse-verb guard result
types so compiler inference does not affect the canonical record format.
Reverse-entry refusal helpers explicitly retain their `IO` effect and the enclosing descent-work and result
indices before a branch refines the lifecycle verb.

The private root intent records Pending, Committed, and Terminal Down/Destroy states. Preparing a reverse
entry binds the exact source plan, snapshot, target epoch, and verb. Repeated entry resumes those coordinates;
it cannot create a second plan beside the recorded one. The intent row moves through these states:

- **First reverse verb.** A Down or a Destroy entered from the source lineage writes Pending, Committed, and
  Terminal at record versions 1, 2, and 3 of the row.
- **Down-to-Destroy continuation.** After settled Down, the exact terminal receipt may admit a following
  Destroy. The continuation verifies the current mode and lease, unchanged snapshot and source records, and
  closed sessions, then advances the same protected row from version 3 to Destroy Pending, Committed, and
  Terminal at versions 4, 5, and 6. It retains the original acquisition evidence and allocates a fresh Destroy
  broker generation without reopening a Down journal as Up.
- **Exact terminal retry.** A retry verifies the retained evidence and returns without effects. A Destroy
  retry additionally requires the closed lease, closed project journal, and absent Production mode.
- **Fresh Up.** After closure, a fresh Up rearms through the normal closed-lease path; after a settled Down it
  rearms the bound lease that Down's terminal row recorded; it plays no part in
  Destroy retry. Its run-lease admission compare-and-deletes a version-3 or version-6 terminal row whose broker
  generation is strictly older than the new one, and refuses any other row as a reverse root in progress.
- **Down after a refused renewal.** Rearming after a terminal Down retains its plan and protected resource
  image under the new Up generation. A later Down can settle from that receipt when the plan and image
  still agree and the renewed Up's journal shows a root refusal with no child operations. A release from
  the failed-Up unwind requires its exact root outcome and must belong to a refused operation. Down then
  publishes its own terminal receipt and permits the usual Destroy continuation.
- **Fresh reverse admission.** A new reverse intent is published only when the intent row is absent. A
  retained row goes through the existing intent transition, not a second terminal-deletion path.
  [Durable state](durable_state.md#the-reverse-root-terminal-row) holds the complete table.
- **Failed-Up unwind.** The unwind preserves the original failure while attempting the admitted reverse work
  and reporting any unsettled resources. A root-local failed-forward report identifies the failing root operation
  from the root's reached list before child observations are merged. A failed-Up recovery handoff retains
  the Up verb and must use the teardown phase; its verified join still checks the exact signed projection.
  In Harness, a reached core-managed resource is retained for the Harness reverse owner rather than claimed
  as having acquired nothing.

## Lifecycle profile authority

`ProductionMode` and `HarnessMode runId` are abstract empty type tags, with no term constructors.
The Harness run parameter is nominal. The private mode-wire sum carries the runtime branch; a successful
protected transition alone mints the opaque, three-role-nominal
`ProjectModeLease projectId mode brokerGeneration`. Its type retains the installed project, exact mode
and broker generation. A Harness acquisition generates a `RunId` inside a continuation; diagnostic run
text cannot reconstruct it. Root, mode, lease, snapshot, and profile evidence retain the exact installed
project, protected-store identity, and broker epoch.

A preview needs none of this authority. `project up --dry-run` builds only the forward projection
(`withProjectPlanPreview`: the drafts' bindings, `mkStepPlan`, and the chart workload, service activation and
provider probe root declarations, which is every check a project plan admission runs before a profile is needed)
under a fresh plan identity that no admitted plan or `StepExecution` shares, so its planned steps render but cannot
run. It renders them and exits before the protected store is opened. It therefore takes no Production
mode, writes no lease, re-arms no closed invocation, and consumes no profile slot: the store is byte-identical
afterwards, including after `project destroy`, whose closed invocation and terminal receipt survive.

The durable mode key is `mode.` followed by the encoded installed-project name. Production root
acquisition records `production<TAB><epoch>`, and a successful callback return does not itself release
that record. A second Production entry retains the mode and records its own observed broker epoch;
advancing the epoch and record version is legitimate. Harness acquisition contends on the same record,
including after the exclusive store entry has ended. Authorized lifecycle closure remains the separate
mode-release path.

A mode record that cannot be decoded is refused as `ModeMalformedRecord` naming its actual key.
Both public root openers refuse `not-a-mode` and a Harness wire whose run segment exceeds 48 characters
without entering their callbacks, preserving that mode record's bytes and version.

Run keys admit 1–48 ASCII letters, digits or hyphen; invocation close keys admit 1–64 ASCII letters,
digits, hyphen or dot. Diagnostic run text cannot mint a witness: the run parser and reifier remain
private. Durable field writers encode UTF-8, and readers decode it strictly without trimming the record
or any field. Invalid UTF-8 is a malformed record. Text allowed by a field's own grammar, including a
Unicode migration key, therefore reads back exactly rather than being narrowed through Char8.

Epochs and versions in these mode, lease, invocation and profile-slot fields accept only canonical
ASCII unsigned decimal within `Word64`. Empty text, more than 20 digits, signs, whitespace, parentheses,
hexadecimal forms, leading zeros other than `0`, and overflow are refused. The bounded integer parse
must reproduce the original field through `showWord`; each state retains its additional positivity
checks. Target-record refusal preserves that record's bytes and version.

A rooted node settlement records an observation only after a signed `Settled` response names the
exact request digest and the digest of that observation, and echoes the session coordinates and
nonce with a successor ordinal. A signed `Refused` records no settlement. Exact retries converge on
the existing durable row; a different observation at those coordinates refuses without changing it. The
retained authenticated opening nonce distinguishes separate frame attachments, so a later attempt can
settle without replacing an earlier attempt's row. An unscoped legacy row is replayed only when its bytes
match; a conflicting legacy row refuses and remains unchanged.

On a settled store, Production root admission checks mode and lease eligibility after mandatory closure
recovery and operator verification, under the same exclusive protected entry. An absent mode or retained
Production mode is eligible; a live Harness mode is refused before lease classification. The lease may
be absent or exactly decoded as unbound. A closed lease is eligible only for Production Up; Down and
Destroy refuse it. A bound lease returns its exact `ModeLeaseNotBindable` state unless it is the lease a
terminal Down row recorded, which only Production Up rearms; frozen and migrated leases return theirs,
and malformed bytes return `ModeMalformedRecord` naming the actual lease key.

These eligibility refusals precede fresh broker allocation, root/store binding and mode, lease or
profile writes. They enter no root callback and preserve the complete settled protected image,
including record versions and bytes. Preflight yields only a verdict; the admitted root continuation
still runs outside the entry. Mode eligibility is shared with mode acquisition, and the lease classifier
is shared with `recordUnboundLease`, retaining its exact compare-and-swap expectations.

Closed-Up admission keeps its existing mutation sequence: clear the invocation disposition and terminal
reverse-root intent, reopen the Production journal, then write the unbound lease and initialize its
profile slot. Mandatory recovery can itself write before preflight, and a failure during an admitted
rearm can follow earlier writes. The settled-store refusal guarantee supplies no rollback for either
path. Operator, mode and lease refusals keep that order; mode/lease faults now precede allocation or
authority-binding faults in a store with multiple corrupt records. This does not preserve every former
fault priority.

Fresh broker allocation advances the project's protected counter. Recovery instead reifies a recorded
positive generation only when it equals that existing allocation; it never advances or recreates the
counter. An absent or malformed counter refuses existing-bound recovery before either authority
continuation and preserves the protected records. The raw reifier remains private to the authority
kernel and its Mode recovery callers; neither public authority nor public Mode exports it.

Root admission checks an epoch's retained project and protected-store origin as well as its generation
word. Equal numbers from another store or another project in the same store do not match. Both root
kernels return `AuthorityEpochOriginMismatch` before the authority callback and preserve that store's
records on refusal.

`rootScopeAuthority` narrows an already admitted root to its established scope. Its retained project
name, store identity and epoch copy the corresponding root values; it neither selects another scope
nor allocates a generation. The project and store fields are both text, so their distinct mapping is
checked with real root/store values as well as the nominal-scope compile-fail proofs.

A project-wide `ProjectModeLease` is narrowed to one lifecycle scope before it authorizes anything. The
opaque, two-role-nominal `ActiveProjectMode scope brokerGeneration` retains the mode, project, store, and the
active `BrokerEpoch` (read back with `activeProjectModeEpoch`). Its only producers are `productionActiveMode`,
which accepts only a Production mode lease and yields `ActiveProjectMode (Production projectId)`, and
`harnessActiveMode`, which accepts only a Harness mode lease for one `runId` and yields
`ActiveProjectMode (Harness projectId runId)`. Neither changes the broker generation, so the narrowed
evidence names the same epoch as the lease it came from; profile admission checks its project, store, epoch,
and mode tag against the root scope and the unbound run lease.

`LifecycleProfile scope` is opaque and nominal in its scope, retaining the exact mode, project, store
and epoch of the consumed slot. Both profile openers compare the retained root, active-mode and unbound
origins before entering the store. Inside the exclusive entry, mandatory closure recovery precedes
ordinary reverse-root refusal. Store failures retain `AuthorityStoreFailure`; other ordinary refusals
retain their `modeErrorMessage` inside `AuthorityMalformedBinding`, including the specific durable
reverse-root-intent reason.

The shared consumer then reads the actual lease record. It must decode as unbound at the exact record
version retained by `UnboundRunLease`. A missing, malformed, bound, closed or re-versioned lease refuses
before reading or consuming the profile slot. This check has no absent-lease or Closed-Up allowance;
fresh-root admission has a different purpose.

Only then does the consumer check the available slot's epoch and lease version against the retained
evidence and compare-and-swap it to consumed. A second opener with the same still-unbound evidence receives
`AuthorityInvocationConsumed` and no second profile. The pure continuation is applied after the protected
entry; an IO action it returns is not executed by the opener. On a settled store, a lease refusal
preserves the original available-slot bytes and record version and the complete post-mutation image.
Mandatory recovery still precedes these checks and supplies no rollback guarantee.

Public snapshot persistence uses `persistCanonicalPlanSnapshot`. Its revision is explicit; the spec,
config and plan digests and canonical bytes come from the opaque `CanonicalPlanSnapshot` it consumes.
Persistence is byte-identically idempotent and refuses replacement. The protected record and
`VerifiedPlanSnapshot` retain config digest and canonical bytes as one optional material unit, so neither
can carry just one half. Public accessors preserve their existing projections and presentation.

The bounded magic-prefixed snapshot format has tags `0` for absent material and `1` for the complete pair.
Tag `0` remains readable for compatibility; tab-separated records are refused. Existing field and total
bounds, strict text decoding, positive revision, known tags and exact trailing-byte checks remain.
`inspectPlanSnapshot` returns a non-authorizing view, including both material projections. Generic
`verifyPlanSnapshot` scopes a decoded protected record; it does not independently authenticate an admitted
plan. Indexed snapshot admission performs the exact specification, config, bytes and plan-digest join.

The outer envelope's specification-text frame accepts up to 1,048,576 bytes. Canonical step decoding
separately checks closed reverse policies, boolean tags, positive revisions, lift kinds and provider
targets before comparing the content digest. A recomputed digest cannot admit a malformed field.

`withPersistedPlanSnapshot` validates the retained root, lease and plan origin before writing. One
protected entry persists and reads back the exact snapshot, then closes before fresh lease binding
opens its own entry. The evidence continuation runs after both stages succeed.

Fresh lease binding compare-and-swaps one exact unbound version against its same-scope verified snapshot
and retains its digest indices and fresh-binding origin. Rebinding returns the exact bound-state conflict.
An unbound lease can already have a persisted snapshot while awaiting this transition. An existing bound
lease has a separate recovery admission; it does not enter the fresh-Up continuation.

The opaque `ValidatedLifecycleContext` joins the canonical root and already-open store to the current
frame, project frame and validated context that `withCurrentFrame` admits together. Public admission
checks root/store origin, configuration identities and fresh runtime witnesses. Its private constructor
retains that established evidence and classifies root membership from the first frame of the admitted
nonempty topology. The earlier public topology refusals remain live. Hidden root and nested borrowers
retain their distinct membership refusals and expose no projection through the public facade. The
[context evidence rationale](../../DEVELOPMENT_PLAN/rationale.md#lifecycle-context-retains-jointly-admitted-frame-evidence)
explains why the private constructor needs no repeated failure alternatives for jointly admitted inputs.

The plan-bound acquisition journal admits only the exact root, bound lease, snapshot, digest binding and
plan after rechecking live mode, lease and snapshot under the lease store's exclusive entry. Its callback
runs after unlock. One descriptive `AcquisitionBindingCoordinates` record names the eleven immutable
coordinates: stable scope, project, store, snapshot digest, lease key and version, run, specification digest,
lease plan digest, broker epoch and root verb. Its stable scope comes from the closed Production or Harness
lease mode, and reverse preparation requires that scope to match its plan. The opener and retained-journal validator share an ordered
comparison that reports the differing field. The validator receives an independently expected typed verb;
root authorization supplies its checked verb and reverse-root recovery supplies the source root's Up verb.
The coordinate record grants no authority and cannot replace the opener's hidden admission token. The live
plan-bound opener is the acquisition admission route; cursor recovery derives from its admitted journal.
Reverse-root recovery retains its separately admitted source-record reader. The validated acquisition key
is derived directly from the immutable binding's project/run/broker coordinates. Lexical definition and
export guards hold this boundary, with the design justification in
[the acquisition-admission rationale](../../DEVELOPMENT_PLAN/rationale.md#acquisition-admission-has-one-live-route).

For each forward child grant, the root's operation journal retains the root command authority and Execute
cursor. Inside the same protected entry that checks the allocated broker and operation fence and publishes
the unknown operation, it revalidates the cursor's original live mode, lease, and snapshot binding. A stale
binding refuses before registration; the child supplies neither the validator nor its authority.

When forward settlement persists a resource record, the root captures its verified bytes, protected-store
identity, and physical record version under the same entry. The coordinator serializes frame settlements
and retains successful observations, replacing only the same store and record key. Private helpers select
exact resource coordinates, and a journal prepare
entry can compare selected observations before publishing Unknown. Grant-time selection and root-authoritative
live probes remain open work in the [recursive lifecycle command](../../DEVELOPMENT_PLAN/phase-17-recursive-lifecycle-command.md);
a record does not by itself establish backend readiness.

The canonical seven-field cursor record retains its exact acquisition source and frame binding. Its frame
limit is 4,096 encoded UTF-8 bytes and its complete payload limit is 65,536 bytes. An over-limit requested
frame yields `SessionCursorBindingInvalid "frame length"`. Malformed or noncanonical durable bytes yield `SessionRecordCorrupt "lifecycle cursor"`; a valid unequal binding yields the specific
durable-binding mismatch. Neither refusal normalizes the row. Exact resume retains the row's current
protected record version and writes nothing. `SessionSpec` measures both sides of the byte limits using
real frame openers and canonical payloads; the largest unequal-payload control proves decoding reaches
binding validation, without claiming cursor admission from that unequal source.

Down projects `RetainResource` for the provider's `copy-source` node, so its durable share and guest
alias survive provider stop/restart. Destroy projects `ReleaseResource` for that node only after its
child subtree settles. The forest records that child-operation dependency for every parent-frame node,
without duplicating the child work. Provider `StopFrame` and `DeleteFrame` remain the forest's frame-owner
actions; independent sibling cleanup may continue after the child settles.

Production closure has two authorized branches:

- `authorizeProductionDestroy` joins the exact destroy root, matching bound lease, all-sessions-closed
  evidence, and complete `DestroySettled` proof into `ProductionClosureAuthorization`.
- `authorizeProductionPreEffect` verifies an exact unbound root whose run has no acquisition or effect
  record and whose sessions are closed. It cannot authorize release after an effect has begun.

`releaseProductionMode` consumes that authorization and independently rechecks the current store, project,
epoch, lease, mode, snapshot, journal, and sessions. Destroy finalization publishes the closed project journal,
terminal reverse intent, closed lease, and absent mode through one redo transaction. Pre-effect finalization
publishes the corresponding three-target transaction without inventing a reverse intent.

The mode deletion is last. Every target accepts only its exact predecessor or exact committed successor,
so interruption after any prefix is recoverable.

"One redo transaction" is logical, not physical, atomicity. The protected store publishes one record
atomically. Lifecycle.Transaction (`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Transaction.hs`)
first publishes a `CoordinatorApplying` descriptor naming every target's expectation and successor, redoes
each target deterministically, then returns the coordinator to idle. Every authority-producing Session API
recovers an applying descriptor before it reads state, so a cooperating lifecycle caller never observes a
partial transition. A reader that bypasses that recovery — an inspector, an older binary, or a manual
repair — can observe the physical prefix an interruption left behind. Admission recovers pending finalization before granting new
authority. Exact terminal retry makes no additional version changes. A later fresh Up can reopen a closed
project journal through the guarded root kernel; stale closure evidence cannot release that new epoch.
The Production bracket attempts the verified pre-effect branch when its callback fails before binding.

**Plan-bound redo.** Before recovery writes a target, `ensureTransactionCoordinator` compares an
Applying descriptor's plan with the requested plan. Disagreement returns
`TransactionMalformed "a descriptor names another coordinator"`, projected by Session as
`SessionRecordCorrupt` with that reason. Target ownership and the closed transaction kind's role order
are also validated before applying the descriptor.

Redo accepts a target's recorded predecessor expectation or its committed successor: stamped targets
retain the descriptor's stamp and desired payload, and raw targets retain their exact
version/byte checks. A third state returns `TransactionTargetConflict key n`, where `n` is the actual
descriptor sequence, including in `applyRawTarget`. Invalid-target and target-conflict details
reach the caller through `SessionTransactionFailure`. Application remains ordered and stops at the
first refusal; already applied earlier targets are not rolled back.

**Transaction wire admission.** Coordinator scalar fields use strict UTF-8; their unsigned numbers use
canonical ASCII decimal bounded to `Word64` through `Integer`, without signs, alternate bases,
parentheses, whitespace, leading zeros or wrap. Canonical Idle `0` remains valid, and existing
positive-stamp/version rules remain. `transaction-v1` and `hbtx-target-v1` retain their wire versions.

An accepted coordinator must reproduce every original byte through `encodeCoordinator`, including
line layout, field delimiters and hexadecimal spelling. A recognized stamped envelope must likewise
reproduce `stampTarget`, including its required newline. Scalar checks alone do not establish either
property: a coordinator's trailing line feed or valid uppercase hex can decode to the same values while
differing from the encoder. Desired payloads and exact expectations retain their hex transport; stamped and
legitimate unstamped target payloads remain opaque bytes, including FF and NUL. Transaction's scalar
canonicalization and opaque-payload handling are separate from the shared Prepared field transport.

Invalid UTF-8 coordinator text returns `TransactionMalformed "transaction text is not UTF-8"`; a noncanonical coordinator
or stamped envelope returns `TransactionMalformed "the coordinator record is not canonical"` or
`TransactionMalformed "a stamped target is not canonical"`, respectively. Existing missing/invalid
stamp-id refusals remain. Session explicitly maps `TransactionMalformed reason` to
`SessionRecordCorrupt reason`, while retaining the store, stale-permit and other transaction diagnostics.
An ordinary journal entry refuses malformed coordinator bytes before changing its targets.

The pure `decodeCoordinator` observer is forwarded beside `encodeCoordinator` through the existing
`Session.Testing` value vocabulary. It returns descriptive data, with no permit producer or transaction
runner. A decoded Unicode descriptor field is not an admitted Protected identity: the public session
name grammar remains ASCII. The private `lifecycle-transaction-internal` unit exposes only
`Session.Testing`; `Lifecycle.Transaction` is hidden in its `other-modules`. Main consumes the separate
production Transaction copy owned by `handoff-implementation-internal`, where that module is also hidden.
The facade's value vocabulary exposes no permit producer or runner.

Harness closure is run-specific. Its lease remains live throughout execution and settlement; the abandoned-run
sweep checks liveness again after recovery callbacks, attempts every incomplete run, and releases Harness mode
only when the complete set is closed. It never treats the reserved Production lease as an abandoned Harness run.
The Harness close authorization derives the epoch from the protected project coordinator. Its redo
descriptor writes the Closing journal and the invocation disposition together. Exact retries preserve the
same epoch and terminal disposition. A fresh Harness run can reopen the closed journal only after admission
to its new live lease and broker.

## Cross-process authority handoff

The root constructs and persists one recursive `RootedPlanCatalog` from the exact finalized specification.
Each edge retains the target plan, digest binding, canonical child configuration, payload digest, and
one-layer route. A compare-and-swap version mismatch proceeds to strict catalog readback; other publication
errors retain the protected-store diagnostic. Catalog selection rechecks the exact parent/child relationship
and projected node keys. Reverse preparation reads back its version-1 record before invoking the continuation,
which can reopen the store and observe the same record.
The forward interpreter requests each named child in declaration order. Its process route comes from the
selected catalog entry, and the parent waits for the terminal result bound to that edge before advancing.

The receiver authenticates the root scope capsule using the independently installed identity and verification
key before interpreting the child package. Ordinary and recovery offers retain distinct exact bindings.
Recovery transports the complete canonical `RecoveryChildPackage`; an adapter alone is insufficient.
Intermediate links relay bytes and hold no root signing, journal, cursor, or storage authority.

The direct rooted config signer refuses recovery-kind offers. The separate package-aware recovery signer
derives complete-package and child-config digest claims from one checked canonical `RecoveryChildPackage`
already carried by the offer. A verified rooted recovery value alone authenticates two unequal signed
claims; it does not establish package membership or child-config-field admission. The recovery-package
join reverifies that value against the exact `VerifiedHandoff` and independently installed key, decodes the canonical
verified payload, and recomputes both the complete-package and embedded child-config digests. Local plan
admission and live coordinator/process execution remain separate consumers of that evidence.

The standing production consumers have distinct roles: `Handoff.Relay` calls the package-aware signer,
`Handoff.Receiver` performs the verified package join, and `Teardown.Internal` constructs package DATA
from catalog-selected child configuration and adapter bytes. These actual call sites establish ownership;
package/signing/join validation does not establish those consumers' complete carrier, catalog-admission,
coordinator or real-process integration. Neither package bytes nor either signed value alone grants
lifecycle, protected-store or signing authority. A failed-Up unwind has a separate Up-indexed root link
whose opening and recovery signer require the exact prepared reverse admissions. The ordinary recovery
entry points retain their Down/Destroy-only restriction. An authenticated Up teardown can reach the nested
child. The child reorders its authenticated reverse adapter's duplicate-free operation set into local plan
order and then requires exact adapter bytes before accepting the projection. Preparation and settlement
rows include the root-selected session in their keys, and the session token distinguishes opening modes even
when their paths coincide. A successful authenticated unwind preserves the original
Up failure without launching a second cleanup; root fallback remains available when that unwind fails.

Recovery receiver admission checks the signed phase and closed verb before interpreting the remaining
recovery evidence. Genuine Down offers supply the positive control for wrong-phase and cross-paired
rooted-proof refusals, with no recovery callback before the complete join. An unsupported wire verb is
separate hostile DATA: an independently signed transcript retains the same known-key oracle as its
matching Down control. It establishes the receiver's verb refusal, not a broker-issued unsupported verb
or a valid later package join.

`RecoverySpec` checks the exact recovered adapter and binding bytes and the signature's plan, set, and child
coordinates. `HandoffSpec` sends the signed adapter from a Destroy broker across a real receiver process,
acknowledges its recovery report, and verifies that the offer cannot receive a second grant. A signed
`RecoveredFrameAdapterWire` offer requires Destroy teardown and a canonical recovered-frame adapter.
The receiver refuses a signed untagged adapter on that kind before entering the recovery callback.
Catalog-bound teardown uses the existing `RecoveryAdapterWire` kind.

The recovered-frame batch descriptor carries the complete recovered-set digest, exact child frame,
and ordered operation and adapter revision list. The signed package also carries the exact child
snapshot and each physical resource predecessor. The receiver checks both bodies against the verified
Harness Destroy teardown edge and checks each ordered member against the child snapshot before passing
the batch to its recovery continuation. The single recovered-frame descriptor and catalog-bound
teardown package retain their existing wire forms.
Only the broker reopened for the exact abandoned Harness run's Destroy root can sign a batch. Mode
binds that signing permission to the recovered project, run, store and allocated broker generation.
An ordinary live Destroy root retains its existing recovery package signer.

The receiver's embedded-payload limit is 7 MiB after valid scope authentication and before key-digest,
binding, Challenge or branch processing. Exact-limit admission and one-byte-over refusal concern that
payload alone; Protocol separately bounds the complete body at 8 MiB. The recovery continuation retains
opaque joined evidence. Its private eliminator supplies the edge and closed verb with four derived byte
views, forcing the rooted binding without exposing it. These DATA boundaries create no catalog package
producer and establish no process execution or lifecycle authority.

Outer wire sequencing retains one request identity and expected response while an admitted child waits.
A matching rooted response resumes its running state; completion waits for an exact acknowledgement or
matching refusal before finishing. Request identity is checked before acknowledgement bytes. An initial
refusal before any offer has no held identity to compare. Connected-pipe DATA validation covers
these codec and child-state observations independently of the durable inner lifecycle coordinator. Those
observations neither admit root/child authority nor establish real-process execution or settlement.

Receiver refusal announcements pass through `childProtocolSend` against the tracked child state and
active request. An accepted parent `RefusedTag` is not echoed; an accepted `AcknowledgedTag` also makes
the channel terminal. Receiver and Relay both record terminal consumption, including refusals received
while serving a relayed request. Later report sends and relay requests are denied locally with no further
frame, including a callback's first report attempt after a consumed relay refusal. After an acknowledged terminal report, a continuation's later `Left`
or exception emits no additional protocol frame. Before a decoded Offer establishes an active request,
there is likewise no refusal to announce. This outer-channel rule establishes no additional durable
coordinator, root-admission or real-process acceptance guarantee.

Fixed upstream relay operations retain their admitted `ReceivedEdge` and derive their channel, request
identity and route from it. An actual successful local upstream refusal closes that edge's shared
transport progress monotonically, preserving the original cause. Later reports, repeated relay use and
Receiver announcements then emit no frame. A pre-send validation failure inside the operation wrapper
keeps progress open for the legitimate Receiver refusal. Ordinary and edge-aware awaits share one pure
reply classification; terminal evidence follows the actual receive or successful send, not any `Left`.

Local child-plan admission consumes `VerifiedConfigHandoff` and its jointly admitted wire/config pair.
The closed verb, shared `configId` and canonical digest come from that earlier refinement. Project,
protected-store origin, broker generation and lifecycle scope are derived from the signed binding.
`withChildProjectPlan` uses the canonical root retained by the opaque drafts; ordinary plan admission
checks their root, specification, configuration and structure, then compares the rebuilt stable plan digest
with the signed parent revision. Only that join yields the local `ProjectPlan`, matching `PlanDigestBinding`
and indexed `ChildPlanAuthority`. This authority proves admission and grants no execution capability.

Production and Harness DATA validation exercises this admission boundary and its exact refusals using
genuine config and handoff evidence. Catalog selection, live coordinator/session checks, prepared grants,
child execution and durable settlement remain separate integration boundaries.

A recovery edge keeps its handoff token in a durable map, because a token is 32 random bytes from
`freshHandoffToken` and cannot be recomputed from its binding. `registerRecoverableAdmittedHandoffEdgeKernel`
accepts only a Down or Destroy broker, the teardown phase, a recovery-adapter payload, and an adapter whose
digest matches the binding input. It keys one protected row `recovery-open.<digest>` by the digest of the
canonical opening identity (project, scope, store, broker generation, verb, verification-key digest, binding
input, and adapter), and that row's version-1 `hostbootstrap/recovery-open-record` bytes carry the identity, the
rendered binding, and the token:

| Observed state | Action |
|---|---|
| Map row absent | Mint a token, publish the row at version 1, and write the planned-edge token record |
| Map row present, planned-edge token record exact at version 1 | Reuse the stored binding and token; write nothing |
| Map row present, token record absent | Rewrite only the planned-edge token record from the retained binding |
| Map row present, token record already `granted:` | Never reuse it: mint a fresh token, write its planned-edge record first, then advance the map by one version by compare-and-swap |
| Any other token record, map version, or map bytes | Refuse without opening another edge |

Every path ends with a strict readback of the map at its version and of the token record; a token record that
is `granted:` at readback refuses with `HandoffTokenConsumed`. Pure decisions classify the observed version,
bytes, and token state; the protected entry retains all store effects. The map owns no process, child store,
executor, lifecycle settlement, or terminal receipt.

`withVerifiedRootedLifecycleResponse` decodes the exact request before response decoding, pairing,
signature/report validation or callback entry. Malformed-request DATA controls use the same installed key
as canonical NextNode/Prepared and SettleNode/Settled positives. Each negative signs the exact malformed
request bytes with a structurally valid response whose request digest commits to those bytes; an invalid
request has no semantically matching response. Refusals compare the complete `HandoffBindingMismatch`
detail, including the `rooted lifecycle response ` prefix, and require no callback execution.
An unexpected successful IO continuation is run before failure, so a zero callback count cannot come
from leaving that action unevaluated.

One raw byte after a complete nine-frame request yields `rooted lifecycle request field is truncated
before its frame header`; a complete extra frame instead yields the post-open wrong-field-count refusal.
Strict framing and scalar admission leave no independent alternate encoding for the final canonical
rerender backstop, and decoder path checks precede the constructor's cardinality backstop. Those source
contracts remain separate from reachable malformed-request DATA checks and grant no lifecycle authority.

The response verifier accepts an installed key, exact request bytes, complete signed wire and a
continuation; it has no separate project-identity argument, and the neutral request carries none.
Structural decoding and exact pairing precede signature verification. The transcript frames the fixed
response domain, installed-key digest, complete request and complete unsigned response. Each of the seven
response families has independent signed-DATA controls for another key and another domain, requiring
`HandoffRootedLifecycleSignatureInvalid` while retaining the accepted unsigned bytes.

Pairing, body and report refusals retain their complete typed errors. Body-malformation controls retain
matching request coordinates. A correctly target-signed response with only a foreign request digest
isolates the digest join; an ordinary cross-request replay already refuses at pairing before signature
verification. The raw `not a canonical lifecycle report` subject yields `HandoffWireTooLarge` because its
opening bytes declare an over-limit frame, distinct from a canonical report's domain/version refusal.
Complete trailing frames exercise the actual field-count grammar; canonical rerendering remains a
separate source backstop.

The genuine live-broker signer uses the existing private recovery-signing capability and checks exact
request/family/digest pairing plus the canonical `FrameComplete` report before signing. Its matching
control and exact wrong-family, foreign-digest, report-domain/version and unsigned-tail refusals exercise
that producer separately from independent signature DATA. Verification checks that report after signature
authentication and before callback entry; neither path grants lifecycle execution or durable authority.

`OpenFrame` carries its ancestry in a sealed external envelope. The root admits only a catalog edge and
returns a signed `Opened` response naming the canonical path and root-issued session, stage, and ordinal.
Post-open requests bind path, session, nonce, ordinal, and predecessor digest; the inner path must equal both
the envelope and retained session path. Response families echo the request identity and carry only the
successor permitted by that request. Before attachment the root decodes the signer result and requires its
unsigned `Opened` fields to match the response it rendered. Advancement accepts exactly the next ordinal;
refused and receipt-recorded sessions are terminal.

A version-three rooted gate package includes the exact operation key alongside plan, catalog, frame, session,
runtime broker generation, the distinct operation fence, attempt, and journal version. The reader validates
and canonically re-renders these fields; the unfenced package codec is absent. The [recursive lifecycle command phase](../../DEVELOPMENT_PLAN/phase-17-recursive-lifecycle-command.md)
tracks validation of its routed consumers. A storeless `FrameExecutor` compares a verified
`Prepared` package with its independently rebuilt local node, dependencies, own gate, and projected gates. Only this exact comparison can reify the local prepared gate.
Its opening records whether the frame performs forward or reverse work independently of the command verb:
failed-Up cleanup retains the `up` verb but must decode and verify the reverse gate envelope.
The child executes the local effect and returns an observation. The root owns settlement, completion reports,
and receipt confirmation. A `Descend`, `Refused`, or mismatched response cannot enter the prepared branch.
The private completion kernels refuse a report for the wrong direction or binding. A refused or failed child
is acknowledged without minting completion, then its detail is returned to the caller.

Forward report admission checks the root-issued session stage and rejects unopened, non-Up, and
intermediate sessions. The coordinator separately checks its node index and descent state before issuing a
successful report, because one `settled` response can represent an intermediate node. The current
catalog-derived empty-frame exception is not yet evidence of a realizable empty child: admitted frame
topology is derived from steps. The [recursive lifecycle command phase](../../DEVELOPMENT_PLAN/phase-17-recursive-lifecycle-command.md)
tracks the remaining plan-admission and root-issued settlement work for that case.

The process owner derives every provider crossing through the shared Lift fold. It isolates descriptors,
bounds handshake/control frames, handles cancellation and process-group cleanup, and reaps the child.
After a successful exchange it gives the child a bounded opportunity to exit naturally; on failure or
cancellation it begins cleanup immediately and preserves asynchronous cancellation after releasing the child.
An admitted backend effect may take as long as its own operation permits; a handshake deadline is not an
unconditional deadline over provisioning. See [binary context](binary_context_config.md) for wire and
activation details.

## Recovery and migration

Recovery opens the exact recorded scope and plan. Abandoned Harness run recovery reads the bound lease,
snapshot, invocation disposition, and exact retained Harness mode inside one protected entry before
allocating a fresh broker. A Production acknowledgment in the Harness invocation record refuses Harness
recovery. A recorded Closing epoch resumes only its retained close.
Production recovery of an existing bound run, and convergence of a committed reverse-root
transition, instead reopen the recorded generation through the package-private
`withReifiedAllocatedBrokerEpochKernel`, whose only caller is `Lifecycle.Mode`: it yields a fresh-phantom
`BrokerEpoch` only for a nonzero recorded value equal to the installed project's current protected allocation
counter, never advances that counter, and refuses a zero, older, or future value and an absent or malformed
counter. A recorded number therefore reopens only the generation that is still allocated. Stable snapshots and
resource records are strictly decoded and rebound through verified evidence; serialized receipts and old
broker handles are not live authority. Rehydration verifies every member while the same protected store is
entered and yields an all-or-nothing set with separate owned and released cases.
Resource record keys distinguish the frame and resource coordinates even when their concatenated text
would match. Verification reports the invalid field or framing condition before it issues a receipt or
tombstone.
The handle's phase index fixes the canonical settled phase. A managed transition carries the source
phase from its verified advance, and a release records the last owned phase with a released disposition.
Within the invocation, the release replaces the owned carrier entry. The writer retains the exact
predecessor and release bytes for publication. Dependent nodes can open managed handles and
ownership receipts only from owned carrier entries.
For recovery, the bound snapshot determines the admissible resource membership. An abandoned
Harness recovery can omit a member when the verified plan journal has no operation for its
owning node or records only a terminal step refusal for that node. The protected fold verifies every
retained member against the snapshot and its store key. It hashes the domain, plan digest, and member
bytes ordered by frame and resource. An empty
set still binds to one plan. A stored digest-only snapshot cannot supply membership.
Steps with reverse work and no independent resource record can declare that distinction in the plan.
Snapshot version 12 binds the declaration to the step and retains its reverse adapter and projected
members. Plans using the default membership rule emit version 11. Versions 10 and 11 declare an own
member for every reverse-managed step. Under every supported version the verifier requires declared
members according to the recovery scope and rejects unexpected records.
The installed revision continues in its retained encoding when its authored steps reproduce the
exact recorded digest and bytes. After teardown, the unbound Production profile reads any retained
digest before constructing the plan, and binding checks the immutable snapshot again. An empty
Production snapshot slot uses the declared encoding. The root selects the format for projected
child plans. A receiver admits the exact signed digest under the corresponding encoding before it
acquires any authority.
Version 13 also lets the provider and its source-share step declare the native reverse adapter
while keeping their callbacks for the ordinary walk. The source-share step's declared projected
operations use the same adapter. Earlier versions reproduce the ordinary callback identities.
Native Production migration reverse checks the Incus provider, share and alias against the
same source snapshot, root frame, and provider generation. The child batches settle first.
Down retains the share and alias after the provider stop has a closed journal. Destroy settles
their exact predecessors only after the provider has a verified release record.
Before removing a recorded exposure relay, the recovered Kind adapter checks the cluster claim and
compares the cluster label inventory with an exact-name lookup of each declared node. A present
node must appear in both observations and match its retained container ID. The same fenced protected
entry verifies relay absence and then releases the retained nodes.
The same protected entry compares each member's disposition with the newest committed
ownership outcome for its journal operation. An operation without a committed outcome still
needs recovery to determine what its interrupted effect did. Recovered teardown records the
exact completed release in the journal before publishing the released member. The next fold
can finish an interrupted publication from that exact predecessor. A later generation
retains its own member.

The root's local reverse publishes the release of the records its node names, projected operations included, when its
action deletes the object and reports it released. A stop or a retention leaves them owned
([rationale](../../DEVELOPMENT_PLAN/rationale.md#the-root-records-the-release-of-what-its-own-reverse-deletes)).

A `destroy` that continues a `down` meets the records that `down` released with the objects. It reports no release
transition for such a record, runs no release for it, and the root accepts no transition. Under any other verb a released record in that position was
released by someone else, and the reverse refuses it.
For a rooted child release, recovery can use the scoped reverse checkpoint the root wrote before resource
publication. The checkpoint must match the earlier frame attachment and exact unresolved operation. The
abandoned Harness sweep obtains the child plan and requester path from the catalog bound to the verified
root snapshot, scope, store, and earlier broker. The current broker completes resource publication and
acknowledges that operation under one protected entry. An unresolved child journal prevents the sweep from
admitting the current broker.
The root retains the exact non-secret child snapshots before publishing a Harness catalog. The archived
edge fixes the snapshot's scope, physical plan, and child frame. The verifier checks the specification and
configuration digests against the exact version-one canonical bytes after the generated config is absent.
Rehydration rereads the protected bytes of every member against the verified set before it
binds the set to a recovery broker. A missing or changed member prevents the callback from
opening any handle, receipt, or released tombstone. The broker must match the current
allocation of that store.
The owned handle retains the verified set's plan digest, which supplies the durable key
and bytes for recovered release. Only the owned branch supplies a release receipt.
The private recovery request binds the reopened Destroy root and its snapshot to either the root
frame or the recorded parent and child pair. It carries the operation, adapter revision, physical
resource key, and exact predecessor and successor bytes. The verifier produces release evidence only
when the adapter returns the requested successor bytes. That evidence retains the broker epoch that
authorized the request.
The abandoned Harness sweep publishes only this verified transition under the current broker. Inside
the protected entry it rereads the physical row and replaces the exact predecessor or accepts an
already recorded identical successor. A changed row or a superseded broker refuses settlement.
The recovery executor receives one ordered batch per frame, visiting children first. Its acknowledgement
publishes the exact outstanding member before the executor advances. The frame can close when all of its
members settle, and the next recovery batch contains only resources that remain owned.
For a local recovered release, the root prepares the exact operation under the current broker and rereads
its physical predecessor inside the protected entry. It checkpoints the observed release before replacing
the resource row and acknowledging the journal. If publication stops after the checkpoint, the next sweep
replays those exact writes without running the native release again. A checkpoint from another frame or
attempt refuses before the release callback runs.
For an Incus provider release, the adapter reads backend coordinates from the operation in the retained
canonical plan. The admitted Destroy gate and owned predecessor name the provider generation. Under the
native ownership lock, the adapter verifies that generation and its origin before stopping or deleting
the instance. A foreign claim stays in place, and an already absent instance can complete the same release.
For a Kind release, the adapter also checks the entire live node inventory against the full runtime IDs
in the retained cluster claim. It removes only those IDs and proves their absence before settling the
native ownership record. A foreign frame or an unexpected node leaves the runtime and ownership record
unchanged.

Completed migration reconstructs a fresh local plan identity under the persisted plan
digest. The recovery profile must name the committed migration key, and the supplied
config and drafts must reproduce the canonical candidate.
Freeze checks the derived candidate key, current lease epoch, revision, and resource
membership before settling sessions or changing the lease. A retry for the same frozen
key and set digest keeps the lease and revision records intact.
Frozen resume and down or destroy cancellation check the recorded revision key before
using the lease. Cancellation restores the old binding and records the normal revision.
A retry against that exact restored binding and normal revision leaves the records intact.
The migration commit publishes the migrated lease and completed revision through the
Production redo coordinator. Ordinary admission completes a partly applied descriptor
before reading either record. Completed recovery checks the caller's bound spec, plan,
and broker epoch against the durable lease.
Activation checks the rebound resource-set digest before settling old sessions. It
closes those sessions before admitting the new revision. A stale prepare sees the
superseded fence before its expired permit can reach the journal write.
The activated revision opens its own acquisition journal under the retained broker epoch. Its original
acquisition address and exact bytes remain available for recovery.
The predecessor and successor retain the same ownership receipt.
The public Production `up` command compares the candidate against the active canonical snapshot. A matching
digest continues through normal acquisition. A compatible new digest drives freeze, commit, and activation
under the same Production root before its new acquisition opens. Refusal after commit keeps the completed
revision available for recovery.
After interruption, public Up reads the recorded revision kind. A frozen revision accepts the exact saved
candidate, and a committed revision resumes activation against its persisted snapshot and bound lease.
Public Down and Destroy open the installed project's protected state before reading generated configuration.
For a frozen migration they select the verified old revision. For a committed migration they select the
verified candidate. They check the retained child snapshots and routes before writing the reverse intent
or cancelling the barrier. The authenticated reverse forest settles each child before reversing its parent.
Down releases the cluster and stops the retained provider while keeping its claim. Destroy deletes the
owned provider and publishes its release. After terminal migration Destroy, fresh Up verifies the retired
intent, closed lease, and exact journal before allocating a fresh broker.

The recovery interpreter verifies the retained snapshot, operation, and predecessor before it requests
the provider transaction. The provider owns the native entry, exact claim validation, and conditional
stop or release. The provider's gate can prove that transaction using its own fixture. The current
adapter placement and its work to reach that boundary are recorded in the [Incus guide](../engineering/incus.md#current-status).

Configless frame recovery selects each owned member's reverse adapter by the
operation and frame recorded in the verified snapshot, including projected
operations. The ownership receipt must name that plan operation or one of
its qualified calls. The core admits preserve, core-managed, project-managed,
and step-declared at revision 1. Frame recovery refuses a missing operation
adapter, and released members expose only their tombstones. The single-adapter
recovery wire is available for a child with one distinct frame adapter.

Before sending a recovered batch, the reverse relay records the admitted edge and
the exact batch package in the broker's open map. A retry under the same broker
reuses the planned open while its token is ungranted. Once granted, the batch token
cannot reopen the exchange. The existing handoff channel carries the authenticated
offer, terminal report, and acknowledgment.

The abandoned-run opener lends the signer for its live Harness Destroy broker. The Production migration
opener lends its separate signer only while the exact project, protected store, broker and verb still
match the durable reverse intent. The receiver verifies the Production payload under that offer.
The terminal origin binds the admitted offer to the attachment token and nonce
digest. The report carries the operations in batch order, so a changed order
produces different terminal bytes.

The root serves the recovered child through the retained process route. The
attachment opens the exact physical child's journal, and each request can prepare
only the next admitted batch member. The root records the checkpoint and publishes
the exact resource successor before acknowledging settlement. Once every member
settles, the root closes the journal and confirms the terminal receipt on the
same exchange. When restart observes an earlier attempt, it checks the retained attachment and checkpoint
under that attempt's recorded broker before applying the resource successor or acknowledging the operation.
The session owner advances the attempt counter only when its exact protected predecessor still matches.

Migration first constructs a prospective new plan from the scope-correct codec, wire, validated configuration,
and hidden non-empty drafts. It persists the canonical candidate snapshot before freezing the old revision.
The migration profile requires a fresh Production Up lease, the same broker as the held mode, and a
verified snapshot with that lease's run and both digests. Existing and migrated leases refuse profile
creation. The verified snapshot retains its run key from the protected record address for the runtime
comparison.
The barrier binds the complete verified resource set and both plan digests. Activation requires the complete
settled set and exact current lease/snapshot lineage. Partial publication remains frozen and recoverable;
conflicting candidate bytes or incomplete membership never activate a mixed revision.

Completed migration recovery reads the candidate selected by its stable key. Local reconstruction must
reproduce every canonical byte before it receives the recovered profile and binding. Missing, malformed,
wrong-origin, or edited candidates retain the committed lease without granting ordinary execution authority.
The public lifecycle commands call the migration and recovery brackets in `Lifecycle.Mode`.
`Lifecycle.Session` and `Lifecycle.Transaction` own their journal and redo mechanics. Migration is
Production-only.

### Role receipts

A service role's acquisitions are durable before they are acknowledged. `runRoleLifecycle` writes a receipt record to
the protected store in state `unknown` before each `engineAcquire`, moves it to `owned` when the acquisition is
acknowledged, and deletes it when Drain releases the resource; a failed release keeps it with the failure text.
`roleReceiptSet` reads every instance's receipts for one signed role-plan digest, frame, and service without the
process that wrote them, so an instance killed before Drain leaves an enumerable set rather than an unrecorded one. When the next `service run` finds a contradictory admission row for its instance,
`settleRoleReceipts` releases each receipt through the definition's backend and deletes it; only after every receipt
settles is the row replaced with the matching reservation and admission retried once. An unsettled resource refuses the
run, naming it, before Prereq. Under `RequiresGenerationLease`, once the liveness lock admits the run and before Prereq,
`runRoleLifecycle` advances the durable fence generation of the service and frame by compare-and-swap
(`roleFenceGeneration` reads it); a non-exclusive row neither advances nor creates it. A run reads the generation when Serve begins; each later
per-call prepare re-reads it and is refused, publishing nothing, once a later instance has advanced it. Recovery also settles each predecessor instance's unknown journal records: a
durable write whose file matches the sealed digest becomes `done`, any other becomes `failed`, and an unknown call or
work record has no reprobe and refuses the run by name.

## Neutral execution packages

Persisted and transported packages are bounded canonical data, not generative handles. Their decoders reject
unknown versions, trailing or truncated bytes, malformed lengths, duplicate members, and noncanonical numeric
coordinates. Cryptographic verification binds exact package bytes to the admitted scope and edge; local
reconstruction then checks their semantic correspondence to the plan.

Runtime activation's Service admission completely decodes the independently selected workload
manifest before the received manifest. Selected structural or semantic refusal therefore wins before
received decoding is considered. Existing file reads retain their order and complete before these
decoder results are selected; this does not change file-read failure priority.

Canonical manifest decoding preserves the existing interleaving: outer framing and UTF-8 in field
order, canonical secret-digest format at field eight before later fields, and secret-channel outer
text before inner effect parsing. Inner effects are parsed before outer trailing-byte refusal.
Only after these checks does the decoder use the real semantic producer. Both opaque values have
passed it before runtime verification with the installed Activation key.

For two valid manifests, instance, revision and ordered field checks retain their existing order.
Permitted effects compare as lists: `["read,write"]` differs from `["read", "write"]`; diagnostic
rendering does not decide equality. Revision disagreement retains its earlier `ActivationRevisionStale`
refusal.

The canonical activation verifier receives its selected workload as `SelectedActivationManifest`.
Service assigns that descriptive role only after completely decoding the selected manifest, before
the existing verifier call. The total role producer accepts an already validated manifest; it neither
replaces independent selection nor mints activation authority. Unwrapping precedes the unchanged
ordered runtime comparisons, signature verification and protected-store origin binding.

The received input separately carries `ReceivedActivationManifest`. Service assigns that DATA role
after complete received-manifest admission, alongside the selected role at the actual verifier call.
The public total role producer and ordinary eliminator preserve the already validated manifest;
they add no provenance or authority. Directly swapping the two roles is a type error at both adjacent
verifier positions. Runtime mismatch order, signature material and origin binding retain their
existing contracts after both roles are unwrapped.

The Command runtime retains its existing environment reader for measured instance coordinates.
A present UID/restart pair or host nonce reaches the checked producer. On Windows the ordinary
reader treats a raw empty value as absent, so that input takes the existing coordinate refusal
before the producer; a present empty value on POSIX reaches the exact producer refusal.
Coordinate and producer refusals both follow the existing key read, authority-store opening and
executable hash, before `runInstalledServiceProgram` loads revision files or admits manifests.
The producer checks nonemptiness only; it adds no independent platform provenance or lifecycle
authority. Pure descriptor folding preserves the existing instance identity and framed
role-admission commitment.

`VerifiedRuntimeRoleActivation` binds the exact manifest, measured binary/wire/private-bundle identities,
runtime instance and protected-store origin. `ActivationSpec` requires independent literal manifest-digest
and signature vectors, plus exact malformed-signature parser refusals. These DATA checks establish no
installation or deployment result. Origin-bound one-use role admission consumes the package before it grants
lifecycle authority; the [service-runtime phase](../../DEVELOPMENT_PLAN/phase-22-service-runtime.md) owns
manifest installation, deployment and live `service run` entry.

### Cluster declaration and rendered configuration

The plan-side `withPlanOwnedCluster` joins one admitted plan, its exact cluster/provider resources,
retained topology and cluster slice. The execution-side `withExecutionOwnedCluster` joins the
executing cluster descriptor, its provider dependency and matching slice without reconstructing a
plan. The project supplies the closed Kind/nvkind choice at that declaration boundary; it is desired
state data and grants no mutation authority. Both packages retain the driver in their resolved plan
and derive their owner, name, profile, root and placement from the admitted plan or execution.

`withPlanOwnedClusterConfig` reads that retained driver while checking the rendered bytes, digest,
paths, semantic exposure intents, mappings and workload. It cannot accept another driver or rewrite
the declaration's driver or node set. The demo's matching binder follows the same rule. Nominal
plan/resource indices and the constructor's term checks continue to reject foreign members.

Creation retains those canonical bytes and their SHA-256 in the ownership descriptor. Inside the
exclusive entry, it writes a private config beside the temporary kubeconfig, reads it back and verifies
its digest before issuing the create command. The driver receives that private config path; edits or
removal of the consumer's plan-derived file cannot change the prepared creation. Both staging files
and their private directory are removed on success or refusal.

A managed cluster retains the actual control-plane container identity separately from its journal
generation; `managedClusterBackendIdentity` projects that ordinary text without granting authority.
Foreign settlement retains the observed container identity in its detail and offers no managed handle.
An owned cluster whose bound containers stopped remains owned: its conflict names that identity and
recommends starting the containers or running `project down` to release through the ownership record.

## Runtime dependency commitments

Provider and cluster producers publish a canonical dependency package only after exact prepared Ready
settlement. It binds plan, frame, resource, backend origin, managed generation, operation journal lineage,
and the separate commitments of the pending producer gate and settled Ready call. It contains no strong
backend closure or managed handle.

The invocation-local registry begins empty in each carrier. Its fixed reprobe service accepts only the exact
package and nonce-bound fresh observation request, rechecks lifetime and generation, and returns canonical
observation data. Consumers open the package from their own execution descriptor and retain exact dependencies
through preparation. A cached generation number is never substituted for a fresh backend probe.

A package carries the plan digest and scope commitment of the execution that minted it, and `scope` and
`planId` are nominal on both. A `PlanBinding scope planId` holds that pair, has one producer
(`mintPlanBinding`, applied to a `StepExecution`), and is the only argument by which the three package
producers learn their plan and scope. A package minted for one plan therefore cannot be registered in
another plan's `StepRuntime` (`RegisterForeignPlanPackage.hs`), and the binding's constructor is named by
no module outside the execution kernel (`ForgePlanBinding.hs` and a source guard).

A package decoded from wire bytes has no plan witness, so both decoders return a
`CarriedRuntimeDependencyPackage` with no indices and no opener (`OpenCarriedPackage.hs`). It becomes a
`RuntimeDependencyPackage scope planId` only through `rebindCarriedRuntimeDependencyPackage`, which takes a
`PlanBinding` and refuses a package whose plan digest or scope commitment differs. A package carried across
an edge names its producer's plan, not the receiver's, so the receiving frame builds its binding from the
edge's signed lineage entry for the package's frame (`mintCarriedPlanBinding`) rather than from its own plan.

Rebinding a carried managed handle preserves its old phase; its continuation cannot choose a
Running or Provisioned index. Carried evidence hides that old phase existentially. The provider
recovery owner projects a new phase only after the fresh package probe returns the handle's exact
generation: Running for a provider and Provisioned for its share. One sealed generation-checking
producer serves all three recovery paths. Its authority constructor stays package-private, following
the provider-start projection boundary; ordinary clients cannot call it with their own phase claim.
A mismatched generation returns Conflict before the recovery continuation is delivered.

`PreparedProviderStart` retains an observed handle and its exact journal operation/preconditions
pair. Its constructor is private; projecting the pair or completing this package requires the
Cabal-hidden provider-start capabilities. This does not prevent generic reconciliation from
producing a `ResourceHandle ... ProviderResource Managed Running`. Generic managed handles do not
supply the owning backend's `ManagedProviderHandle` or bound-exec authority, as pinned by
`GenericProviderHandleAsManaged.hs` and `GenericProviderHandleAsBoundExec.hs`.

A package is opened in one of three ways, and each is written once with the domain as its argument. The
**full opener** checks every field the producer sealed, including the journal and receipt commitments. The
**coordinate check** checks the subset a fixed successor can see, leaving the opaque commitments bound by
the package commitment. The **carried coordinate check** is the same for a package that arrived from
another frame: it does not equate the producer's plan with the successor's projected plan, and it hands
back the backend origin the package carries rather than asserting one. Provider, provider-share and
cluster are arguments to these three, so a requirement added to a check applies to every domain rather
than to whichever one it was written in.

A prepared gate exposes its six coordinates through ordinary reader functions. A holder can inspect
its plan, operation, session, fence, attempt, and journal version without gaining a record field that
can replace one of them. Constructor opacity and one typed record-update fixture per reader hold the
boundary; the local mint's session checks and the public producer's limitation are described above.

The private gate representation also has transitional, separately typed unknown-phase and call-digest
coordinates. An effect-aware journal prepare writes and re-reads both coordinates before binding them to
the gate, refusing invalid digests before writing. Existing routed producers still use the legacy unbound
path; the authenticated wire and effect check are scheduled for following sprints, so these fields alone
grant no end-to-end effect guarantee. The private rooted journal also has an effect-aware preparation path:
it records supplied phase and digest values, matches both when reusing a pending gate, and settlement checks
them against the durable record. Its caller must first establish the coordinates from authenticated evidence.
Provider preflight can project a generative descriptive backend binding through the same pure retained-client
check used by strong discovery; the projection runs no provider command and does not grant an effect.
A version-4 effect-bearing gate package codec now carries the same
fenced coordinates plus the phase and digest, with bounded canonical fields. A private forward grant route can
package those committed coordinates after rechecking its prerequisites; the production routed producer and
consumer still use version 3 until their adoption sprints.
A bounded ordered effect-proposal codec describes operation keys, unknown phases and call digests. The
rooted next-node request can carry the canonical proposal within the bytes bound to its signed response.
The root checks the request's current session position and ordered node operations before journaling
the supplied effects. A routed child evaluates its admitted node's declaration before requesting a gate
and checks the signed phase and call digest against the proposal before running the callback.
A step's pure preflight receives the executing frame's
`HostConfig` and the admitted node's ordered operation keys. A missing declaration remains explicit, and
a declaration can refuse when its runtime inputs cannot identify the backend. Bare and demo provider
steps describe the initial reservation from their retained backend inputs. Bare Direct and the demo's
Direct, Incus, Lima, and WSL2 paths carry a Provisioned settlement before requesting the separately
prepared boot call. The Running settlement cites that durable predecessor. The journal can prepare a
different effect from its exact live predecessor in a single update under the same fence. The root-local
interpreter evaluates the preflight before preparing the node. It persists any carried predecessor resource
settlement in the guarded entry and retains the successor gate and permit for the final observation. The
local interpreter and routed root retain a previously committed target when it is byte-for-byte the
owned successor of that same predecessor, with the exact phase and next observation version. The
backend still has to confirm readiness under the new gate. The settlement wire binds a successful
observation to one successor proposal and the digest of the previous signed gate package.
The coordinator admits the canonical managed phase pair on that successor request.
At the current prepared position, the root can persist the supplied resource settlement and commit the
successor before signing the paired Prepared reply. The frame checks the reply against its current
request and exact effect and retains the signed gate package for the next request. The step replaces its
own gate only after its interpreter service returns a newer attempt and journal version under the same
fence for the requested phase and call digest. The routed child binds the continuation to the
previous signed gate package and advances its frame to the successor response before returning to the
step. The final settlement echoes that updated position. A plan-derived operation descriptor classifies
acquisition, verified foreign adoption, and managed transitions. It retains the exact phase names
for a managed transition. Prepare requires a bound effect and compares its phase and call digest with the
descriptor before probing dependencies. A running step can request a local successor from its own
checked phase transition. The shipped and demo provider boot successors request the
Provisioned-to-Running transition before invoking readiness. A managed transition coordinate
length-frames the source phase and retains the target phase independently of the backend digest.
The existing signed envelopes carry
the coordinate as their phase field. The journal keeps the base unknown name, call digest, source
and target in the operation row, and settlement checks the pair reconstructed from that row.
Recovery can read historical rows without both phase coordinates. A managed adapter requires both
coordinates before preparation.
An operation whose call depends on runtime inputs can record a distinct pending effect. The
pending gate can advance to an exact acquisition, adoption or managed phase call under the same
fence. It cannot authorize a resource settlement or successful outcome. Only a definite step
failure can close it before its call is known.
The local interpreter lets the step bind its own pending operation or one it has taken from the
declared projections. The typed request uses the plan-derived operation descriptor. The
interpreter retains the successor permit, and the runtime retains the verified gate for the
corresponding settlement.
For a routed step, the root verifies the pending operation against the current node and its
declared projections. It checks the digest of the exact retained package and requires an
empty resource observation for that operation before binding the concrete call. The signed
reply preserves the other packages and replaces only the operation that advanced.
The child checks the retained package for the requested operation, the exact call in the signed
reply and the unchanged bytes of every other package. It advances its frame position and retains
the verified packages before returning the chosen gate to the action. The action settles from
that latest signed position.
Bare Kind and the demo's Kind and NVKind nodes bind their pending acquisition from the admitted
cluster ownership identity, placement, budget and rendered configuration digest. The final gate
supplies the observation version used by cluster reconciliation before the adapter runs.
The chart workload binds its call from the admitted artifact, image, values and activation
revision. It derives the observation version from the bound gate and still rechecks the exact
ready cluster before the backend call. Callers with an independently prepared gate can derive the
same cluster digest from the bound configuration and the chart coordinates from the admitted workload
and canonical values.
The prepared chart workload keeps each of those coordinates under its role type (`ChartArtifactDigest`,
`ChartRelease`, `ChartNamespace`, `ChartValuesDigest`, `ImageIdentity`, `WorkloadKey`, `ServiceRole`), the cluster
under `ClusterKey` and the call under `ChartCallDigest`. Its eliminator yields one `PreparedChartParts` record, and
the runtime-dependency chart request is one `ChartRequest` record of the same types, so a release passed where a
namespace is expected does not compile (`SwapPreparedChartRoles.hs`) instead of agreeing with its own call digest. A
role is unwrapped only where the Helm transaction turns it into an argument.
The execution package and the carried resource follow the same rule. The package holds its specification, plan, and
configuration digests as `ExecutionSpecDigest`, `ExecutionPlanDigest`, and `ExecutionConfigDigest`, and its node's chart
workload is the `ChartWorkloadDeclaration` record with its `ClusterKey`, not a tuple of texts. A carried resource holds
its generation as `ResourceGeneration`, its observation version as `ObservationVersion`, the settlement frame as
`CarriedFrame`, and the ownership operation as `CarriedOperation`, so an observation version passed where the generation
is expected does not compile (`SwapCarriedGenerationVersion.hs`). A role is unwrapped only where the reconciler rebuilds
a managed handle or the chain writes the settlement member.
Incus, Lima and WSL2 copy-source declare their share and guest-alias effects pending. The share
binds its provider realization and exact host and guest paths. After the share settles, the
taken alias projection binds its own call with that settled share generation. Both adapters use
the observation version from the gate that names their call.
WSL2 applies the global wall through the host wall authority, then registers its distribution
through the prepared guest-VM backend. The readiness call uses the same checked transition
as the other VM backends.
Provider readiness, stop, and delete can describe the exact journal coordinates from the managed
handle and the planned transition before entering preparation. The Incus live fixture publishes
those coordinates before calling the adapter. It also records the reservation digests for provision,
share, and alias using the retained backend, share, and alias inputs.
The legacy wire and journal rows remain readable for unmigrated routes. The plan-bound projection
checks that proposed operation keys exactly match the admitted node and projections, then retains the canonical
proposal under the plan identity. It is descriptive and grants no gate authority; canonical snapshot bytes are
unchanged. The eventual signed request and preparation check must bind the actual effect.

The checked journal in `Lifecycle.Session.withPreparedGate` mints production gates after re-reading
the committed operation. The routed `gateFor` in `Lifecycle.FrameExecutor` reconstructs a gate from
a verified signed package for the admitted node. The Cabal-private `Prepared.Fixture` writer is used
by the store-backed tests and the live-provider fixture.

**A prepared gate has one commitment.** Its six fields — plan, operation, session, fence, attempt and
journal version — are projected once, beside the gate itself, and committed by length-framing each field
and digesting the result with SHA-256. Framing rather than separator-joining is deliberate: a separator
that can occur inside a field admits two different gates with the same commitment, and neither the
operation key nor the session name is constrained to exclude one. The provider and cluster backends both
commit through that one function. Commitments are invocation-scoped — they travel in authenticated
handoff packages within a run and are never written to the protected store — so the construction is not
a durable format.

## Validation

Run `cabal test all` from `core/`. The evidence is divided by the boundary exercised:

| Suite | Contract exercised |
|---|---|
| `ProjectPlanSpec`, `SpecIndexSpec` | Exact plan/specification joins, projection and snapshot origins, hidden constructors and import boundaries |
| `AuthoritySpec`, `SessionSpec` | Root admission, durable Production mode retention, settled mode/lease refusal with whole-record-image preservation, journals and fences, closure proofs, exact retry, and every Production finalization prefix |
| `LifecycleSpec` | Refused fresh Up preserves the existing Open bound run's exact snapshot and epoch, and its read-only admission still enters the Open continuation once; a fresh Up rebinds only the bound lease a terminal Down recorded, and Down and Destroy never rebind it |
| `HarnessSpec` | Four real process attempts yield one authoritative Harness acquisition and three stated refusals |
| `HandoffSpec`, `RecursiveLifecycleSpec` | Canonical wire refusal, authenticated local process descent, root-owned settlement, and child-first reverse execution |
| `RecoveryInterruptionSpec` | Interruption and restart under exact durable state and declared host capability |
| `OwnershipSpec`, `OwnershipShippedSpec`, provider and cluster suites | Kernel identity, exclusion, origin publication, substitution refusal, and conditional release |
| `CompileFailSpec` | Nominal indices, constructor opacity, verb distinctions, and the closed service effect row |
| `CoverageManifest`, `DocValidatorSpec`, `EffectSpec` | Fixed platform accounting, documentation/plan harmony, and single effect/frame/path boundaries |

`ProviderReconcileSpec` asserts a foreign provision's resource key, exact canonical hexadecimal identity detail
and identity-derived generation from the final settlement callback. Managed provider key, generation and
observation-version assertions read the settled wrapper. Owner-text checks explicitly describe the
prepared binding they read; Direct's resource key is read from its settled managed handle.

The cursor callback-interruption case reads the actual persisted row, version and phase before any
recovery opener can report the acquisition seed. Both callback errors match their exact `IOError` message.
The source-seed controls compare actual protected acquisition records and freshly reopened journals, so
retaining an immutable in-memory value cannot satisfy the durable-state evidence.

Journal version controls present one permit to session-open and project-close in both deterministic
orders. The stale-permit control closes the earlier session first, so an older-open refusal cannot mask
the stale-version check. These ordered controls do not establish simultaneous contention; real
protected-entry exclusion is separate evidence. Ten public compiler fixtures use newtype aliases to
hold each carrier's scope and plan role independently, and a positive compiler control preserves
`OperationAdvance`'s result coercion.

`CoerceVerifiedAllSessionsClosedScope.hs` and `CoerceVerifiedAllSessionsClosedPlan.hs` use independent
newtype aliases to target the observation's two nominal roles. Its existing abstract export pin is
separate evidence; these role probes do not claim the later constructor-forgery proof or runtime
plan/scope/store authentication.

The three existing namespaced-operation recovery cases retain complete operation identities under
plain, namespaced/path and mixed-case session identities. The foreign-owner manifest case requires
`SessionRecordCorrupt` with exact detail
`"operation ownership at op." <> planKeyDigest <> ".session-a...op-1"`; the three dots are the actual
session/operation tuple separator. A corruption refusal at another record cannot satisfy this assertion.

Complete-membership controls genuinely register `op-1`, check its canonical listed membership, and
delete the operation record against its actual physical version. After mutation, close and recovery
each require `SessionOperationUnregistered "op-1"`, unchanged protected images, and the listed session's
durable Open bytes and version. They read that session record directly: manifest verification may
itself refuse the missing member. Preservation baselines follow the checked deletion and do not imply
batch rollback. The existing "an abandoned session is closed and its continuable work counted" and
"a sweep with nothing open reports no work" cases check their setup through `runEntry` or
`expect =<< inEntry` before observing counts, so a refused setup cannot masquerade as an empty store.

Stamped Closing-journal inputs pin exact malformed-number refusal and unchanged seeded records, with
controls for `7`, the maximum `Word64` and a refused zero epoch. These cases exercise Session's
numeric grammar through journal admission; they do not independently execute fence or gate admission.

Prepared-field codec controls independently pin U+0100's UTF-8 bytes C4 80, decode literal bytes and
re-encode them unchanged, preserve ASCII whitespace and empty fields in the declared nonempty-list
domain, and require the failure sentinel for malformed UTF-8. Separate prepare requests containing a
tab, newline or U+0100 require the existing exact `SessionOutcomePhaseRefused`, no callback and unchanged
operation bytes, version and protected image. Those requests exercise the seven-phase whitelist;
their refusals do not prove UTF-8 transport or generic field validation by the legacy writer.

Recorded-operation controls use the genuine three-field registered intent for first-prepare attempt `1`
and recovery abandonment. Malformed eligible later records exercise missing, invalid and noncanonical
fence/attempt refusals in both paths, with exact corruption errors, no callback or abandonment write,
and unchanged post-setup operation/session images. Recovery refusal baselines follow genuine
fencing/manifest setup and corruption; they establish no batch rollback guarantee. Attempt-boundary
controls distinguish maximum exhaustion from the existing same-fence retry refusal, verify
maximum-minus-one prepares at maximum, and read back maximum unchanged after abandonment.

Transaction wire controls separate three observations. A pure descriptor-plan data round trip pins
U+0441's independent UTF-8 bytes D1 81, actual encoder bytes, the decoder's exact `Text` and complete
re-encoding. A public session-name request containing that character instead pins the existing exact
ASCII refusal and unchanged post-setup image. A genuine ASCII `TxnOpenSession` publication supplies a
separate AfterApplying recovery fixture with an absent new target; ordinary journal entry must recover
the exact single session key, captured payload/stamp and canonical Idle successor. The Unicode data
case asserts neither identity admission nor redo authority.

Canonical Idle/Applying and stamped/unstamped opaque-byte controls accompany strict UTF-8 and bounded
number refusals. Independent trailing-LF and uppercase-hex mutations hold complete-record admission.
An Idle sequence of `18446744073709551616` and a target stamp of `18446744073709551617` must refuse
without wrapping; the latter uses a reader that actually reaches the target. Refusal baselines follow
checked mutation/readback and require exact mapped errors and preserved target images. These controls
do not establish every redo fixture's reconstruction or live process-kill/provider behavior.

Separate redo controls reconstruct the durable state from a real transition's keys, roles, desired
payloads and sequence, restoring its exact pre-transition directory and physical versions. Before the
first `TxnOpenProject` snapshot, public `readProjectJournalState` must return
`SessionProjectMissing plan` and leave canonical `CoordinatorIdle 0` metadata. The snapshot follows
that real coordinator precondition, without creating a project or manufacturing a permit. Rebuilding
through state-advancing Session APIs would not preserve those original expectations.

The shared fixture retains twenty-five prefix cases across eight kinds: seven single-target families
with three cases each, and four cases for two-target `TxnRegisterIntent`. The shared
`faithfulDescriptorCase` makes twenty-six checks. It reads Applying before recovery and compares its
sequence, kind, target expectation and desired bytes with the uninterrupted capture.
`openProjectRecoveryCase` observes Open through `readProjectJournalState` before opening the journal,
then requires the exact uninterrupted committed successor version. Target counts are checked before
publication, and `AfterTarget n` requires `0 <= n <= count`; an invalid take cannot impersonate the
full prefix. These one/two-target counts apply to this matrix, not every transaction family.

Five descriptor controls cover another requested coordinator, an out-of-plan target, an invalid role
order, an ordinary third state and a Production third state. They require exact mapped refusals and
unchanged post-setup images. The Production conflict case first materializes its valid earlier
project-target prefix, then changes the lease's physical version while retaining its original bytes;
its baseline follows that prefix and mutation. The conflict must report the real sequence, not zero.
This is conflict evidence, not batch rollback.

Production carries no injected stop or per-target crash counter. `PortabilitySpec` checks the named
crash-point identifiers across shipped modules. The well-typed
`ForgeTransactionPermitFromDescriptor.hs` controls require testing-unit-only DATA compilation and the
ordinary public-only hidden-package refusal; despite its historical name, it checks the DATA import
boundary, not permit construction. In the same testing-unit-only environment,
`ImportTransactionRunnerFromTestingUnit.hs` must refuse because Transaction is a hidden module;
a hidden-package refusal would instead mean that control's setup failed. `SessionSpec`'s named-stanza
guard requires private visibility, only Testing exposed and Transaction hidden in its independent DATA
unit, while Main consumes production Transaction from the hidden `handoff-implementation-internal`
owner. These controls establish no live provider or killed-at-every-write evidence.

Live-admission controls distinguish the retained-session broker comparison from a changed durable
marker while keeping the original session, epoch and current permit. Malformed marker text pins the
exact corruption refusal. All seven prepare names have positive controls; committed or unrecognized
requests and pre-call or unresolved acknowledgement targets refuse without mutation. Separate cases
pin live-permit closed-session refusal, a fence superseded after preparation, and genuine wrong-plan
or wrong-session gates. The prepare callback reads exact unknown fields through its held
`ProtectedSession`, without opening a nested entry, before returning.

Adapter-fixture address controls observe the actual protected store and compare its sole key with an
independent raw-plan UTF-8 SHA-256 digest and literal encoded session/operation coordinates, including
the triple-dot tuple separator. Five rows vary plan, session and operation, covering namespaces, dots,
paths, case and underscores. Fresh writes require physical version `1`; a same-session, same-key
successor keeps fence `3`, advances the caller-selected attempt from `4` to `5`, and requires a checked
physical version `1` to `2` CAS. Only that journal version comes from the store; the fixture supplies the
other gate coordinates. Canonical-address fidelity neither authenticates them nor closes the low-level
producer gap, and it supplies no live cleanup evidence.

The explicit zero-dependency controls require successful unchanged-operation and managed force-destroy
preparation, exact wrong-plan/operation and positive-attempt checks, and direct refusal of edge-bearing
descriptors without delivering the continuation. A genuine dependency-bearing managed phase first
succeeds through generic preparation, then the same descriptor must refuse through the zero-phase
entry. The generic phase case also counts fresh snapshot observations and requires receipt,
transition and gate refusals before probing. These controls establish static preparation behavior,
not a live backend's observations.

The recorded-phase acknowledgement control uses the private `recordDurableUnknown` fixture to write
a committed record and mint its matching physical-version gate. The matching version makes the refusal
exercise the recorded phase check. Recovery tests seed unknown future phases directly as stamped records.

Ordered permit controls leave a committed operation and an Open session after preparation and
acknowledgement return P2. Closing with retained P1 refuses its exact stale version without changing
that state; closing with P2 produces P3 and a Closed session. Preparing with retained P2 then refuses
its stale version before the closed-session check and leaves the operation unchanged. These controls
establish permit exclusion in the declared orders, not a simultaneous race.

The phase matrix gives every one of the 45 names a literal expected disposition, with separate
unknown-text, alias and whitespace controls. A strict declaration reader checks the 43 producer rows
against `Reconcile.PersistedJournalPhase` and all 45 against private `RecordedPhase`; comments, strings
or another declaration cannot supply missing constructors. Unsupported or ambiguous declaration shapes
refuse the inventory. Source review separately checks enum-derived decoding and the seven explicit
unresolved arms, because equal public `UnknownDisposition` results cannot prove which private path ran.
These classification controls introduce no authority producer or recovery seam.

Fence resume controls seed the actual Intent/Outcome bytes, reopen the store and observe the same epoch
settled, independently of the caller's new proposal. Separate controls pin missing/unsettled refusals,
maximum-epoch preservation, unsettled completion followed by rotation, and a delayed prepare after
`fenceOldPermits`. Their setup must succeed before record or fence-set assertions run. These are
constructed interruption states, not evidence of a process killed at each fence write.

The existing executed competitor takes a token, releases its protected entry while the parent rotates,
then presents it in a second entry. It independently observes delayed-prepare refusal or deduplication
of an initial-fence proposal to the observed epoch. The same probe succeeds on an uncrossed boundary.
Those cross-process observations complement the seeded resume matrix; neither establishes live
provider behavior or uses a production fault-injection branch.

`CoerceFenceEpochScope.hs` and `CoerceFenceEpochPlan.hs` target the two nominal axes with newtype aliases.
`CoerceOldPermitsFencedScope.hs` and `CoerceOldPermitsFencedPlan.hs` target those same axes on the fence
set. The existing `ForgeFenceEpoch.hs` targets its actual single-field constructor. These compiler
boundary controls are distinct from protocol execution and supply no additional runtime plan
authentication.

Released-origin controls observe genuine public prepare/acknowledge/advance records, distinguish ordinary
`Released` from `AdoptionReleased`, and check acceptance plus exact joined membership. Stale same-content
versions, missing or changed records, wrong keys and equal-key/equal-version records in another store
exercise registration refusal without changing the post-setup image. `ForgeReleasedIntentOrigin.hs`
targets the actual private constructor through a child import; no backend-history proof follows from it.

Profile controls mutate a genuine lease through binding, a valid closed record or same-content CAS,
then check both public openers' exact refusal, zero callbacks and unchanged available slot and store
image. Pending and matching Terminal reverse-intent frames independently distinguish recognized
ordinary refusal from allowed profile admission; they establish neither reverse-lifecycle authority
nor execution. Same-evidence opener cohorts establish one success and one consumed-slot refusal,
not a simultaneous race. Cross-process exclusion is exercised separately at the protected-entry boundary.
The constructor-child import and newtype-scope-alias coercion fixtures independently hold profile
privacy and its nominal scope role.

Local compiled process fixtures establish native protocol and root-store behavior. They do not establish live
VM, container, cluster, or accelerator acceptance. Unsupported platform rows assert the actual declared refusal;
they are not silently skipped. [Testing](../engineering/testing.md) distinguishes these gates, and the owning
acceptance phases record the live host and substrate evidence.

## Related

- [Readiness](readiness.md), [ownership invariant](ownership_invariant.md), and [ownership seam](ownership_seam.md)
- [Composition methodology](composition_methodology.md), [durable state](durable_state.md), and [harness workflow](harness_workflow.md)
- [Recovery and migration phase](../../DEVELOPMENT_PLAN/phase-18-recovery-and-migration.md)

The generic provider-start result, projection capability and fresh-managed-phase capability share
a declaration home in the private provider-start-internal leaf. That library depends only on base.
The public lifecycle imports those same types without exposing their module or constructors;
closed owning bridges and generic lifecycle code can share them without a dependency on the
public authority implementation.

The closed Colima settlement producer lives in the private colima-ownership-internal library.
It maps native applied/exact results to the matching provider-start result and wall epoch, and
supplies the private projection capability. The public adapter's unexported continuation uses
that capability to join the exact prepared journal pair, wall permit and provider-start completion.
Only a successful pair reaches LiveColimaWall; the public interface retains the same sealed values.

Colima's static owned joins retain the observed provider generation independently of the native
wall epoch. The actual generic start completion validates the matching receipt against its
managed handle, and the unexported adapter forwards that same handle and receipt into
`LiveColimaWall`. Journal variants differing only in session, attempt or physical version settle
against their own prepared call and refuse the original call. Public Apple execution remains a
separate live acceptance boundary.

A managed Colima Docker route admits only the exact Managed stage, owner, lineage and acquisition
invocation through one pure private admission function. Unavailable commands, including native
timeouts, have no captured run. After a command completes, the ownership driver retains its exit
and both streams even if the second standing check refuses; the public wrapper preserves that
capture through its subsequent toolchain check. The descriptive result reports those later
failures without granting renewed ownership or retry authority.

The Colima acquisition and cleanup preparations can select a gate after deriving the exact operation
key, unknown phase and call digest from the admitted wall or retained cleanup authority. The selector
receives the wall fence. Preparation checks the returned gate against the fence and the operation before
it constructs the opaque adapter call.

Colima teardown keeps its semantic release identity separate from the current prepared transition.
The stable backend invocation digest binds the cleanup call, plan, operation and wall fence.
A new session, attempt or journal version can prepare the same durably committed release, while
the opaque transition still retains its exact current gate. A different fence refuses preparation;
a different stable call, plan or operation changes the release identity.

The opaque prepared Colima cleanup call completes its retained Running-to-Destroyed transition
at the original managed resource generation whenever conditional release returns success, including
exact Released replay. Its result pairs that sealed phase advance with any post-call toolchain
diagnostic; a later standing failure does not withhold an already committed completion. A release
refusal completes nothing and retains its own typed error. Cleanup discovery explicitly requires an
existing Colima installation: trusted missing-tool evidence is a retryable failure, while acquisition
alone may install. A live Docker route revalidates its retained toolchain and never discovers or
installs. Pure decisions and actual native resolver-fixture results validate these choices; public
Apple cleanup execution remains live acceptance.
