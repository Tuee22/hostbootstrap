# Durable State

**Status**: Authoritative source
**Supersedes**: the claim that no production code creates `.data` or that durable carry is only planned
**Referenced by**: [readiness](readiness.md), [cluster lifecycle](../engineering/cluster_lifecycle.md), [WSL2](../engineering/wsl2.md), [Lima](../engineering/lima.md), [Incus](../engineering/incus.md), [documents index](../README.md)

> **Purpose**: Define canonical host-root authority and its typed durable-path projections, explain the
> current provider-guest alias, state what lives under the durable root and what teardown may remove, and
> name the gates that prove destroy/up/readback.

## TL;DR

- The durable root is `<project-root>/.data` for Production and `<project-root>/.test_data/<runId>` for a
  Harness run.
- Root-config admission resolves `sourceRoot` once into opaque `CanonicalProjectRoot scope rootId`
  authority. Direct-host Docker binds the matching typed canonical path.
- Provider lanes (Incus, Lima, WSL2) carry the durable root into the guest through a provider share and
  expose it at the guest-local alias `/var/tmp/hostbootstrap-demo-data`. The alias is a projection, not the
  store. kind/nvkind and the web pod mount that alias.
- The durable root holds the workload's bytes and also the provider, alias, and cluster ownership records
  (see [what lives under `.data`](#what-lives-under-data)).
- Cluster teardown never removes the durable root or its workload subtree. Cluster Delete removes only the
  plan-owned cluster state leaf beneath it.
- The root lifecycle `ProtectedStore`, catalog, journals, and receipts live outside the durable root and are
  defined in [lifecycle state model](lifecycle_state_model.md#cross-process-authority-handoff).

The direct Colima backend uses one pure socket admission predicate before profile mutation.
The longest derived Darwin socket path must be shorter than 104 UTF-8 bytes; 103 bytes is
admitted and 104 is refused. Counting bytes also holds for multibyte effective-home names.
Home acquisition refuses a planted symbolic link. Live use of an owned home that disappears
refuses before commands and does not recreate that path.

Shared POSIX identity observation, directory/file creation and exclusive opening resolve
each existing parent component through a retained no-follow directory descriptor. The final
name is looked up or opened relative to that parent. Identity lookup still observes a final
symbolic link as its own object, while a symbolic parent refuses before acquisition. The
file's regular-kind check, whole-file synchronization and kernel-held lock lifetime remain.

Shared POSIX publication retains both source and target parent descriptors and uses
linkat without replacement. Removal observes the final name and calls unlinkat relative
to that same held parent; parent synchronization fsyncs its held directory. Path-based
manifest observation and raw-entry release open their root through the shared no-follow
parent traversal, then retain the root descriptor for their existing identity checks,
raw-name walk, synchronization and absence readback. A linked ancestor cannot redirect
these operations into another directory.

Before acquisition allocates the isolated Docker-config namespace, it lists Docker contexts
when its retained stage is absent or earlier than ColimaContextStaged. The exact
colima-<profile> name refuses with a profile conflict before namespace preparation or start;
unrelated names do not collide. ContextStaged and later resumptions retain their already-owned
context. The same pure stage-threshold and exact-name decisions drive the actual acquisition
route. Command/report failures remain typed refusals and cannot reach later acquisition steps.

Context cleanup decides presence from the Docker context listing. An unlisted owned name
skips inspection and removal. For a listed name, cleanup re-enters the existing context-
directory origin without acquisition, retains its actual identity and record version across
inspection, and compares the resulting context fingerprint with the releasing record.
A missing/replaced binding or different fingerprint refuses without context rm. After rm
succeeds, a fresh listing must report the name absent before ColimaContextReleased is
published; a still-listed name keeps the durable stage at ColimaReleasing.

The private releaseManifestRemainder producer consumes the directory's live bound
ownership token and a retained raw manifest entry. Release and durable-record capability
checks precede native observation. The bound root must remain present and identical;
only below that verified root may an absent leaf or intermediate descendant count as
already released. A different present identity refuses. Exact removal stays descriptor-
relative, synchronizes the held parent and reads absence back without decoding raw names.

Cleanup captures the parsed retained manifest before the external delete and carries that
value through settlement. It projects raw docker/ and colima/ entries relative to each
bound root. Current remainders must match retained identity, kind, mode and any immutable
content/link evidence; missing retained entries require no removal. New or changed entries
refuse instead of acquiring release authority from observation. Home cache and tmp exclusions
cover each complete subtree, and admitted entries release deepest-first through the private
bound-root producer. A file introduced during delete therefore remains in place.

Before cleanup enters Releasing, a matching Managed lineage may refresh metadata proof
from the actual, strictly re-entered home, Docker-config, cache and temporary directories.
The entry retains each binding identity/version across observation and publishes the
canonical manifest before compare-and-swapping its Managed stage evidence. Unchanged
proof preserves both record versions. An interruption between those two writes leaves
Managed; ordinary readers refuse the incoherent proof until the Managed-only refresh
reconciles it. Missing or malformed proof is never recreated by refresh. Releasing and
later stages cannot refresh, so new or replacement release entries cannot broaden teardown
authority. Acquisition still publishes its manifest before first becoming Managed.

A fully Released record admits a later acquisition only with a different acquisition
invocation and actual absence of home/context objects and every prior artifact origin
and manifest record. The stage table returns BeginColimaLineage for that observation;
this is a new Reserved transaction, not a backward advance of the completed stage graph.
Its write compare-and-swaps the exact retained Released version. A foreign namespace or
residual record refuses without adoption, and a completed acquisition invocation cannot
replay. Repeated completed cleanup remains command-free; its old invocation cannot act
on the new Managed transaction.

Cleanup consumes the same stage table. Only an exact live profile wall/runtime,
machine identity/epoch and retained profile/disk origin allow Managed to freeze into
Releasing; its distinct cleanup invocation is durable before the table permits delete.
Reported profile absence and kernel disk absence feed the subsequent settlement
decisions. Docker-context absence and exact protected-stage versions remain required.
Final namespace release first revalidates the retained home/cache/tmp bindings and
absence of the already-released context and reported-object bindings. Repeating a
completed cleanup verifies actual root and artifact-record absence before retaining
Released without a tool command; foreign roots, residual records and incompatible
partial stages refuse without reacquiring authority.

Acquisition holds one native protected-store entry across namespace preparation,
start and settlement. A failed start or refused post-start report retains Prepared;
it does not publish Managed evidence. Prepared re-entry with an already-present
profile has an unknown start outcome and cannot adopt it. Competing calls on the
same scope serialize through the real entry lock: only one can create, and the
other observes exact Managed evidence or receives an entry refusal. Static collector
cases verify those driver outcomes with real temporary namespaces and protected
records; the direct-Colima live confirmation remains in Apple Silicon acceptance.

Acquisition namespace preparation, Prepared start, evidence-bearing settlement and exact
Managed re-entry consume the same total stage decision table. Fresh unclaimed namespaces
must have no objects or artifact records; staged and Prepared directories re-enter their
retained identity bindings. An already-present profile under Prepared is outcome-unknown
and refuses before creation origins, start or machine observation. Only an absent-profile
start decision permits the call; successful start readbacks and joined artifact/wall proof
provide the distinct created-profile observation used to publish Managed. Ordinary exact
Managed re-entry consumes KeepColimaStage after its full observations.

Docker-config parent directories below the protected plan root have shared origin records.
Preparation creates each missing parent through the shared no-follow row inside the entry;
an existing unrecorded parent refuses adoption. Later preparation and live start, artifact,
settlement, Docker and cleanup paths re-enter the retained parent identities. Missing or
replaced owned parents refuse, even if the context directory itself kept its inode.
Parent keys derive from the relative component sequence with lossless length-prefixed
character words, so profiles sharing a parent re-enter one binding. Cleanup checks those
identities and removes empty created parents child-first, retaining any nonempty directory
and its record for shared or foreign contents. Repeated completed cleanup does not recreate
a parent. The prepared driver performs no recursive parent mkdir before ownership entry.

The manifest walk retains its root and parent descriptors. Entry status comes from fstatat
with AT_SYMLINK_NOFOLLOW, and link-target bytes come from readlinkat against that parent.
The normal path observer brackets the root open and uses this same descriptor observer.
Renaming the root and populating its old pathname cannot redirect the retained walk. Each walk
opens an independent stream relative to its held directory, so read offsets do not leak between
observations. A failed
fdopendir closes its fresh descriptor; a successful stream closes the descriptor it owns.

Manifest paths are raw bytes, validated by one POSIX slash grammar on every host. Directory
names and link targets enter through raw descriptor-relative APIs; rendering hex-encodes the
same bytes and parsing retains them without UTF-8 decoding. Locale and invalid UTF-8 names
therefore cannot change the stored path. Diagnostics alone escape non-ASCII name bytes.

Colima remainder cleanup rechecks its protected parent, then passes the retained root identity
and observed entry to the shared POSIX raw-name primitive. The primitive checks the opened root
and target identities, traverses raw components no-follow through held descriptors, and refuses
foreign owners or unsafe entry kinds/modes. unlinkat, parent fsync and authoritative absence
readback complete each removal. A replaced root, replaced target or symbolic parent refuses.

The shared POSIX ownership manifest observes owned namespace entries without traversing symbolic
links. It refuses unsafe directory or file permissions, multiply linked regular files, foreign
owners and unsupported object kinds, and bounds immutable file content to 4 MiB. Its kernel suite
checks exact entry kinds and refusal reasons. A separate foreign-owner family measures whether
the gate process can actually change a fixture's owner; unavailable hosts report and assert that
refusal. Windows keeps the cases and asserts the row's total Unsupported result. These are local
kernel checks, with the evidence limits in [testing](../engineering/testing.md); they do not establish
crash-durability acceptance.

## Current Status

The current demo does create and carry durable state:

```text
host project root/.data
        │ provider share (drvfs, Incus disk device, or Lima mount)
        ▼
Linux environment's substrate-specific mounted path
        │ provider-local guest symlink
        ▼
/var/tmp/hostbootstrap-demo-data
        │ Docker/kind extraMount
        ▼
/var/lib/hostbootstrap-demo-data
        │ pod hostPath
        ▼
/var/lib/hostbootstrap-demo-data/web
```

`/var/tmp/hostbootstrap-demo-data` is not the canonical store or a portable host path. It is a
provider-guest projection used where the Docker daemon runs inside WSL2, Incus, or Lima. On direct
Linux, Docker must receive the canonical absolute host `.data` path; kind/nvkind then projects that
source into the node path. The web pod mounts the final `/web` directory from the kind node.

The canonical host directory is `<project-root>/.data`. Provider setup creates it, carries it into the
VM/container topology, waits for the share, and reconciles the guest alias. The direct Linux GPU lane
instead receives the canonical absolute host directory from root admission; it does not substitute the
guest alias.

Two gaps stand against the target contract in [root authority and alias target](#root-authority-and-alias-target)
and [production and test profiles](#production-and-test-profiles):

- The kind-node and pod path (`/var/lib/hostbootstrap-demo-data`) is one value, `demoInNodeDurablePath`,
  which the exact plan projection (`demoScopeProjection`) carries and the Kind node mount target, the chart's
  `durable.nodePath` values, the accelerator daemon manifest, and the node-readback diagnostics render from. The
  guest alias (`/var/tmp/hostbootstrap-demo-data`) is the projection's alias target, and the guest-alias spec, the
  share-mount restore, the provider mount, and the guest-alias probe description render from it.
- The demo's provider, mount, and teardown consumers read the cluster profile from the projection: a step that holds
  an execution takes the digest-checked `demoScopeProjection` through it, and plan authoring and reverse callbacks,
  which run before or apart from a retained plan, take `demoAuthoredScopeProjection` of the configuration the plan is
  built from. `HostBootstrapDemo.Commands` names no `clusterProfileOf`. The host durable root those consumers create
  and share is still `ensureProfileDataPath` over the process working directory (`runVmUp`, `runCopySource`, and
  `withHostAcceleratorExposure`) rather than the projection's `scopeHostDurableRoot`, which derives from the
  configuration's source root.

The [worked demo phase](../../DEVELOPMENT_PLAN/phase-24-worked-demo.md) owns those consumers.

### What lives under `.data`

The durable root is not workload-only. The provider, alias, and cluster backends keep their ownership
records beneath it, so copying, restoring, pruning, or hand-editing the durable root also changes those
records. The same layout appears under `.test_data/<runId>` for a Harness run.

The provider ownership driver publishes its records through the shared record tape and inherits
the protected store's durability contract, defined by the [ownership seam](ownership_seam.md).
A source guard covers the provider facade and its whole module subtree: filesystem imports are
explicit read-only observations, each record-tape publication is applied, and the tape applies
the store's compare primitives. The provider boundary adds no second durability window.

A guest-alias take stages its symbolic link beside the alias at
`<alias>.hostbootstrap-shipped-<record-key>` and binds that inode before publication.
Recovery retains that exact inode, checks the alias target, and withdraws the staging name.
Give-back also withdraws the recorded stage before forgetting the record. An unbound intent with
an absent alias can remove only an exact staging link; an alias occupant or a different staging
object preserves the record and object for inspection. A record for another target or a non-absent
origin is malformed and authorizes neither take nor give-back.

| Path under the durable root | Written by | Contents |
|---|---|---|
| `web/` | the web workload, through the pod hostPath | workload bytes; no lifecycle authority |
| `.provider-state/` | the demo's exact provider and share backends | provider and provider-share ownership records |
| `.hostbootstrap-alias-authority-v1` | the guest-alias ownership transaction, from inside the guest | the protected store holding the alias's ownership record; the directory remains after the alias is given back |
| `cluster/<driver>/state/` | the plan-owned cluster backend | cluster ownership, lock, and exposure records, and `cluster.kubeconfig` |
| `cluster/<driver>/config.yaml` | the plan-owned cluster backend | the canonical cluster config, bound by digest to the cluster records |

`<driver>` is `kind` or `nvkind`. The root lifecycle `ProtectedStore` (mode, leases, snapshots, journals,
the reverse-root intent row, and the recovery-open map rows) is not under the durable root: it lives at
`<project-root>/.hostbootstrap/authority/<project>`. The root prepares and settles durable frame operations
and sends only signed, bounded rooted responses; children return observations and receipt confirmations,
never raw record keys or versions. The share and alias carry workload bytes and the backend records above,
never that root store. A terminal receipt confirmation must name the completion digest retained by its
root session. Forward node observations bind the node and ordered projected operations to their taken or
unused gate states and carry any resource settlement bytes; the root checks the node, projection order, and
settlement frame against its plan. The private journal settlement path checks every prepared gate and resource
predecessor under one protected lock; its private resource owner validates and writes a canonical member before
acknowledgement. The forward root coordinator uses that path and rechecks the operation fence inside the same
protected entry that records new intents. Journal closure is serialized and an exact in-process close retry does
not write again. Reverse preparation uses the same journal; the root validates each teardown observation and
records released, foreign-retained, or terminal failure under its prepared gate before replying. That observation
does not itself create resource settlement evidence. The reverse executor now passes its gate into core-managed
actions and checks its plan, operation and fence before the backend. The retained cluster cleanup backend records and compares routed generations and fences while holding its own
ownership lock. This rejects an older request after the newer fence has reached that store. For routed cluster
cleanup, the root now holds its journal entry from gate issuance until the matching child settlement, so root
supersession cannot race the in-flight cleanup. Tests exercise competing independent handles and processes,
release, and refusal of the superseded lease. The fenced backend checks the gate against the admitted plan and
derives the cluster target from that plan's project, profile, and snapshot root. Cross-plan and incomplete
gates refuse before target-state creation. An opt-in live Kind fixture verifies the routed fence and cluster
origin retirement through the recursive child process. Reverse resource settlement remains open in the
recursive lifecycle phase. In both forward and reverse exchanges, the root closes the
journal before publishing the terminal report and persists its canonical acknowledgement before advancing the
session and releasing `ReceiptRecorded`.
The reverse resource settlement wire form carries exact predecessor and successor bytes with each frame and
resource coordinate; it is descriptive until the rooted session checks and persists it.
The private reverse journal settlement path accepts only the recovered owned-to-released transition for
its attached frame and operation, checks the live gate and exact predecessor, and persists before acknowledgement.
The routed reverse child supplies that evidence to the journal before the root publishes settlement.
The private resource owner derives that transition from the canonical owned predecessor, preserving every
coordinate and changing only its disposition; the root verifies against the same derivation.
The private reverse prepared-gate envelope can carry an exact predecessor or explicit absence beside a
canonical fenced gate. It grants no authority until the root signs the enclosing response.
The root reads that predecessor against the attached frame and live gate, includes it in the signed reverse
preparation, and rechecks the same bytes inside the cleanup lease before exposing the response. The reverse
executor validates the envelope and passes the predecessor to the admitted node, which reports a canonical
release transition. The root requires it to match the predecessor retained under the cleanup lease and
checks the live journal gate before acknowledging it.
The rooted settlement owner admits the signed exchange and checks any existing row before its journal
continuation. New settlement addresses include the attached frame's authenticated opening nonce. A legacy
row can be replayed only after the stored frame attachment, operation session, and fence identify its
attempt and the exact physical successor confirms a release. A separate retry needs proof the prior attempt
finished. Ambiguous, foreign, or unknown effects leave the protected store intact. For a reverse
resource release, that continuation validates the live gate and exact resource,
checks that the checkpoint names the attached frame, session, node, and ordinal and carries the
exact release transition, then publishes and reads it back in the same protected entry before writing the
released resource and acknowledging the operation. The root publishes its response only after those writes;
an interruption can therefore leave the exact checkpoint before either journal write. The relay terminates
on an outer settlement refusal. The recovery reader joins the stored checkpoint to the abandoned operation's
session and fence, the original attached frame nonce, and the current protected entry. It replays the
resource compare-and-swap and records `Released` in the original journal without calling the backend.
The abandoned Harness sweep reads the recorded catalogs for the verified run and earlier broker generations.
It matches the project, scope, store, and verified root snapshot to the catalog header, then uses the stored
child plan digest and requester path to locate the exact attachment and journal. It reconciles matching
checkpoints before interpreting the child journals and requires every recorded child session to close before
admitting the current broker.
After admission, the sweep publishes the same child projection under the current broker generation's
catalog address. It compares all retained projections before publication and preserves each earlier catalog.
If the sweep is interrupted again, the next recovery can locate the attachments and journals opened
under the previous broker.
When the recovered child attaches, the current broker checks the live root authority and selects that
child’s physical plan from the rebound catalog. The protected journal opens only when the attached store,
catalog, frame, direct requester path, and session token match the selection. The operation fence and
permits belong to that physical child journal.
The sweep verifies the complete catalog topology and checks that every archived entry for a child names
the same physical plan before replaying a checkpoint. It reads each resource and the dispositions of its
operations under that physical plan. It checks the complete combined resource set against the root snapshot
before finishing pending release publications. A child resource stored at a second address refuses the set
and leaves the pending predecessor unchanged.
Before publishing a Harness or Production catalog, the root publishes the non-secret canonical snapshots of its
projected children. Each version-one snapshot is keyed by the project, run scope, store, root plan,
parent, child, and physical plan digest. A repeated publication accepts the exact version and bytes.
The catalog verifier joins the retained specification, configuration digest, canonical bytes, and child
frame before exposing a snapshot for recovery.
A migrated acquisition derives its catalog address from the verified candidate and the admitted acquisition
journal. The original catalog keeps its address and canonical bytes for settlement of the original plan.
Before freezing the source revision, migration verifies its retained topology and checks unresolved effects
under the physical plans that acquired the source resources. Their sessions must close before the source
lease can cross the migration barrier.
The migration reverse entry records its selected revision, exact broker and lease, and verb before
settlement. Finalization preserves a durable terminal intent for replay. Fresh Up verifies the terminal
Destroy intent and the closed lease before reopening the selected journal and clearing the retired
invocation's routing records. A root-local release checkpoints
the exact predecessor and observed successor before publishing the resource and acknowledging its journal.
Replay consumes the same checkpoint when either of those writes was interrupted.
Recovery decodes the lift term for each retained parent-to-child descent and composes the child’s
root-relative route through its admitted ancestors. Every cataloged sibling retains its own route.
A container route requires the placement archived
for that exact child snapshot. Each recovered container layer omits generated configuration delivery.
The signed recovered-frame batch joins those snapshot bytes to the physical predecessor of each member in
frame order. The receiver checks the child plan, frame, adapter revisions, and complete recovered-set digest
before handing the batch to its execution continuation.
The private routed-gate codec carries distinct operation-fence and broker-generation fields. A private journal
bridge selects the child plan from the rooted catalog and checks live root authority before opening its operation
session and observed fence. Production reverse entry, while holding its project run-liveness lock and before
opening new child sessions, enumerates each cataloged child journal. For open sessions it fences prior permits,
interprets the complete session and operation manifest, and admits the current broker only after closure.
The fence evidence names exact session and operation pairs from the same protected entry as the verified
manifest and interpretation. A legacy recovered-session marker earns its broker generation only from
independent terminal evidence matching that session. Unknown effects refuse recovery. A replacement rooted operation session includes the observed fence in its
identity, preserving its closed predecessor. The producer and executor use the fence-bearing gate form;
remaining validation and managed reverse integration are tracked in
[the recursive lifecycle command phase](../../DEVELOPMENT_PLAN/phase-17-recursive-lifecycle-command.md).

## What is implemented

- `HostPathShare`/`ShareReconcile` describe the provider-specific host-to-guest carry.
- A harness run's two owned host-local objects — its `.test_data/<runId>` generation and its generated
  sibling `<project>.dhall` — record their ownership as the **one canonical `OriginRecord`** in the
  protected store, under one record key each. The encoding is a single fixed line carrying the record
  version, the kind, the prior identity-or-absence, the intended payload digest for a file, and the bound
  identity, so a record either owner writes is readable by the other and a version tag means one thing.
  The record is published before the object exists and the identity binding is a second compare-and-swap
  against the exact version the publication left, so the window between them is a durable state recovery
  reads rather than a state it has to guess at. Generated-config recovery removes matching unbound
  payload only while the identity observed at entry still matches after its read. Successful recovery
  withdraws the key-derived staging name before forgetting, and a bound record whose target is already
  absent settles without a conflict. Refusals retain exact record bytes.
- WSL2 uses the host drive exposed by drvfs, Incus attaches a disk device, and Lima declares a mount.
- `HostBootstrap.Substrate.Provider.Reconcile` settles provider shares into an opaque nominal
  `ManagedProviderShareHandle` that retains the exact managed provider origin. A share is an owned object
  of its own: the prepared Incus backend publishes its origin record through the protected store before
  the device is attached and binds the device's identity — a digest of exactly the kind, source, and
  target the declaration names — from what the provider reports afterwards, under the instance standing
  re-taken on both sides of that readback. Direct settles only the canonical already-local identity share.
  Share preparation requires the exact provider key in its operation descriptor's dependency set before
  probing or invoking the prepared continuation. Its retained provider reprobe runs afresh; a failed
  Incus observation or Direct egress refuses preparation without attaching a device.
- Durability at that boundary is inherited rather than restated: every durable byte a provider transaction
  publishes is the protected store's compare-and-swap, so the partial-write and partial-unlink windows are
  the store's own contract and the provider driver names no mutating filesystem primitive.
- `HostBootstrap.Substrate.Provider.Alias` consumes that managed share together with the exact opaque
  managed Running provider, and runs the alias's take and give-back as one shipped ownership transaction
  (`guestAliasOwnershipTransaction` over `HostBootstrap.Ownership.Shipped`) whose single durable record
  recovers every crash window without adopting an exact-looking pathname (see
  [root authority and alias target](#root-authority-and-alias-target)). The demo's `runExactVmShare` retains both managed authorities inside
  `withProviderShareSettlement`, derives a fresh provider capability, and narrows it through
  `discoverStrongAliasBackend` for `reconcileNodeGuestAlias` before registering the share's runtime
  dependency.
- The demo's `copy-source` action uses the managed route (`runExactVmShare`) for Incus, Lima, and WSL2.
  It binds the share effect before mounting and the alias effect once the share settles. The alias reaches
  the shipped ownership row and authority record through that prepared gate. The per-backend view is in
  [ownership invariant](ownership_invariant.md#per-backend-clause-matrix).
- Provider and direct-host paths create the host durable root. Provider guests establish
  `/var/tmp/hostbootstrap-demo-data`; the direct-host Docker handoff consumes the typed canonical path.
- Root lifecycle frame/teardown callbacks receive `CanonicalProjectRoot scope rootId` separately from
  `BinaryContext`, and the host-mount adapter accepts only a `CanonicalHostPath` carrying the same
  indices.
- `teardownPlan` consumes the exact `ProjectPlan` and its already admitted `CurrentFrame`, then projects
  that frame and its descendants deepest-first and in reverse forward order within each frame. Its
  `TeardownPlan scope planId frame verb` retains the plan's stable step identities, operation keys,
  reverse policies, and declared callbacks without running them.
- `openTeardownForest` consumes that projection alone. Its forest, progress, authorization branches,
  closed local/descent work, successors, completion, and settled-destroy proof retain the projection's
  nominal `frame` index. Only `LocalWork` exposes a declared reverse runner; existential `DescentWork`
  exposes only the exact immediate topology edge, and branch-specific attempts retain their origin forest.
  The forest itself authorizes nothing; effects are authorized by the root's rooted frame execution and
  receipt-bound release (see [lifecycle state model](lifecycle_state_model.md#cross-process-authority-handoff)).
  `nextTeardownWork` searches for schedulable fresh work before retrying failed work, so an independent
  sibling cleanup can progress while the failed branch stays outstanding. Ordinary parent work remains
  blocked until its children settle.
- Project-container, kind/nvkind, and pod configurations carry the directory to the web workload.
- Cluster teardown never puts the durable root or a workload subtree in its filesystem removal set. Down
  removes nothing and preserves both the data path and the derived state path. Delete removes only the
  derived state path. For a plan-owned cluster that path is the state leaf
  `<durable root>/cluster/<driver>/state`, beneath the durable root; a plan resolved without plan ownership
  (`resolvePlanWithDriver`) uses `<project-root>/.cluster/<cluster name>`, outside it.
- The closed cluster backend keeps its ownership metadata in that plan-derived state leaf, inside the
  durable root, with `config.yaml` beside it. Component-wise no-follow traversal creates and parent-fsyncs
  only that exact leaf. Self-bound `prepared`/`executing`/`managed` origin records retain the state, lock,
  record, config/kube snapshot, and complete node-container identities needed for crash recovery and
  conditional cleanup. The single retained cleanup (`releaseRetainedCluster`) derives one ordinary
  `RetainedClusterProjection` containing only name, node names, state directory and kubeconfig path.
  That view carries no durable root or ownership authority. Release opens only the store at the projected
  leaf, refuses while its exposure record exists in the same protected entry,
  and removes the managed origin only after independently proving every retained node container absent. A copied record, replaced namespace object, or uncertain deletion preserves
  origin state and cannot widen the removal set beyond the leaf. Because the leaf sits inside the durable
  root, editing or restoring the durable root edits the records `releaseRetainedCluster` reads.
- The same removable state leaf carries the cluster-adjacent exposure record. Its pending state precedes
  relay creation and binds the exact plan resource, cluster identity/generation, immutable image, semantic
  targets, owner digest, and fresh operation nonce. Its managed successor adds only the runtime-inspected
  relay identity and complete loopback mapping set. Recovery re-inspects those exact facts; release removes
  by identity, proves absence, and only then deletes the record. A stopped relay remains releasable after
  exact identity and label authentication with an empty port map; forward recovery releases it and creates
  a fresh operation, identity and mappings. Stopped state cannot produce a resolved endpoint. Malformed
  canonical records and refused removals leave the ownership evidence in place. Cluster cleanup refuses while the exposure
  record exists, so the durable host root and the release order remain outside caller discretion.
- The implemented direct-Colima adapter likewise keeps control ownership outside the workload payload. Its
  self-bound origin and isolated `DOCKER_CONFIG` live under the exact plan root's `.hostbootstrap/colima`
  state leaf, while one 128-bit plan/lifecycle token names the isolated Colima/Lima/cache/temp home and
  reusable lock beneath the effective user's home. Before either named namespace is created, the origin
  records absence and a fresh nonce. Managed state retains both namespace identities, the 20-GiB-root plus
  `total-20`-GiB-data wall, stable machine/context, and the complete directory/artifact manifest. Separately
  journaled cleanup enters `releasing` before `colima delete --force --data` and may remove only the exact
  manifest-listed namespaces after proving profile/data/context absence. Outcome-unknown, replaced, or
  foreign state retains its evidence and cannot widen cleanup to `.data` or another project namespace. This
  source boundary and the [cluster-lifecycle, budgets, and cordoning
  phase](../../DEVELOPMENT_PLAN/phase-16-cluster-lifecycle-and-cordoning.md) gates are closed. Recursive adoption
  remains in the [recursive-lifecycle-command
  phase](../../DEVELOPMENT_PLAN/phase-17-recursive-lifecycle-command.md), while the
  [worked-demo phase](../../DEVELOPMENT_PLAN/phase-24-worked-demo.md) owns its concrete consumer.
- The one root `project up` entry persists the recursive plan catalog. After the acquisition journal
  revalidates the live global lease, protected snapshot, and plan digest, the entry admits the catalog and
  compare-and-swaps one bounded canonical manifest under a record identity naming the root plan's installed
  project, stable profile, and broker epoch. That identity is encoded through the store's own injective
  record-name encoding, so a Harness profile — which names its run — addresses its own record rather than an
  illegal key. The manifest length-frames every variable-width value, counts every list, refuses rather than
  truncates at both an admitted-edge and a byte ceiling, and carries digests instead of any raw configuration
  payload. An exact retry and a compare-and-swap loser both converge on the record already present because the
  decision comes from the strict readback; other publication failures retain the protected-store error.
  Conflicting bytes refuse before the command reservation and before
  any lifecycle effect.
- Root-owned frame session rows use the root plan digest derived from the admitted catalog, its catalog
  identity, and frame. Canonical ancestry and direct single-edge openings have distinct key families, so
  both can coexist for a nested frame without letting a request select another row. A direct opening must
  name an admitted non-root frame. The opened row frames
  the root-selected requester path, opaque session token, fixed stage, and first nonzero ordinal, and carries
  no predecessor-response digest, because at that point nothing has been answered. Its attached successor
  nests the exact opened bytes with the admitted nonce and the lowercase SHA-256 digest of the complete signed
  `Opened` response, and the compare-and-swap consumes exactly the opened version the caller read back. An
  exact replay returns the attached version already present without a second mutation; anything that is
  neither the exact opened row nor the exact attached row refuses. Unknown preparation and settlement
  keys also include the root-selected session token. The token includes the opening mode, so even equal-path
  forward and direct reverse sessions address distinct rows; exact replay within one mode converges.
- Before the root kernel publishes a prepared reverse-descent row, a private pure decision validates the
  retained frame, authority, observation, package, and size facts. Protected-store entry, compare-and-swap,
  and strict readback remain in the kernel; a refused decision publishes nothing.
- A recoverable reverse edge keeps its handoff token in one root-store map row, because the token is fresh
  random bytes and cannot be recomputed from its binding. `registerRecoverableAdmittedHandoffEdgeKernel` keys
  the row `recovery-open.<digest>` by the digest of a framed `hostbootstrap/recovery-open-map` identity
  (project, scope, store, broker epoch, verb, verification-key digest, binding input, and adapter). The row's
  version-1 `hostbootstrap/recovery-open-record` bytes frame that identity, the rendered binding, and the
  token. The first registration mints the token once and publishes the row by an absent-only
  compare-and-swap (`ExpectAbsent`) with a readback at version 1; a later registration reuses the token from
  the row, and when the planned-edge token record is already `granted:` it rotates the row by
  compare-and-swap to a fresh token. Pure readback decisions compare the retained map version and bytes and
  distinguish an already granted token; the protected entry owns every read and write. The state table is canonical in
  [lifecycle state model](lifecycle_state_model.md#cross-process-authority-handoff).

Together these facts make `.data` host-carried state rather than frame-relative guest state.

### The reverse-root terminal row

The Production reverse-root intent row lives in the root lifecycle store, not under the durable root; it is
described here because its retained terminal form is what lets a durable Down be followed by a Destroy or a
fresh Up. The verb-level transitions are canonical in
[lifecycle state model](lifecycle_state_model.md#typed-lifecycle-transitions).

Pending publishes the exact successful-Up source coordinates; Committed adds the sole successor broker, mode,
and bound-lease bytes; Terminal preserves that complete descriptor after the exact root subtree and
independently enumerated frame sessions have all settled. Down requires the root `SubtreeSettled` proof.
Destroy additionally requires the unique-root `DestroySettled` proof. Committed-to-Terminal is one
compare-and-swap followed by an exact version-and-bytes readback, and an exact Terminal retry performs no
mutation. Ordinary admission recognizes Terminal as settled, but Pending and Committed remain exclusive
owners.

Before Pending, the root retains a version-one commitment to the exact closed source sessions and their
operation records. Each root-local reverse session also has a version-one receipt binding the project,
store, plan, source and target generations, verb, session, and operation to the committed intent. A
receipt alone grants no authority; admission checks the independently enumerated paired manifest and the
source commitment. Before acknowledging a root-local outcome, the live prepared gate records its kind
and exact detail in a version-one outcome row. A row without the matching acknowledged operation phase
does not prove settlement. A legacy intent may acquire its missing source commitment only from an
independently verified exact source set. Legacy outcome details likewise require independent evidence
of their exact kind and detail. An unknown outcome, changed receipt or detail, or insufficient legacy
evidence leaves the retained records unchanged.

| Row versions | Written by | Next |
|---|---|---|
| 1, 2, 3 (Pending, Committed, Terminal) | the first reverse verb (Down or Destroy) from the source lineage | Destroy continuation (after a Down terminal) or fresh Up |
| 4, 5, 6 (Destroy Pending, Committed, Terminal) | a Destroy continuing a settled Down: it verifies the version-3 Down terminal against the current mode, lease, snapshot, source rows, and closed sessions, allocates one fresh Destroy broker generation, and advances the same row | fresh Up |

Fresh Up deletes a terminal row when it rebinds a closed Production lease or the lease a terminal Down retained:

| Path | When it runs | Accepts | Readback |
|---|---|---|---|
| Fresh Up, in run-lease admission | an Up rebinds the closed Production lease, or the bound lease a terminal Down retained exactly as that Down recorded it; this is the ordinary path after any Down or Destroy | a terminal at version 3 (Down or Destroy) or version 6 (Destroy), whose broker generation is strictly older than the new one; anything else refuses as a reverse root in progress | compare-and-delete at the observed version, with no separate absence readback |
Fresh reverse admission runs only when the intent row is absent; a retained row is handled by the existing
intent transition. A crash after terminal consumption is safe because the independently durable new Up source
can recreate the absent Pending row.

## Durability boundaries

The carry and its same-run protocol are implemented:

- Production and Harness reverse traverse the admitted recursive plan child-first and settle exact teardown
  evidence before a terminal close can be authorized.
- The provider/share operation owns the guest mount, and the guest alias holds the four ownership clauses over
  the Docker-daemon-visible durable path. Down retains that exact alias and its ownership row across provider
  stop/restart; Destroy gives it back after child teardown. Kind/nvkind projects that alias into the node and pod.
- Chart and standalone service placements use signed immutable activation revisions whose durable directories
  are mounted into their exact runtime frames.
- Each Harness variant retains one exact plan and `.test_data/<runId>`. `AssertAcrossRestart` places the durable
  write/read pair around a settled destroy, protected fresh broker generation, exact snapshot rebind, and
  second forward; stable released resource members admit only a strictly newer owned generation.

Live confirmation remains substrate-specific evidence. The worked-demo phase records linux-cpu, while the
Apple, NVIDIA, and Windows acceptance phases record the same invariant through their declared providers.

## Root authority and alias target

Root-config admission resolves relative `sourceRoot` against the stable project-home anchor owned by the
selected root config, then verifies and canonicalizes it once. For a config in `.build`, the anchor is
the parent of that directory; otherwise it is the config's containing directory. A relative root must
resolve to the canonical anchor or a directory beneath it. The comparison includes a trailing separator,
so a sibling such as `project-evil` cannot satisfy confinement under `project`. Admission checks the
canonical root, so a link that redirects a relative root outside the anchor is refused. An absolute configured root is exempt
from relative confinement.

`withCanonicalProjectRoot` (`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/ProjectRoot.hs`) mints only
the fresh rank-2 `rootId` in `CanonicalProjectRoot scope rootId` and takes no scope witness. The caller's
consumer fixes `scope` by unification.
`withSiblingValidatedProjectConfigRoot` (`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Config/Schema.hs`)
is the admission that binds that scope to its config codec. The root is the source of direct-host durable
paths, and its identity cannot escape the continuation that admitted it. Missing roots, wrong-kind
paths, escapes, and resolution failures, including an embedded NUL, return a typed refusal before the
continuation runs.

Both root and path make `scope` and `rootId` nominal, so coercion cannot relabel their admission.
`CanonicalHostPath` construction is private, and the host-bind adapter requires the root and path to
carry the same `scope`/`rootId`; raw `FilePath`, redirected roots, and cross-root projections are rejected.

`ProjectPlan` admission retains the canonical root under the exact lifecycle scope, and its pure reverse
projection preserves the same plan and frame identities. The target contract derives every durable-path
boundary projection — guest alias, container, kind node, and pod — under that same identity; today only the
host durable root is projected (see [current status](#current-status)).

Alias reconciliation remains necessary only for provider guests. It is a typed projection operation,
not root discovery or authority.

Guest-alias classification belongs to the prepared route in
`HostBootstrap.Substrate.Provider.Alias` (`core/hostbootstrap-core/src/HostBootstrap/Substrate/Provider/Alias.hs`).
Its sealed `AliasCallResult` is described by the total `aliasCallResultView` projection to
`AliasCallResultView`: created, repaired, already exact, foreign, conflict, unsupported, or failed.
This read-only view grants no ownership or cleanup authority. A foreign link remains unmanaged even
when its pathname and target match the declaration.

Prepared give-back also requires the settled managed alias and its exact positive observation
version. Zero or stale versions return a structured refusal before any guest call. The shipped
release compares the link with its recorded kernel identity; a replacement and its record remain
untouched on conflict. Successful release forgets the record after unlinking the alias, while the
durable target and its `.hostbootstrap-alias-authority-v1` directory remain.

The production entry is `reconcileNodeGuestAlias` in
`HostBootstrap.Substrate.Provider.Alias` (`core/hostbootstrap-core/src/HostBootstrap/Substrate/Provider/Alias.hs`).
It takes the step execution, the strong alias backend, the planned provider with its managed `Running`
handle, and the planned `DurableShareResource` with its managed `Provisioned` share handle, and refuses with
a `Conflict` when either handle's key differs from its planned resource. Through the plan, it traverses the
alias node's exact `PlannedEdge` to the durable share, uses the managed mounted-share handle, and runs the
share's readiness probe at prepare time. The caller cannot supply or omit the edge or substitute a retained
`Ready`. `withPreparedOperation` checks the gate before it runs the alias's complete dependency snapshot
itself. Its private matching step binds the fresh observations, exact ordered dependency keys, plan,
operation and call digest to the descriptor and gate. It runs the required share probe once and returns
the matching `PreparedOperation`/`PreparedPreconditions` pair only after those checks; the alias caller
does not pre-seal a set or run a second traversal.

The reconcile kernel (`completeReconcile`, or `completePreparedUnchanged` over a prior commit proof) takes
an `Unclassified` handle in the `Observed` phase and returns a `ReconcileResult` in the `Provisioned` phase
for the `DurableAliasResource`. `settlePreparedGuestAliasCall` maps the shipped transaction's answer onto it:
a link the call created settles `ManagedResult` with `Created`; a later call for the same alias path and
target that finds the exact link its record already bound settles `Unchanged` when the caller passes the
`PriorCommitProof` of an earlier settlement and `Repaired` without one; conflicts report the expected and
observed identity. `reconcileNodeGuestAlias` passes no prior proof, so a rerun of the node route over the
link it created settles `Repaired`. An exact-looking link with no record returns `ForeignResult` with an
`Unmanaged` handle, not mutation/deletion authority. `reconcileNodeGuestAlias` surfaces those outcomes as
`GuestAliasReconciled` with its `ChangeView` or `GuestAliasForeignRetained` with its `ForeignObservation`. Destructive cleanup requires the managed handle and matching opaque ownership
receipt; it never removes an alias merely because its pathname matches. An IO or probe failure is a
`Failure` in `ReconcileError`, not an alias state.
Alias reconciliation may mint a receipt only when the backend holds all four
[ownership invariant](ownership_invariant.md) clauses. The three provider guests are built from different
artifacts (an Incus image, a Lima template, a WSL2 distribution) but run the same Linux distribution
release, Ubuntu 24.04, and the same shipped project binary, so the same row serves WSL2, Lima, and Incus —
which is why the frame axis has three constructors and the ownership row set has two platforms plus one
transport, rather than one implementation per provider. Clause support still depends on the filesystem
behind each share (drvfs on WSL2, the Incus disk device, the Lima mount), which is why
[validation](#validation) runs the alias gate on every provider guest. Provider discovery runs one
listing for daemon reachability and permission, the guest's `true` probe, then provisioning egress.
It accepts only raw outcomes, retains each executed probe's answer, and propagates a blocking observation
only to the unrun suffix. Its fresh capability is indexed to the exact opaque managed provider
resource/backend/generation. The alias backend requires the retained daemon and VM observations,
narrows that capability without an independent executor, and also requires the exact opaque managed share
authority. It does not repeat the listing under a separate permission slot.

The alias's clauses are the row's, so which lock front end a particular guest happens to carry is not a
question the protocol asks: a transaction addressed to that frame is carried to a process of this same
binary there, and that process takes the kernel lock itself (see [ownership seam](ownership_seam.md)).
Establishing the binary in the guest is the precondition, and the
[worked-demo phase](../../DEVELOPMENT_PLAN/phase-24-worked-demo.md) owns it.

The transaction (`ShipTakeSymbolicLink` to take, `ShipGiveBackSymbolicLink` to give back, in
`HostBootstrap.Ownership.Shipped` (`core/hostbootstrap-core/src/HostBootstrap/Ownership/Shipped.hs`))
opens the protected store at `<target>/.hostbootstrap-alias-authority-v1` inside the host-backed share and
runs wholly inside that store's exclusive entry, which the project binary in the guest takes itself; that
entry is the alias's clause 1, and no guest `flock` or other lock front end participates. It addresses one record, keyed by a digest of the alias path
and its target, that claims the link target and records an absent origin:

- A first take, finding no record and no alias, publishes that unbound record, creates a staging symlink
  beside the alias path (named from the record key), binds the staging link's exact device/inode into the
  record, publishes the link at the alias path without replacement, and removes the staging name.
- A take that finds a record resumes it: an unbound record restarts the binding, a bound record whose alias
  is absent publishes the staged link, and a bound record whose alias is the exact bound link is retained.
  Any other occupant refuses as a conflict with expected and observed identity.
- Give-back re-observes the bound identity, removes only that exact link, and then forgets the record. A
  give-back that finds the alias already absent forgets the record; any other occupant refuses and the
  record stays. The store directory itself stays in the share.
- Observation (`ShipObserveSymbolicLink`) enters only an existing store, reads the bound record, and reports
  the bound identity only when the alias is that exact link. It records, stages, publishes and removes
  nothing, so an absent store, an unbound or missing record, a replaced link and a removed link all refuse.

No guest-local pathname sidecar or exact-looking path can mint ownership. A guest that cannot supply a clause returns `Unsupported` and mints no receipt. The
[ownership clauses and reservations phase](../../DEVELOPMENT_PLAN/phase-14-ownership-clauses-and-reservations.md)
owns the protocol, and the
[host providers and self-reference lift phase](../../DEVELOPMENT_PLAN/phase-15-host-providers-and-the-lift.md)
owns the provider-guest backend and integration.

The broader capability and ownership contract is defined in
[lifecycle_state_model](lifecycle_state_model.md).

The service-runtime target derives durable-store use from the selected closed program's effect row and
packages it only with a matching `VerifiedServicePlacement` proof and opaque durable-placement authority. A
late handler-specific config reload cannot mint or widen that authority.

## Production and test profiles

The demo's descriptive `RunProfile` config field selects one of two profiles, and `clusterProfileOf`
projects it onto the core's `ClusterProfile`:

| `RunProfile` | `ClusterProfile` | Durable root | Cluster identity |
|---|---|---|---|
| `ProductionRun` | `Production` | `.data` | fixed project production name |
| `HarnessRun runName` | `TestCase runName` | `.test_data/<runName>` | run-scoped Harness name |

The Harness command admits an exact `ProjectPlan (Harness projectId runId) ...`, and generic harness
ownership helpers manage `.test_data/<runId>`. Demo cluster, provider, mount, and teardown consumers reread
`RunProfile`/`ClusterProfile` and filesystem-root terms independently rather than taking one exact plan
projection; [current status](#current-status) records that gap.

The authority foundation is the opaque, scope-indexed `LifecycleProfile` in
[lifecycle_state_model](lifecycle_state_model.md): the production gate can mint only Production
authority, and the harness can mint only `Harness projectId runId`. `withProjectPlan` consumes that profile
and a scope-matching config. The target contract makes the cluster identity and durable root one projection
of the resulting plan, so an independent config term cannot silently redirect a consumer.

## Teardown guarantee

The pure reverse surface makes preservation a plan-owned structural guarantee: a
`PreserveOnReverse` node is absent from both verb-indexed projections, and every projected node retains
the stable identity and operation key of its forward node. This says which work is scheduled; it neither
proves ownership nor authorizes a filesystem effect. The narrow live guarantee is that cluster teardown's
filesystem removal set never contains the plan's data path itself or any workload subtree; for a plan-owned
cluster, Delete does remove the `cluster/<driver>/state` leaf beneath the data path, so a workload must not
write there. Those guarantees do not by themselves prove:

- that the path is the host path;
- that every enclosing frame preserves the share;
- that a destroy/up cycle reattaches it correctly; or
- that the test harness avoids production state.

Those claims are proved by the validation gates below.

## Validation

Each gate names the phase whose declared gate exercises it; whether that gate has passed, and on which host,
is recorded in the phase file and summarized in [the development-plan index](../../DEVELOPMENT_PLAN/README.md),
not here.

| Gate | Owning phases |
|---|---|
| 1 | [host providers and the lift](../../DEVELOPMENT_PLAN/phase-15-host-providers-and-the-lift.md) for the suite; live on Incus in [the worked demo](../../DEVELOPMENT_PLAN/phase-24-worked-demo.md), on Lima in [Apple Silicon](../../DEVELOPMENT_PLAN/phase-26-apple-silicon-substrate.md), on WSL2 in [Windows and WSL2](../../DEVELOPMENT_PLAN/phase-28-windows-and-wsl2-substrate.md) |
| 2 | [ownership clauses and reservations](../../DEVELOPMENT_PLAN/phase-14-ownership-clauses-and-reservations.md) |
| 3 | [host tools and substrate detection](../../DEVELOPMENT_PLAN/phase-3-host-tools-and-substrate-detection.md) |
| 4 | direct host in [NVIDIA GPU](../../DEVELOPMENT_PLAN/phase-27-nvidia-gpu-substrate.md); provider projections in [host providers and the lift](../../DEVELOPMENT_PLAN/phase-15-host-providers-and-the-lift.md) |
| 5 | [cluster lifecycle and cordoning](../../DEVELOPMENT_PLAN/phase-16-cluster-lifecycle-and-cordoning.md), for both the suite and the live sentinel gate |
| 6 | [the worked demo](../../DEVELOPMENT_PLAN/phase-24-worked-demo.md) on linux-cpu, and the [Apple Silicon](../../DEVELOPMENT_PLAN/phase-26-apple-silicon-substrate.md), [NVIDIA GPU](../../DEVELOPMENT_PLAN/phase-27-nvidia-gpu-substrate.md), and [Windows and WSL2](../../DEVELOPMENT_PLAN/phase-28-windows-and-wsl2-substrate.md) acceptances |
| 7 | [test harness and run ownership](../../DEVELOPMENT_PLAN/phase-19-test-harness-and-run-ownership.md) |
| 8 | [recursive lifecycle command](../../DEVELOPMENT_PLAN/phase-17-recursive-lifecycle-command.md) |

1. Each provider-guest clean-path test observes an absent alias, creates the link (`Created`), and reruns over
   that link: with the first settlement's prior commit proof the rerun settles `ManagedResult` with
   `Unchanged`, and without one it settles `Repaired`. This runs on **every** provider guest —
   WSL2, Lima, and Incus — because one backend serves all three.
2. Wrong-link, occupied-node, permission, and unexpected IO failures are reported without partial
   filesystem exceptions. A run killed between the durable origin record and the link creation is
   recoverable, including the case where the alias path was originally **absent**: the next run
   restores absence rather than adopting what the killed run left behind. An alias replaced by a
   same-privilege process between observation and mutation is reported as `Conflict` with
   expected/observed identity, is not clobbered, and mints no receipt; release is refused on identity
   mismatch. See [ownership_invariant](ownership_invariant.md) § Validation for the full clause suite.
3. `ProjectRootSpec` resolves roots independently of process `cwd`, holds both anchor layouts and the
   absolute-root exemption, and checks sibling-prefix escapes, redirected roots, and embedded-NUL
   resolution failures. Every refusal leaves its callback uncalled. Compile-fail tests prevent root
   construction and escape and prevent a root admitted under one config scope from entering another;
   direct-host bind operations consume only matching typed projections.
4. Native direct-host Linux reaches Docker with the canonical absolute nonsymlink host `.data` path, and
   provider guest projections derive from the same admitted canonical root and exact share.
5. The independent exact-cluster suite creates only the plan-derived removable state leaf beneath the
   durable root, rejects symlink/copied/replaced state, lock, record, and snapshot objects, conditionally
   removes only exact owned node IDs, and proves cleanup never removes the durable root or anything outside
   that leaf. The separate linux-cpu live gate (`test run cluster-live`) keeps a sentinel in the run's
   durable root outside the cluster state leaf and re-reads it byte-identical after deletion.
6. Every supported native substrate writes a unique value through the pod-mounted `/web` path, destroys
   the stack, recreates it, and reads the value from both host and pod.
7. `test run --gate <gate-id> all` proves its cluster name is test-scoped and that neither `.data` nor the production
   cluster is observed or mutated.
8. Recursive teardown visits the child cluster/container before stopping or deleting its provider frame.

## Related

- [lifecycle state model](lifecycle_state_model.md) — typed transitions, opaque readiness and ownership,
  total probes, and recursive teardown.
- [ownership invariant](ownership_invariant.md) — the four clauses the alias backend must hold before it
  may mint a cleanup receipt.
- [cluster lifecycle](../engineering/cluster_lifecycle.md) — current kind/Helm operations.
- [harness workflow](harness_workflow.md) — current test-profile and DSL mismatch.
- [gitignore guardrails](../engineering/gitignore_guardrails.md) — keeping `.data/` and `.test_data/`
  outside version control.

Direct-Colima acquisition classifies mutation faults in the private ownership driver. A conflicting
profile or mismatched ownership origin is a refusal that leaves the namespace untouched. Entry,
command, report, start and delete failures carry ReprobeBeforeRetry. The public adapter passes the
complete expected wall description to that pure classification and retains only the closed
backend's successful ownership observation for settlement.

A committed Colima cleanup invocation remains bound in Releasing and Released records. Retry
admission reads that retained value before selecting any context or deletion branch. The private
retry choice is descriptive and grants no mutation authority; the existing protected-store entry
and exact owner/lineage checks remain prerequisites for the owning driver.

An interrupted Colima profile removal may retain either or both reported origin records after the
profile and disk are gone. Recovery requires the exact committed Releasing stage/version and release
invocation, another strict profile-absence readback, kernel disk absence and valid retained bindings.
Only then does the shared reported-removal primitive forget records at their observed versions.
Already-forgotten records remain absent; this path issues no second profile delete.

A removed Colima directory can retain its bound origin across the remove-before-forget window.
Recovery delegates to the shared kernel-removal producer, which rechecks actual absence and syncs
the parent before forgetting that observed record version. An absent path with no record is an
idempotent no-op; a present unrecorded path or replaced bound directory is left untouched.

The managed Colima Docker route first reads and admits its retained stage and lineage before
parent validation, context-directory acquisition or command work. Released, in-progress release,
missing and mismatched stages therefore cannot recreate a context or origin. Actual protected-store
cases hold the records unchanged, and source-flow checks connect that admission to the driver.
Context removal shares the pure delete-completion decision; failure retains the releasing stage
and context ownership, while successful strict absence readback precedes ContextReleased.

ContextReleased is a committed retry stage for the same cleanup invocation. Fresh completion and
that retry share one kernel-only context namespace settlement: it checks the exact held stage and
version, retained manifest evidence and parent bindings, then removes only unchanged retained
entries and the bound created directory. Already removed directories settle their origins through
the shared absence/sync boundary. Replacements or added entries preserve their objects and records.
The durable transition to Released follows successful context settlement. Static cases exercise
actual temporary kernel objects and protected records; public provider commands remain live evidence.

Fresh Released settlement and exact replay share one kernel-only namespace finisher. It verifies
the actual held stage/version, committed manifest evidence and every remaining root binding before
removing retained entries, then settles temporary, cache and home origins child-first. The manifest
is forgotten only at its retained version, after all owned roots settle. Missing evidence authorizes
no deletion: only actual complete vacancy can finish without a manifest. Scaffolding is removed
through retained identity-bearing manifest entries. Empty retained parents release conditionally;
a removed parent's origin recovers over fresh absence, while shared or replaced parents remain.

Ownership manifest entries expose read-only accessors. Prefixing and namespace projection rebuild
each entry through the validating constructor, retaining the raw path bytes and refusing an
over-long or noncanonical result.
