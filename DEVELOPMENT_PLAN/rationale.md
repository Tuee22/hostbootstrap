# Design Rationale

**Status**: Non-normative
**Supersedes**: N/A
**Referenced by**: [development_plan_standards.md](development_plan_standards.md)

> **Purpose**: Explain *why* the architecture has the shape the phases build, including the shapes it
> deliberately does not have, so a reader does not reintroduce one.

This document is **not normative**. The phases say what to build; the standards say how the plan is
organized; this says why the design is what it is. It is the one place in `DEVELOPMENT_PLAN/` permitted to
name a shape the project does not use (§ D), because naming the rejected alternative is the entire point.

Every entry is written in the present tense as justification, not as a chronicle. There are no dates and
no "we used to" — an entry says *this shape is wrong and here is the failure it produces*, which is the
part that stays true.

Each entry names an **absence guard** where one exists (§ I): the mechanical check that stops the wrong
shape from returning. Where a guard covers less than the entry argues for, the entry says which part is
enforced.

A bare § letter in this document names a section of
[development_plan_standards.md](development_plan_standards.md). *Substrate*, *frame*, and *cordon* carry
the senses the [glossary](../documents/README.md#glossary) defines, and an entry using a narrower sense
says which. Three further terms recur: a *lane* is one outer-host realization route of § II's table — the
outer host together with the provider that realizes `linux-cpu` on it; a *lift* is the typed crossing
from one frame into a nested one (§ LL); and a *wall* is the resource ceiling a provider enforces for the
plan's budget (§ O).

---

## Ownership and reservations

### A free-port probe is not a port allocation

Selecting a conventional host port in source or Dhall makes independent project/run owners contend for one
global name. Replacing that number with a scan for an unused port does not repair the ownership problem: the
probe must close its socket before another launcher binds the candidate, and any process may take it in that
gap. A launcher that interprets zero by performing the same probe has the same race even if its configuration
looks dynamic.

The process that retains the binding must choose the number. The cluster backend therefore asks the container
runtime to publish an owned relay listener on loopback without a host-side number; runtime creation binds the
port atomically, and exact inspection turns the resulting mapping into a plan-/cluster-/service-indexed
resolved exposure. Dhall describes semantic service targets because those are replayable intent. The selected
host port is an observed fact tied to a live resource and belongs in authenticated dependency carriage, not in
configuration or canonical cluster bytes.

This also keeps stable cluster-internal ports distinct from host publication. A Kubernetes Service or relay
target may retain a fixed internal port without reserving that number on the provider/host namespace.

*Absence guard:* no production Dhall/Haskell/demo manifest supplies a host-port number; no allocation path
scans or retries candidates; only authenticated inspection of the identity-bound runtime relay mints a local
endpoint.

### A GPU is placed, not budgeted

The tempting shape adds a device dimension to `ResourceEnvelope` and to `preflightBudget`/
`preflightHostBudget`, so a run that needs a GPU is refused up front when none is free. Neither half holds.
A budget dimension is something a provider wall enforces, and no wall the providers render — Lima's and
Incus's sizing arguments, the WSL2 `.wslconfig` — carries a device ceiling, so the dimension would be a
budget nothing applies. And a preflight count of devices is an observation taken before scheduling: it
cannot see a GPU another process occupies at the moment the workload starts, so it refuses runs that would
have fit and admits runs that will not.

The budget therefore has exactly three dimensions, CPU, memory, and storage. A GPU request is attached by
the accelerator placement, and an occupied GPU surfaces as that workload's readiness failure, which is
observed at the moment it is true
([the cluster-lifecycle phase](phase-16-cluster-lifecycle-and-cordoning.md), Sprint 16.52).

*Absence guard:* none beyond the type. `ResourceEnvelope` carries exactly the `cpu`, `memory`, and
`storage` fields, so a device dimension is a visible change to a Dhall-facing type rather than a quiet
addition.

### Tests drive the production polling loop

A second polling driver can pass while the loop the binary runs is wrong. Scripted backend observations,
a zero-delay policy, and counted recovery calls exercise `pollUntilReadyWith` itself. Reviewed named
policies use the private validated representation directly; a partial error branch adds no useful runtime
decision to those constants.

*Absence guard:* `ReadinessSpec` rejects the removed test-only driver and partial named-policy builder
as source definitions, while its behavioral cases drive the shipped loop.

### Storage ceilings have one policy

A separate storage-mechanism or unsupported-reason enumeration in each consumer gives one provider
several answers to the same question. Updating a provider's supported wall in one layer can leave another
layer admitting a ceiling it cannot enforce. A capacity preflight cannot resolve that disagreement: free
space is an observation, not a quota.

`Cluster.Cordon.Foundation.storageCordonPolicy` therefore owns the mechanism or unsupported reason for
each storage target. `Cluster.Budget` maps the provider to that target, retains the policy answer, and
renders arguments for the selected mechanism. A Docker node's missing update flag and bare Linux's missing
quota/image-GC wall remain distinct unsupported decisions. This pure answer grants no mutation authority;
the prepared call and backend settlement still own application.

*Absence guards:* `BudgetSpec` compares the actual prepared mechanisms and unsupported refusals with the
canonical policy, including bare Linux's earlier admission refusal. Its all-library source inventory rejects
`StorageWallMechanism` and `StorageWallUnsupported` identifiers, keeping those duplicate vocabularies absent.

### The four ownership clauses do not demand a protected namespace

A natural first formulation of resource ownership is "an OS-protected namespace plus an identity-bound
conditional kernel mutation". **No substrate supplies that.** Under it, alias-backend discovery would
return `Unsupported` on Lima, Incus *and* WSL2 simultaneously, so the typed ownership path would be
unreachable on every provider lane at once and production would be left holding an unowned `ln -s`. A contract no backend can
satisfy is not a strict contract; it is an unimplementable one, and its practical effect is to legitimize
the bypass.

The four **Locked-Origin Identity Ownership** clauses instead demand an OS-released lock, a durable origin
record, identity binding, and identity-conditional release — each of which every substrate can hold with
dependencies already present. One backend then serves every lane: every provider guest is Linux and runs
the project binary the guest bootstrap installed there, and that binary holds the four clauses over the
alias with the guest kernel's own primitives — the protected store's exclusive entry, an origin record in
the host-backed durable target, no-replace publication, binding of the link's own kernel identity, and
release conditional on that identity. The alias therefore closes on WSL2, Lima, and Incus with one
implementation, and no guest interpreter program or discovered locking or identity-reading front end
participates.

A consequence worth stating plainly: no privileged Windows broker service is needed, and no `.c` shim is
retained. Both existed only to reach the unimplementable bar.

### A bare exclusive create is not ownership

`createDirectory`, `O_EXCL`, or compare-then-unlink **binds a pathname and satisfies none of the four
clauses.** It cannot distinguish a crashed predecessor from a live one, cannot attribute the object to the
run that made it, and cannot refuse to remove a stranger's object. The failure it produces is concrete: an
interrupted run leaves both the object and a sibling lock behind, the next run refuses, and an operator
must remove both by hand.

A receipt therefore requires the OS-released lock, the durable origin record, the identity binding, and the
conditional release **together**. A backend that cannot hold a clause reports `Unsupported` and mints no
receipt, rather than minting a weaker one.

*Absence guard:* no module exposes a config-owner lock path or an owner-suffixed lock directory.

### The origin record names the payload before the object exists

Recording only "the path was absent" leaves the crash window between the origin record and the identity
binding unresolvable: recovery finds an object it cannot attribute and must either adopt content of unknown
provenance or refuse forever. Recording **the digest of the payload this run intends to install** makes the
window resolvable, because the record names the bytes.

### Receipt rebinding follows the planned resource

A receipt names the resource key, ownership generation, and acquiring operation. Letting a rebinding
continuation choose an unrelated resource kind or identity turns those verified facts into a new capability
without checking which planned resource it represents. The target's `PlannedResource` therefore supplies
the rebound kind and identity; the public receipt bridge checks its exact runtime key and generation before
delivering the rebound evidence.

The key check is meaningful at the cross-identity bridge. A public same-identity receipt cannot name an
arbitrary different key. A verified durable resource member can carry a different generation of that same
planned resource, so generation mismatch is tested through that genuine ingress. Empty operations are
rejected before receipts exist, at durable-record and journal ingress, rather than checked again on an
unconstructible empty-operation receipt.

*Absence guard:* `ReconcileSpec` pins the absence of `withReboundManagedResourceEvidence` from the
`Reconcile` export list and exercises the planned rebinding and cross-identity receipt bridges. The planned
bridge's phase index remains generic; the [host providers phase](phase-15-host-providers-and-the-lift.md)
owns its phase-specific recovery restriction.

### A run settles its owned objects before closing its lease

The abandoned-run sweep enumerates incomplete **leases**. Any ownership record still standing when its own
run's lease closes is therefore unreachable by every later sweep — and the file it names survives too, which
is exactly what the next run's existence check refuses on. The result is an operator-visible refusal that no
operator caused and no recovery path can resolve.

So the release order is: settle every owned object, *then* close the lease.

### Mode is released after the lease, never before

A crash between the two must leave the mode **held** and the run recoverable. The reverse order leaves the
mode cleared with work outstanding, which lets a fresh run take a project that still has live resources.

### The harness sweep does not touch the reserved Production lease

A live Production invocation's lease is structurally indistinguishable from an abandoned harness run's —
unbound, open, carrying no generative identity. Reading it as abandoned closes a **live** invocation's
lease and discards the evidence Production's own bound recovery reads.

Skipping it opens no hole, because Production closes its lease *before* releasing its mode. An open
Production lease therefore implies the Production mode is still held, so the harness is refused by the
stated mode exclusion — a stated refusal rather than a sweep that quietly resolves another profile's state.

The distinction must be structural rather than a convention two call sites could disagree about: run
identities are minted in one generative form, so the reserved name cannot collide with one.

### Run liveness is established before the sweep, and held for the whole run

Without a liveness primitive the sweep cannot tell a dead predecessor from a live owner. A starting run
then sweeps a **live** run's lease, releases its mode, and takes ownership — and two runs both believe they
own the project. The kernel-released lock is what makes the sweep sound, and it must be held across the
sweep *and* the run, not just the sweep.

### A close authority records its project name

The `projectId` type index belongs to the **config family**, so two projects carrying the same family
share it and the type alone cannot separate them. Without a recorded project name, a close authority minted
for one project closes another's run — reading absent records, reporting success, and leaving the real run's
lease and mode held behind a vacuous success.

### Only a proven pre-effect refusal takes the short close

A settled destroy released real resources, so its close must persist a Closing epoch before the terminal
projection runs and resume that epoch after a crash. Routing settled evidence through the short close skips
the epoch entirely and leaves a half-finished close indistinguishable from a live run. Closure evidence is
therefore checked, not accepted.

---

## Plans, steps, and effects

### A step's action receives its own node, not a bare host config

An action typed `HostConfig -> IO ()` has to *reconstruct* which node it is — its operation key, frame, plan
digest, and dependency set — and anything it reconstructs can disagree with the plan. It also cannot reach
a prepared operation, so it cannot mint a managed handle for the resource it is acquiring, which forces
every real acquisition through an unowned bypass.

The plan therefore mints the descriptor: an action is `forall scope planId. StepExecution scope planId ->
IO result`, carrying the plan digest, the step's own operation key and frame, and its exact ordered edge
set. A step names its node instead of deriving it.

### Preparation owns fresh dependency observations

A retained sealed observation says what was ready when it was collected. It cannot establish that
the same resource is ready when a later effect prepares. Preparation therefore validates its gate,
reads the descriptor's complete ordered dependency set, and runs the registered probes itself before
returning the matching operation/preconditions pair. Missing or duplicate required members and failed
observations yield no pair. A snapshot carries managed handles and probes, not earlier sealed results.

The generic operation and phase entries own that IO boundary. The pure zero-edge entries enforce a
different lawful shape: a descriptor with no dependency to observe. They need no probe IO and refuse
every edge-bearing descriptor. One shared matching policy binds either family to the exact plan,
operation, call digest and journal coordinates.

The sealed set is an internal representation. A second public fresh entry adds no capability, and a
public set type or reader with no public producer or consumer adds no usable contract. The scoped
definition/export guard in ReconcileSpec holds the two entry families and their private representation;
the compiler fixtures independently hold private-set import and snapshot-constructor boundaries.
The [lifecycle state model](../documents/architecture/lifecycle_state_model.md) owns the contract.

### One plan, not three views of one

Forward ordering, per-frame descent, and reverse teardown are the same resource set seen three ways. Held as
three independent structures — a step list, a topology table, and a teardown hook — they can disagree, and
the disagreement is silent: teardown releases a resource the forward pass never acquired, or misses one it
did.

So a step declares its own frame boundary and its own reversing effect, and both teardown verbs are
*projections* of that one validated plan. The row that announces a child config is the node that carries it.

### Reconciliation takes the admitted plan

An independent `LifecyclePlan` over raw steps can mint a local plan identity and canonical material
without the admitted root and configuration. The rejected `withLifecyclePlan`, `withLifecyclePlanForConfig`
and `lifecyclePlanFromProjectPlan` family supplies a second route where one exact `ProjectPlan` suffices.
Its snapshot/digest/frame/step readers and `configFreeDigest` add no contract. The reserved
`compatibilityLifecyclePlanRoot` is non-absolute and cannot stand in for a canonical filesystem root.
Reconciliation therefore consumes the admitted plan directly, and structural snapshot admission requires
an absolute root. The real `canonicalPlanSnapshot` encoder remains a private implementation of admitted
plan construction, with no kernel export for another caller to bypass that construction boundary.

Settlement-free `carryManagedResource` establishes no durable membership. Chain requires settlement
evidence before recording a carried managed resource, so that entry and its sole-support private
`mintCarriedResource` have no place on the admitted route. The settlement-backed carrying functions remain.
Every carried identity retains an ownership operation, including authenticated transfers that omit the
parent frame's local settlement. An optional operation admits an unconstructible state once the free
mint is absent; the carrier requires the operation directly. An empty transferred operation remains a
real runtime refusal. Tests do not add a constructor merely to exercise a missing-operation branch.
Scoped lexical definition/export guards and the public reference refusal hold these boundaries without
banning unrelated live module aliases or node-projection helpers that contain similar words.

### Settlement publication belongs to the declaring node

A dependency prefix grants access to a managed handle and its matching receipt. It does not transfer
the dependency's settlement responsibility: Chain publishes only members for the current node's own
and projected gates. Allowing a dependent to replace another node's carried member reports a settlement
with no corresponding publication route. One receipt-first own-or-projected check therefore selects
the declaring frame for both predecessor encoding and final carrying. A projection needs that actual
frame as well; an empty-frame fallback cannot encode a canonical resource record.

`ReconcileSpec` holds the boundary with a real dependency phase-carry refusal and complete carrier-entry
comparison, plus genuine projected alias preparation and public canonical-record verification.
`ChainSpec` checks exact publication failures and preserves the conflicting member's bytes and version.

### Interpreter state has one private production representation

An allocator on a public interpreter-state facade lets a caller assemble the state needed by a
descriptor producer. Carrier allocation therefore belongs to the package interpreter boundary.
Production and tests share one compiled private representation and its real allocation function;
copying the datatype into a testing component creates another identity, while injected allocators
or cast-based bridges test a different route. The carrier leaf is generic only in its dependency
payload; the runtime additionally parameterizes its retained gate type. Main specializes these to its
own runtime-dependency package and actual prepared gate, keeping registry, service and gate policy in
main and avoiding a dependency cycle or a separately compiled testing identity. All scope, plan, gate
and payload roles are nominal, including representationally equal gate and payload newtypes.

### A definite callback outcome closes its opened gates

A still-live interpreter knows when its callback has returned a refusal or raised a synchronous
exception. Leaving an untaken projected gate unknown in that case confuses a definite node outcome
with an interrupted effect and prevents the node's own report from surviving session close. Chain
therefore terminalizes all gates that node opened. Successful callbacks settle only taken projections,
so a declared effect that never ran still fails closed. Terminal settlement and exact session close
precede rethrow of the original exception value; wrapping its text in a new `userError` erases the
type that a caller needs. A secondary cleanup failure retains both causes instead of replacing the
callback exception. Typed exception tests invoke the actual Chain below the root entry's intentional
operator rendering boundary, with genuine root-gate evidence rather than a fabricated authority.

### A reverse child reports a refusal made before its effect

The root records each reverse node as an unknown effect before its child runs it, so a lost answer is never taken for
work that did not happen. The child renders every outcome the node could report before it runs anything, because an
outcome that cannot be rendered would otherwise surface only after the effect. A released row over a predecessor that
nobody owns any longer is such an outcome, and the child learns of it with the effect not yet run. Raising that refusal
ends the child without a report. The root cannot tell it from a crash, so the node stays unknown, no verb recovers it,
and the next verb stops at it.

The child therefore reports the refusal as a failed outcome and runs nothing. The root settles it by the route every
failed effect takes: the node stays outstanding and its parent blocked, the verb exits non-zero, and the next verb offers
the node again. The outcome is a failure rather than a refusal because a refusal settles its node and lets the run go
on. It records a decision that the object is not the run's to touch, while here the record the root offered with the
node already reads released, which only a destroy that continues a down may meet, and nothing was decided about the
object. The child reports only when the failed row itself renders. A node that no row can describe has nothing the child
can say to the root, so the executor still raises that refusal. A child that stops without reporting still leaves its
operation unknown, because its effect may have run.

*Absence guard:* `TeardownSpec` holds that a refused pre-flight with a renderable failed row runs no effect and reports a
failure that keeps its node outstanding, that a refusal no row can carry is still raised, and that a reverse whose rows
all render runs its effect once. `RecursiveLifecycleSpec` holds, over real processes, that a refused failed-Up cleanup
leaves no operation unknown.

Rejected alternatives:

- Reporting a refused outcome. It settles the node and lets the run go on, as though the run had decided to leave an
  object that is not its own, when no such decision was made.
- Recovering the unknown row in a later verb. An unknown row names an effect that may have run, and the demo declares no
  recovery observer. A refusal made before the effect never ran it.
- Running the effect before rendering its outcomes. The render pre-flight exists so that no effect runs whose answer the
  root cannot take.

### Budget admission reads the retained configuration

An independent envelope argument lets one admitted plan produce differently sized budgets, so nominal
plan indices alone do not establish a single resource declaration. `withValidatedBudget` instead reads
the existing retained validated configuration through the optional `BudgetCfg` domain projection.
Configuration families that use no budget need no resource field or instance, and the universal
`ProjectCfg` codec/context contract stays unchanged. No new public plan-config getter or duplicated
canonical budget representation is needed.

Quantity and arithmetic controls admit their resource text before plan creation. Each overflow isolates
one dimension, uses replicas whose multiplier decides the result, and asserts the complete typed error;
an exact-capacity partition checks the other side of the boundary. A provider-package refusal keeps
every witness from plan A and substitutes only plan B's genuinely admitted topology with a narrow
negative plan-index alignment. Its exact first refusal isolates the backstop without depending on a
later provider-declaration extension or constructing a forged topology. Colima's incompatible-budget
control admits both configurations under one real root/profile and prepares both matching gates before
mutation, preserving the same profile identity while retaining each distinct plan digest.

### Object-store vocabulary shares one tag

Core's S3 resource family names the object-store role through `ObjectStoreResource` and
`ObjectStoreResourceKind`, with the exact authored key `project:deploy-object-store`.
`HostBootstrap.Plan.Resource` owns the one actual datatype; plan and readiness kernels import it
directly, and public facades re-export the same identity. `ObjectStoreRolloutProbe` retains the closed
relation to `ObjectStoreRolloutReady` without a conversion or another resource producer.

A local tag alias or copied datatype obscures that single definition, while an old product-name
compatibility alias exposes an additional surface. The source guard pins the actual definition owner,
direct imports, exact rollout relation and automatic public constructor re-export. It also rejects
every library lexical token containing `Minio`; comments are ignored, while a quoted literal containing
that exact substring is still a token. Product addresses in registry/network documentation belong to
their composition topic rather than this identifier vocabulary.

### Handoff freezes cover owned declarations

The Handoff facade contains several independent contracts. Freezing the whole shared source would
make an unrelated binding or key-read change fail every rooted-transport guard. Each guard instead
freezes its named entry definitions or its existing owned response-authentication section. The
expected digests come from saved pre-change source, with current-source equality checked separately;
they are fixed expectations rather than values derived from the source under test.

Named definitions use the existing multi-clause SourceGuard reader and an unambiguous ordered
name/clause/token data structure serialized directly to bytes before hashing. Owned source sections
are sliced from the original file bytes. Missing or unsupported definitions fail. Import, export,
producer, role and ordering assertions remain independent, and other owners retain their own freezes.

The private signing-admission owner also carries a separate pure reread policy over ordinary DATA.
Signing guards freeze the retained capability's typed declarations and three complete function clauses;
they do not freeze that unrelated policy's result type or classifier. The fixed baseline bundle retains
the abstract capability, sole producer and opaque consumers. Independent import, export, producer,
user and strictness checks still protect its boundary. A descriptive policy result cannot mint that
capability, a grant or a durable permission.

The historical response attribution measures thirteen ordinary binding readers as 26 significant
declaration lines and checks their exact names. Earlier shared-file subtraction and the whole private
owner's 25-line count are dated attribution, not live completion evidence. The owned response bytes,
reader inventory, capability declarations and independent checks retain their fixed subjects without
rebasing a whole shared file, subtracting unrelated additions or increasing another owner's allowance.


The adoption of receiver progress separates the rooted transport owner's two Receiver.Internal path
folds from the shared ReceivedEdge carrier. Their pre-edit typed signatures and complete SourceGuard
clauses form one fixed ordered Aeson bundle. The rooted transport sprint owned no Receiver.hs declaration, so its
unchanged whole-file observation is dated evidence, not a replacement freeze over another owner's code.
The inherited Relay/shared-Internal budget arithmetic is removed rather than rebased; three actual raw
Relay transport sections and the independent API, role, import, producer and ordering controls remain.

### Handoff bindings retain their admitted fields

A `HandoffBinding` retains the exact coordinates admitted by its broker or checked wire decoder.
Thirteen private record fields store them, and the existing public names are ordinary read-only
functions. Exporting record selectors would permit field replacement despite a hidden constructor;
it would also permit a type-changing update of the phantom broker generation. Private labels and
same-name plain readers preserve observation while closing both construction paths.

The field order, equality, nominal roles and canonical rendering stay unchanged. Actual public parser
tables and challenge/grant controls hold their bytes and refusals. The two public-only update subjects
compile before sealing and receive measured, field-specific GHC record-field refusals afterward on
Windows and Linux. Neither subject uses a constructor, cast or artificial authority.

Installed signing and verification key reads catch only `IOException`. Missing, unreadable and malformed
keys retain their typed refusals; asynchronous exceptions propagate. The guard inspects the actual read
definitions and rejects `SomeException` identifiers. Per-value redaction controls check the actual offer
token, fixture signing seed and installed verification bytes in raw, hexadecimal and shown forms,
alongside each value's existing opaque marker.

### Forward-child freezes cover owned declarations

The finalized forward-child projector consumes five public forwarding declarations and the private
projector kernel. A fixed bundle of those declarations' typed tokens and complete clauses protects
that interface without freezing unrelated child-admission logic in the same Construct module. Its
reader verifies the complete five-name inventory and every genuine clause before hashing.

The independent private-owner, export, constructor, importer, caller, type, projector-order and CLI
installation controls remain separate. Whole shared-file size sums and sibling allowances describe
dated attribution; they are not evidence that an unrelated implementation must stay unchanged.
Source controls establish the retained interface and ownership. Actual installed-projector invocation
and the bare CLI's default refusal need their own runtime observations.

### Child-plan admission retains authenticated origin

A refined config handoff supplies the closed verb and the jointly admitted configuration identity and
canonical digest. The child-plan facade consumes that evidence and retains the supplied verb and wire
as evaluated witnesses; a second comparison of the same signed coordinates adds no admissible case.

A plan draft carries its canonical root, specification/configuration evidence and steps. It has no
independent installed-project, protected-store or broker-generation origin to compare with a signed
handoff. The admission kernel derives those profile fields from the authenticated binding, validates
the actual drafts and rebuilt plan, and compares the resulting stable digest with the signed revision.
This yields local admission evidence, not an execution capability or coordinator authority.

A pure admission callback returns ordinary observed values. Assertions over those values run after all
outer admissions return, within the lifetime of the broker/run indices they compare. Production and
owned Harness fixtures use the real binding and configuration producers; a fabricated draft origin or
new authority accessor would test a shape the boundary does not expose.

### Phase advances complete a prepared pair

The public phase-advance producer consumes an opaque `PreparedPhaseTransition`. That package retains
the matched managed handle, ownership receipt, transition and prepared operation. Its completion
checks the observed generation and derives the target-phase handle from those retained values.
The generation-check helper stays private to `HostBootstrap.Reconcile`; exposing it would let a
caller reach the advance without any prepared package.

The generic IO preparation route and pure zero-dependency route both produce the same checked
package. Completion is pure and replayable; the journal admission belongs to the supplied gate's
producer. Gate phase/call binding and the exposed lower gate-producer gap remain separately owned
by the [recursive-lifecycle-command phase](phase-17-recursive-lifecycle-command.md). Sealing this helper establishes the required package
boundary without claiming a fresh durable transition at completion.

`ImportVerifyPhaseTransition.hs` names the actual public function in a fully typed live use. Its
unchanged bytes compile before sealing and receive the measured missing-export refusal afterward
through the public Main package alone. The existing reconciliation and Chain cases use actual
planned descriptors and the canonical preparation route, retaining generation, receipt and
settlement-version assertions.

### Prepare admission rechecks the retained live binding

A cursor retains the original acquisition journal's Mode-owned live validator through fresh opening,
resume and phase succession. Its constructor and validator field stay private. The fixed
`withLifecyclePrepareEntry` invokes that validator and checks the command, cursor and actual descriptor
frame before running its accepted action. Callers provide no replacement validator and receive no
validator selector.

Chain uses this boundary before initial journal recovery/opening and before each node's registration,
projected preparation and own preparation, under the same protected entry as those writes. A check
outside the lock would leave a revocation race; a check only at the final gate would leave intent
records on refusal. The shared private Chain entry keeps both actual call paths tied to this policy.
Settlement and cleanup retain their existing checks so already-prepared work can finish.

Live admission checks Mode, the private broker allocation, exact bound-lease state/version and the
retained snapshot's specification, plan, configuration and canonical bytes. Snapshot identity follows
that binding. Observed frozen lease data refuses as frozen before a version comparison can mask its
state. The tests make a data observation, rather than manufacturing migration authority. Command and
cursor verb/phase indices remain unified, with existing public opener and compiler proofs; a descriptor
from another actual frame remains a reachable runtime refusal.

### Broker allocation remains owned by its kernel

A held `BrokerEpoch` retains its project, store and allocated generation. The private authority kernel
checks that origin against the actual protected session before reading the live allocation counter.
It shares the counter key and decoder with allocation and recorded-generation recovery, so a caller
does not reconstruct either durable protocol or mint another epoch just to check liveness.

The check is read-only. A matching counter succeeds; a missing, malformed, changed or foreign-store
allocation returns the existing typed authority error. Allocation retains its physical-version CAS,
increment and encoding, and recovery retains its existing validation order and byte grammar. The new
check stays outside the public authority and testing facades. It supplies the read-only primitive for
the composite prepare entry's protected boundary.

`AuthoritySpec` uses actual allocated epochs, a second real allocation, physical counter deletion and
corruption, and two real stores with equal generation counters. It compares complete key, byte and
version images after each attempted validation. Its named ownership guard pins the private export,
shared protocol calls and read-only closure without expanding the testing producer surface.

### Fence producers follow the held permit

The four public fence operations take an actual `ProjectPermit scope planId` and derive their plan
coordinate from its private payload. Their output uses that witness's indices. The permit retains the
coordinate of the journal transaction that produced it alongside the transaction permit; its existing
version view and display remain unchanged. Nominal fence roles already prevent re-indexing held values.
Witness-index binding does not authenticate an admitted `ProjectPlan` or make permit indices generative.

Recovery opens its internal project journal before fencing so it holds that coordinate witness. An
Open/Idle journal is observed read-only; absent state creates bookkeeping, and a published Applying
transaction replays its decided targets before fencing enumerates them. Closing, corrupt or unreadable
state can therefore refuse earlier. That preliminary administrative work has its own effects and is
measured after legitimate fixture setup. It invokes no session-allocation or prepare API, interpreter or
backend; redo can materialize the operation/session targets already published by a transaction. Fencing, complete manifest verification, recorded-session interpretation and current-broker
readmission keep their order; the post-manifest journal open obtains a fresh permit version.

Actual kernel cases hold bookkeeping and redo behavior, while scoped source checks hold the two Mode
consumer orders. Delayed-process controls retain the real fence across entries and obtain actual
permits at those entries. Existing role proofs remain distinct from the new producer and prepared-gate
index subjects, whose complete diagnostics are measured through the real public package context.

### Envelope scope tags follow their codec

`frameworkEnvelopeCodec` derives its descriptive scope tag from `KnownScopeKind scope` at the retained
codec's index. It takes the codec alone, so no independent scope argument can disagree with it.
The actual Harness and Production codec cases hold both answers. Role-wire controls decode a matching
service wire first, then mutate exactly one descriptive validation field and assert the exact refusal
for its kind, scope or specification digest. Full-project validation differs from its matching service
validation only in wire kind, so that refusal cannot be supplied by another mismatch or a setup failure.
These tags remain descriptive and grant no authority.

### Command reservations retain distinct coordinate types

The private command-reservation boundary carries plan, frame, project and store roles as distinct
`CommandPlanDigest`, `CommandFrameName`, `CommandProjectName` and `CommandStoreIdentity` newtypes.
Callers wrap each actual value at its read point. Reservation fields, retained-origin comparison and
canonical identity framing retain those distinctions, so a positional transposition requires an
explicit conversion instead of passing ordinary type checking.

These are descriptive coordinates, not authority producers. Their constructors stay in the private
kernel and are absent from public Main facades. Unwrapping for the existing equality checks and
UTF-8 framing preserves the seven encoded fields, decimal byte lengths, invocation hash, replay policy
and protected CAS behavior. Signature/field/export guards hold the type boundary; the independent
golden bytes and key and the real reservation cases hold its durable behavior.

### Plan digests share one byte hash

The canonical plan encoder, decoder and delivery projection use `HostBootstrap.Digest.sha256Hex`
from the private ownership unit. One byte-hash implementation keeps their lowercase SHA-256 encoding
consistent. A byte-identical local copy is still independent logic that can drift at the next edit.
The scoped plan guard holds the shared import and rejects a local hash definition or independent
crypto imports; independent snapshot-byte and delivery-field assertions hold the digest behavior.
Other consumers' hash adoptions remain owned by their own plan scopes and ledger rows.

### Reconciliation guards inspect actual producers

Execution totality demands every exported descriptor projection for every admitted node. A list length
does not force those values. Nominal-role coverage discovers each parameterized data/newtype declaration
and its arity, then checks its complete role annotation; a fixed list can omit the next indexed type.
Unsupported declaration syntax refuses so an unfamiliar header cannot disappear from the inventory.

The neutral execution package's producer is checked in actual value clauses throughout the main source
tree. Imports, exports, comments and strings supply no production call. The plan-import boundary uses
the same lexical import reader for ordinary, qualified and SOURCE imports. Regression controls hold
these distinctions independently of the current production spelling.

Journal verification receives the original projected resource alongside its indexed handle because a
key can name different resource families with different placements. A successful matching record and
a mutation of only its frame distinguish the required conflict from a fixture-setup failure. The exact
digest conflict likewise preserves the actual admitted digest and fails on setup refusal.

### Source guards read live declarations

Comments document code and cannot establish that a declaration exists. Fragment checks therefore
remove comments before normalizing whitespace; doing it afterward lets a line comment consume the
collapsed remainder. The shared lexer preserves quoted data, pragma tokens and token separation, and
section boundaries name actual declarations rather than explanatory comments. Definition readers
retain their existing pragma-removing mode instead of changing unrelated structural scans.

An imported runner name alone proves no caller, and a count of an absent name proves nothing about
the production route. Caller audits inspect actual definition bodies and require an exact nonempty
owner set. Discovery covers all effective library source directories, including private and backend
roots. Semantic self-checks exercise these distinctions; real compiler refusals independently hold
nominal roles rather than relying on a textual example.

### Current-frame entry joins actual evidence

A separately supplied protected store has no scope index, and retained acquisition origins and frame
names remain runtime facts even when phantom indices agree. One pure production policy therefore
checks store origin, cursor origin, frame agreement and topology membership in that order before any
journal entry. It consumes the real lower authority/store types and descriptive data projected by Main;
copying Main's cursor or topology into a test unit creates another identity, while injected selectors
and test-only authority mints exercise a different route. Main and tests share one compiled private
policy and keep actual effectful Chain controls around it.

Verb and phase already have fixed nominal types at this entry. Comparing their terms again introduces
unreachable runtime alternatives. The existing actual entry-call compiler fixtures hold both constraints;
the four runtime controls use genuine admitted values, with explicit negative-only index alignment for
defensive substitutions. Frame/topology controls preserve the actual participating store image; foreign
store/cursor controls preserve both stores. Unrelated store snapshots add no evidence to a pure predicate.

### Planned observations come from dispatch

A raw backend observation describes a callback result. Its indexed planned wrapper retains the plan
and configuration of the node selected by `runPlannedStep`, whose checked dispatch also reports a
descriptor refusal before invoking the callback. A separate public
`plannedStepRefusalObservation` producer can pair an arbitrary refusal with a node without executing
that node's checked dispatch, so it establishes no dispatch outcome and has no place on the public surface. Lexical
definition/export absence guards and the real public compiler reference hold that boundary.

Post-handoff classification likewise has one owner: `Step.isPostHandoffStep` names every core and
project kind explicitly, and the facade delegates through the retained raw step. A wildcard silently
classifies a new kind, while the exhaustive match makes that decision part of the warning-clean build.
The constructor behavior matrix checks the current decisions independently of their spelling.

### Each projected node checks its descriptor

One admitted plan contains many operations and frames, so matching nominal scope and plan indices
does not establish that a descriptor belongs to the selected node. Dispatch compares both operation
and frame before running the node's callback and reports both coordinate pairs on refusal. The node
constructor remains private even at the kernel export boundary; existing facade and child projections
read the retained raw step through a kernel accessor. A caller cannot assemble a replacement projected
node around an independently selected callback. Operation-only and frame-only controls isolate these
runtime checks using genuinely admitted values, with any defensive index substitution named explicitly.

### `deploy-kind` deletes under both verbs

Only the provider VM distinguishes the two verbs: `project down` stops it, keeping the guest and its disk,
and `project destroy` deletes it. Its source share (`copy-source`) is retained across `down`, and every
other reversible node releases under both verbs. Kind is the one frame that could be expected to stop, and
it has no reliable stop/restart contract. Modelling a stop it cannot honour produces a cluster that is
neither running nor cleanly absent, so `deploy-kind` deletes the cluster under both verbs.

### Teardown scheduling is two passes, not one

A single depth-first pass re-offers the first failing node forever and starves its siblings. The scheduler
therefore searches twice: first for work not yet attempted, then for failed nodes. A failed node is
attempted once and is never retried within a run; the second pass exists only to detect that a failed node
is all that remains schedulable. The driver stops at that point without re-running the node and returns
every node still outstanding as a non-settled outcome. A permanently failing node therefore keeps its own
parent blocked while unrelated siblings drain, and the run ends with a report of the unsettled nodes rather
than a truncated traversal presented as settled.

### Foreign and refused observations are not failures

A conflict or a safety refusal means *this* resource is not ours to touch. Treating it as a failure aborts
the run's other owned cleanup, which is strictly worse: the run then leaks resources it does own. Both
settle their node without touching the object and are recorded separately from failures.

### A truncated traversal cannot be a settled destroy

Settlement is checked against the projection's own node set, not against "the traversal finished". Otherwise
a one-frame run mints settled-destroy evidence for nodes it never visited.

### Generative handles are never serialized

Recovery reconstructs the same plan **identity** under a new in-process handle. Serializing a handle,
journal, or receipt would let a value outlive the process that can validate it, and a delayed one then
becomes indistinguishable from a live one.

### Durable record fields preserve exact UTF-8

A durable text field must retain the identity its producer wrote. Char8 narrowing can turn one Unicode
identity into another, while trimming can turn a refused field into an admitted one. Mode's private
field codec therefore encodes UTF-8, decodes it strictly, and preserves every character. Invalid bytes
reach the existing malformed-record refusal instead of a replacement or fallback interpretation.

Field grammar remains separate from transport. Run and invocation-close keys use their bounded ASCII
alphabets; a Mode migration key can carry Unicode without changing on readback. Mode and Session share
one numeric grammar: canonical ASCII unsigned decimal within `Word64`, at most 20 digits before bounded
`Integer` parsing, with a `showWord` round trip. Signs, whitespace, alternate bases, parentheses, leading
zeros other than `0`, and arithmetic wrapping cannot name another generation. Each caller retains its
own positivity check. Session's imported Prepared field transport remains Char8 and is not made UTF-8
by this numeric rule.

*Absence and value guards:* `AuthoritySpec` bounds its source check to the three private field-codec
declarations, rejects Char8 conversion and trimming, and pins their UTF-8 primitives. Its public ingress
cases cover identity and numeric refusal while preserving the affected record. `LifecycleSpec` exercises
existing-bound admission with invalid UTF-8 acknowledgment and migration fields, checks the exact record
keys and unchanged protected image, and independently recovers a legal Unicode migration key unchanged.
The writer's encoding is held by source/primitive evidence; these cases do not claim a public Unicode
writer path or require a new authority producer.

`SessionSpec` separately writes stamped Closing-journal targets and checks exact malformed-number
refusals with the seeded image preserved. Controls for `7` and the maximum `Word64` retain exact values,
while zero is refused by the Closing rule. These journal cases exercise Session's numeric admission;
they do not independently execute fence or gate admission or establish UTF-8 field transport.

### A proof is compared against the plan digest even when the indices match

Phantom type indices alone admit a proof taken over one plan being presented for another whenever the two
share an index. The digest comparison is what makes the pairing a fact rather than a convention.

### Snapshot writers consume canonical plans

A snapshot writer that accepts independently chosen digest text can persist a binding to no represented
plan. The public persistence primitive instead consumes an opaque canonical snapshot and derives its
specification, configuration, plan digest and bytes from that value. Its revision remains explicit.
Configuration digest and canonical bytes form one optional material unit in the protected and verified
carriers; a partial pair has no constructor state. One bounded framed codec writes that unit without an
alternate tab-separated representation or an encoder-only tag.

An absent material unit remains readable in the framed format for compatibility. That readback is a
decoded protected record, not independent authentication of an admitted plan. Indexed admission supplies
the exact plan and compares all canonical bytes and digests. The writer boundary and that semantic join
therefore state different guarantees.

*Absence and value guards:* the authority suite checks the complete library inventory for the absent
free-digest writer and alternate decoder definitions and checks the writer's public export boundary.
The exact sealed export pin holds the same surface. An import of a deleted identifier would fail even
without this boundary, so no such compile-fail fixture stands in for these checks. Runtime cases retain
immutable/idempotent persistence, compare canonical readback projections, refuse ordinary and overflowing
tab-format revisions at their actual keys, and distinguish fresh binding from rebinding. Ordinary revision
`1` establishes format refusal independently of numeric overflow. These controls establish neither
whole-store fresh-root refusal ordering nor the remaining profile-slot admission checks.

---

## Recovery

### Unresolved outcomes are classified explicitly

A recognized phase can still describe an unresolved effect. Treating every decoded constructor as safe
to continue would turn recognition into authority; leaving known outcomes to an unknown-text fallback
would hide an omitted classification arm. Session therefore decodes one private closed vocabulary of
45 names and handles every constructor. Its seven recognized outcome-unknown phases explicitly return
`UnknownDisposition`, while an undecodable spelling reaches that disposition separately. Neither path
grants effect authority.

`Reserved` is continuable before its next backend call, bringing that set to six without asserting that
no earlier effect occurred. The nine-member fenced-retry whitelist stays unchanged; same-identity
ordinary/adopted teardown returns to `Committed`/`AdoptionCommitted`. Observed managed success, repair
target and phase-to success classify as settled with no further effect authority. Classification alone
does not record a commit or mint prior-commit evidence or a receipt.

*Vocabulary guard:* `SessionSpec` states a literal expected class for every name. A shared strict
nullary-data-declaration reader compares the 43 producer rows with the actual
`Reconcile.PersistedJournalPhase` declaration and all 45 rows with private `RecordedPhase`. It reuses
the source blocks and lexer, so comments, strings and another type cannot manufacture coverage, and
missing, ambiguous or unsupported declarations refuse the check. Its semantic fixtures hold that
closed grammar instead of relying on token occurrence. Enum-derived exact decoding and named exhaustive
unresolved arms also receive source review: public `UnknownDisposition` results alone cannot distinguish
successful private decoding from fallback. No testing authority seam is needed for this vocabulary check.

### Opaque snapshot views retain the actual canonical value

A stable reporting view and a canonical writer input are distinct opaque wrappers, not interchangeable
byte strings. Tests need not open a public reader or cast between them. One production private unit can
own both representations while the plan encoder and public facade keep their existing interfaces. A
package test then opens the private stable wrapper returned by a genuine admitted plan and receives the
same retained canonical value, with its root, bytes and digest intact. It constructs no snapshot from raw
step vocabulary or arbitrary digest text. Main and tests depend on that single compiled unit; separate
source copies would create different nominal identities and would prove no interoperability.

### Shared runtime state has one nominal identity

Carrier and runtime representations can live in a common production private unit without moving the
host configuration, prepared-gate algorithms or dependency registry. Parametric payload slots let main
specialize the shared types to its actual gate and dependency-package types. Core parameters stay nominal;
the aliases inherit those roles. The fixed interpreter and package tests then allocate the same real
state. A second compiled copy, a cast, or an injected operation/dependency accessor would lose that proof.

The dependency-testing unit and main currently compile different dependency-package identities. A shared
core therefore imports neither identity; its main alias selects main's actual package. Algorithms that
compare dependency commitments or inspect a prepared operation remain beside those genuine types in main.

### Lifecycle context retains jointly admitted frame evidence

The public lifecycle-context join gets its current frame, project frame and validated context together
from `withCurrentFrame`. That boundary proves that their semantic frame identities agree and belong to
the admitted plan. The admitted topology is a nonempty chain, so its first frame is its unique root.
The private context constructor retains these established facts and derives root membership from that
first frame; it needs no independent failure vocabulary for evidence its only caller already admitted.

`LifecycleContextFrameEvidenceMismatch`, `LifecycleContextFrameOutsidePlan` and `LifecycleContextPlanRootCount`
are rejected alternatives for that private constructor: reaching them through the public join requires
forged private input. Their lexical absence guard belongs with the context foundation. The earlier public
binary-context topology refusal remains live, and the root-only borrower still refuses a genuinely nested
context when a public root command gate consumes it. Neither proof requires a test-only constructor or
private-module access seam.

### Acquisition admission has one live route

The plan-bound opener joins the root, bound lease, snapshot and exact plan before the acquisition journal
exists. Cursor recovery then uses that admitted journal and its immutable source record. Independent
reopeners duplicate the authority boundary without a production consumer: the rejected
`reopenExistingAcquisitionCursorKernel` and `reopenExistingReverseAcquisitionJournalKernel` surfaces and
their `reopenExistingAcquisitionJournalInEntry`, `requireChildCursorPresence` and `childAcquisitionKey`
helpers supply no additional lifecycle contract. A lexical definition/export guard holds their absence
on the single acquisition route. The live acquisition key still validates and encodes its
project/run/broker coordinates directly from the immutable binding.

### Recovery runs on a fresh broker generation

Resuming the dead run's generation makes a delayed permit from that run indistinguishable from a live one.
A fresh generation fences the old permits out.

The reopening is not free of writes: it re-records the old run's Harness mode and bound lease under the
fresh generation, and a reopening that then refuses leaves them recorded there. Recovery stays idempotent
because of two facts together. The reopening never writes the records that must survive it — the plan
snapshot and the durable invocation disposition — and no recovery branch reads a retained record's
generation: binding a lease compares generations only for an unbound lease, releasing a mode compares the
mode alone, and a close journal is keyed by its Closing epoch. A second attempt therefore reads the same
state and reaches the same branch. A change that compares generations on a bound lease or a retained mode
breaks that idempotence.

### Reopening rechecks the lease it was handed

The sweep observes leases at an earlier store version. Between that observation and the reopening, a lease
may have been closed by a competing resolver or bound to a different snapshot. Without the recheck the
reopening proceeds past classification on a dead run and then fails later with a misleading cause — naming
a missing mode rather than the closed lease that is the actual state.

### A recovered run gets destroy authority and nothing else

Recovery exists to settle what a predecessor left. Given `up` authority it could start new work under a
plan it did not build; given harness planning authority it could hand a project a fresh profile. It
therefore receives the destroy root, the already-bound lease, the old snapshot, and the narrow close
authority — and no fresh profile, no harness authority, and no unbound lease to rebind.

### The sweep rechecks after its callbacks

A fold that resolved nothing must not report a vacuous success. Re-reading the incomplete set after the
callbacks is what makes "every abandoned run is settled" an observation rather than a claim.

### A shared lifecycle-authority mount is not a recursive transport

A shared directory does not provide one portable protected-store transaction domain. Direct processes on
one kernel may share a lock and rename implementation, but Incus, Lima, and WSL cross filesystem and VM
boundaries whose lock, atomic-rename, cache-coherence, ownership, and failure semantics are not one contract.
An architecture that relies on those semantics therefore changes its authority guarantee with the selected
lift. Mounting the authority namespace also gives the nested process raw access to records it has no reason
to name or mutate.

Durable lifecycle authority consequently stays at the topology root. The root owns the protected store,
bound lease and snapshot, frame catalog, and per-frame journals; a nested executor receives one exact rooted
grant, performs the selected local probe or effect, and returns an observation.

### A generic protected-store RPC cannot stand in for rooted coordination

A read/list/compare-and-swap service lets a nested caller choose record keys, expected versions, and new
bytes. That is durable authority, not a narrow execution grant. Restricting the methods does not repair the
identity mismatch: the global lease and acquisition snapshot are bound to the root plan digest, while an
independently reconstructed projected child plan has its own digest and local identity. Treating the root
journal as if it were a child-plan journal either fails the exact binding checks or silently relabels one
authority as another.

The root instead projects the target plan and operation set into an immutable catalog, selects each frame
transition itself, records Unknown before the effect, and settles only the observation for that exact grant.
The executor never chooses a snapshot, journal row, operation set, or compare-and-swap payload.

### An ephemeral child key does not authenticate the child to its launcher

The launcher can generate, retain, and pass any ephemeral private key the child would use. A signature from
that key therefore proves possession of launcher-supplied bytes; it does not prove that an independently
identified physical child produced the request, and an immediate parent can impersonate the same key.
Authenticating that stronger claim requires an independently provisioned per-frame identity or platform
attestation.

The recursive protocol has a narrower, explicit threat boundary. Root signatures authenticate coordinator
responses, while sealed package-private request construction plus exact requester path, stage, ordinal,
nonce, and predecessor digest prevent accidental substitution, cross-edge confusion, malformed traffic, and
stale replay among cooperating interpreters. They do not defend against a malicious same-privilege launcher
or intermediate process. Claiming only that boundary keeps the type-level guarantee honest.

---

## Configuration and delivery

### A child config is written in place at the frame that announces it

A build-then-copy path and a mount path are two representations of one delivery, and they can disagree
about which bytes the child actually reads. In-place delivery at the announcing node makes the announcement
and the bytes the same fact.

### A container closes the lift context

A raw layer list permits a container followed by a VM or another container. Separate readers can then
select different boundaries for dispatch, stdin and the execution frame. Checking one consumer does
not make every other projection agree.

An opaque `VMStack` admits only VM appenders. `vmContext` closes it without a container, while
`inContainer` closes it with one terminal container; neither result can be passed to a VM appender.
The opaque `LiftContext` retains that prefix and optional container as its one representation. Ordinary
`liftLayers` and `liftVMStack` readers expose descriptive state without exporting a record label.
Incoming raw lists pass checked reconstruction before a context exists. Folding, stdin, frame and
delivery consume the retained components, so delivery needs no reparsing or fallback to recover its VM
prefix. These are shape guarantees, not provider readiness or invocation authority.

*Type and absence proofs:* `core/hostbootstrap-core/test/compile-fail/VMLayerAfterContainer.hs`
first builds a legitimate closed container, then attempts to append a VM.
`core/hostbootstrap-core/test/compile-fail/RecordUpdateLiftLayers.hs`
uses the in-scope ordinary getter as a record label;
the actual earlier record module permits that same fixture, while the closed API refuses it.
`core/hostbootstrap-core/test/compile-fail/ForgeVMStack.hs` names the real private
constructor with a well-typed container layer.
`core/hostbootstrap-core/test/compile-fail/ForgeLiftContext.hs` supplies a valid
VM stack and optional container to the real private context constructor; exposing only that constructor
makes the unchanged fixture compile, identifying privacy as its rejection. Public compiler
checks, exact exports in both facades, and ordinary-reader controls hold these boundaries. Closed-value
tests retain layer order, record-style Show, frame, stdin and delivery behavior; they make no live
provider-execution claim.

### VM crossings share one placement renderer

Working directory, non-interactivity and elevation describe where a command runs; they do not define
a second transport. One `VMPlacement` feeds each provider's renderer for both ordinary and lifecycle
leaves, and one inner fold applies it at every VM layer. Every WSL crossing uses `--exec` so the
requested command vector reaches the guest without default-shell parsing.

The placement fields remain independent. Lima and WSL emit the whole sudo prefix only when elevated,
with `-n` only when also non-interactive; Incus already runs as root. Ordinary Lima enables elevation
to preserve its `sudo -H` behavior, while a direct renderer call with `foldPlacement` does not.
Lifecycle placement requests `/`, non-interactivity and elevation. Sharing its renderer does not
merge the authenticated lifecycle authority channel with ordinary command execution.

The ownership column declares whose kernel holds the clauses. Production chooses its route
through the lift transport, so a public `frameOwnsLocally` decision would invite a second
choice beside that route. The descriptive column supplies no authority to ship or run.

*Absence and value guards:* `LiftSpec` rejects `insideLifecycleVM` and placement argument literals in
the generic Lift module. Independent literal vectors in
`LiftContextSpec` cover every combination of the three placement fields and preserve the ordinary
wrappers. Lift cases cover single and nested lifecycle crossings and unchanged metacharacter arguments.
OwnershipShippedSpec's "the ownership column offers no second routing decision" guards
the absent routing helper while its host and crossing cases retain the descriptive column.
These pure and source controls establish no live provider execution.

### Frame transactions share their production dispatcher

A frame transaction selects its owner interpreter through one production dispatcher,
`HostBootstrap.CLI.interpretFrameTransaction`. Project and suite child entries use that same
route. A routing copy in a test executable can pass while the production dispatcher fails,
so the suite imports the production function and keeps no direct owner-interpreter routing.

*Absence and value guards:* OwnershipShippedSpec's "the crossing child uses the production
frame transaction dispatcher" checks the actual suite entry's import and absence of direct
owner-interpreter calls. Its empty-context take/give-back and frame-refusal cases cross a real
process boundary through the shared dispatcher. The child-tree fixture wrapper recognizes its
own process-group probe and delegates ordinary transactions to that production route.
These cases establish the shared local route; live provider confirmation is a separate gate.

### Reverse routes are reconstructed from retained plan edges

A prepared reverse descent retains the exact parent, child, subtree and verb admitted by its rooted
catalog. Its launch route comes from the retained topology edges, collected from the root in plan
order. Checking each fragment separately does not establish the shape of their concatenation, so
checked reconstruction consumes the complete collected list before a context reaches its continuation.
Graph refusals remain primary; an invalid complete shape is a descriptive route refusal. A partial
route or a local fallback would launch different work from the retained edge.

Catalog admission already checks each immediate child context and forbids descent from a container.
The private prepared package therefore cannot lawfully contain a malformed terminal route. Creating
an authority producer solely to manufacture such a test input would weaken the boundary the test is
meant to hold. Public checked-constructor negatives establish shape refusal, while the public recursive
CLI fixture observes real composed crossing arguments and child-first reverse work on its supported
native guest row. Its Windows refusal branch makes no guest-execution claim.

*Absence and flow guards:* the scoped TeardownSpec collector control rejects raw context construction
and a replacement local route, and links complete collection, checked reconstruction and its returned
context. Existing package-privacy controls retain the prepared-descent boundary. RecursiveLifecycleSpec
observes the existing public route rather than a synthetic private producer.

### Container configuration is copied before its entry point starts

The image owns its entry point. Configuration delivery describes a filesystem projection, so an
interpreter that writes a file and selects an executable would introduce a second launch authority.
Native Docker operations express the actual dependency: create the stopped container, copy one regular
ustar entry, then start attached. Every operation crosses the same VM prefix through the existing lift
and resolved-tool boundary. A descriptor that can represent only one command refuses this workflow.

Delivery retains only its write path and projection payload. Canonical binding records that destination
and the payload digest, so changing either changes the binding without recording the raw projection.
This two-field record belongs to canonical snapshot format 9. The versioned parser refuses earlier formats
rather than interpreting a different record shape under the same version. Tests recover an actual
persisted delivering plan and refuse rehashed incompatible shapes before yielding evidence.

The archive contains the explicit supplied input. UTF-8 byte lengths, checksum, block padding and trailer
belong to the archive encoder; the existing binary pipe preserves them through UTF-8 encoding. Creation
and start receive no projection input. The destination directory must exist, and the container ID must
be admitted before it can name a dependent operation.

Once a usable ID exists, copy/start failure attempts removal only under the requested remove policy.
The original failure remains primary even when cleanup refuses; an auto-removed container can also
refuse removal. An exception propagates unchanged after the applicable attempt. No usable creation ID
means no identity on which this workflow can promise cleanup.

*Absence and flow guards:* `LiftSpec` inspects actual runner commands and stdin, independently checks
archive bytes, and holds ordering, failure propagation, VM crossings and cleanup attempts. Its source
check rejects the config-writing interpreter and override. The exact export inventory pins the actual
public surface. These static controls establish neither live extraction nor the absence of a container.

### The install is a hard link with no replace, never a symbolic link

The inspector that verifies an installed sibling refuses a symbolic link, so a symlink install is
unreachable on every platform *and* leaves a dangling destination behind when it fails. The primitive the
operation needs is create-if-absent hard link.

### Tokens never travel through Dhall, `argv`, or the environment

A *token* here is the one-time authority grant core mints for one handoff, bound to the exact scope, plan
revision, broker generation, edge, payload and config digests, verb, and phase (§ Y). Dhall is durable
configuration that outlives the run. `argv` and the environment are readable by other processes running
as the same user — through `/proc/<pid>/cmdline` and `/proc/<pid>/environ` on Linux, or through container
inspection — and are routinely captured in process listings, logs, and crash dumps. A one-time grant that
leaks before it is consumed is not one-time, so tokens travel only on the private process channel.

The rule covers core-minted grants, not forwarded operator credentials. A registry credential is the
operator's standing login rather than a grant core mints or can make one-time. Its forwarding keeps the
value out of constructed `argv`, Dhall, and image layers, but a project container receives it through its
environment until the in-container binary consumes it;
[registry_credentials.md](../documents/engineering/registry_credentials.md) states that exposure and the
limits of its cleanup.

### Core owns no default config values and no fixed config type

A default is a decision made on behalf of a project that core cannot validate. Every project-owned value
arrives through the project's own codec, so a missing value is a refusal rather than a silent core default.

### Secret references are scope-indexed

If one secret type serves both scopes, a test-only plaintext value is representable in production
configuration and is excluded only by consumer policy. Indexing the type by scope makes it
*unrepresentable*, which is a stronger guarantee than a policy anyone can forget.

The Harness authority's nominal project and run indices bind fixture plaintext to its run. Copying a
descriptive run name into each plaintext reference adds a second value that no reader needs. The narrow
config authority is an opaque token; the root authority retains the descriptive name. Plaintext
construction evaluates the supplied token before returning a reference.

The token does have one reader: a Harness codec must refuse a config naming another run. So the token keeps the name it was
minted with and answers only `harnessConfigAuthorityNamesRun` for a candidate; it exports no getter and no plaintext
reference carries the name. The run name is the run's directory name, not a secret, and a verdict mints nothing. Rejected:
a `harnessConfigRunName` getter, which invites copying the name into other values; comparing at assembly only, which leaves a
decoded or child-delivered config unchecked by the codec that admits it; and passing the root authority to the codec, which
widens the instance's authority to read one name.

*Absence guard:* `SchemaSpec` inventories library definitions and rejects `harnessConfigRunName`;
the two authority run-coercion fixtures reject re-indexing without a constructor.

---

## Builds and the base image

### One host-compatible Cabal project, not a container-only freeze

The base image's Cabal store is an **opportunistic cache**, not a solver API. A container-only project file
or a base-owned freeze fragment turns a cache miss into a hard failure, and it hides drift between the
repository and the published base. With one host-compatible project, a miss simply resolves and builds.

### The base is rebuilt and republished, never replayed from a lock

A rebuild's purpose is to discover the *current* compatible upstream versions. Replaying a committed input
lock produces a base that no longer reflects what consumers will actually resolve against, so the published
tag stops being useful evidence.

Building the base locally and testing derived projects against the un-republished local image hides exactly
the drift the rebuild exists to surface.

### `fourmolu` and `hlint` are not a leg of the host static gate

The style contract is committed — `fourmolu.yaml` and `.hlint.yaml` at the repository root — so the style
is a property of the repository rather than of whichever tool version happens to be installed. Neither
tool's version is pinned: the rolling base installs the current compatible release, and a host carries
whatever its maintainer installed. The two tools therefore run where a maintainer or a build has provided
them: the repository's own source gate (`base build` and `base build-and-push`) runs both on the host,
against the committed configuration, before any Cabal leg; and a derived project runs them through its
in-container `check-code` during its image build.

They are not a leg of the host static gate (§ JJ), which must pass on every supported outer host with only
the toolchain the plan pins. The host static gate is therefore not the complete quality gate — a fact
worth stating rather than assuming away. [code_check_doctrine.md](../documents/engineering/code_check_doctrine.md)
is the canonical home for where each tool runs.

### A declared project name equals the invoked executable identity

Otherwise one binary can present itself as another project and read that project's configuration and state.

---

## Phase organization

### Substrate confirmation is owned by a terminal phase, not by the phase that wrote the code

If a phase stays open until it has been confirmed on hardware it names, then a phase naming four lanes is
unclosable on any single machine — and under numerical order it blocks everything after it. Worse, the
lanes are not substitutable: a run on one provider or architecture validates only that lane, so no amount
of running one closes another.

Splitting confirmation into terminal per-substrate phases keeps every building phase closable on the
baseline, and keeps the confirmation obligation explicit instead of dropping it.

### A phase's gate needs one machine, so changing machines happens between phases

Terminal per-substrate phases are not enough if a terminal phase's own gate spans machines. A terminal phase
whose gate is the host static gate on four gate hosts — macOS, arm64 Linux, x86_64 Linux, and Windows — cannot be
closed by any single machine: its evidence has to be gathered one machine at a time on the machines the substrate
phases already use, and each session collects results for a phase other than the one it was convened for. Two
costs follow. A phase stays open for want of a machine the session does not have. And the work of a lower phase
that only a particular machine can build or run — a Windows-only branch of a process launcher, a Windows
access-control list on a key file — sits in a baseline phase that cannot honestly close on the machine it is
developed on.

The decision is that a phase's gate requires at most one gate hardware set: an Apple Silicon Mac, an x86_64
Linux machine with an NVIDIA GPU, or an x86_64 Windows machine with an NVIDIA GPU (§ II). The acceptance phase of
each machine owns everything that machine produces: its substrate acceptance, the gate-host runs its machine
presents, and the native base publication of its architecture. The portability claim is carried by three
acceptance gates holding against the same covered source, not by a phase of its own. A sprint that would need a second
machine is split at the machine boundary: the part the phase's own machine can build and test closes there,
and the live confirmation, with any code only the other hardware can build or exercise, becomes a sprint of
the acceptance phase that declares that hardware. The cost of changing machines is a person physically
changing machines, which is the most expensive step in the plan, so the plan pays it between phases and never
inside one.

Rejected: a dedicated cross-family phase. It gives the portability claim one owner, but its gate needs every
machine, which is the shape of the previous entry's four-lane phase with machines in place of providers.
Rejected also: letting a baseline phase name the machines it prefers. A baseline gate that needs a second
machine either never closes or closes on a claim its own machine cannot reproduce.

A consequence is stated here so it is not mistaken for a defect. The standards file is a fixed input of every
deferred phase's covers digest, so a doctrine revision expires the recorded evidence of every `Done` deferred
phase and reopens each for one re-run of its own gate on one machine. That is the price of evidence that names
the tree it tested.

*Absence guard:* mechanical. `checkSubstrateBudget` counts the non-baseline substrates over a phase's header and
every sprint together and refuses a baseline header over an accelerator sprint, and `checkGateHardware` reads each
header's gate and refuses one that names more than one gate hardware, or the wrong one for the phase's substrate.
Phase 0's Sprint 0.11 landed both with fixtures.

### Sprints are budgeted because unbudgeted sprints absorb whole phases

A sprint with no size limit becomes the place all remaining work accumulates: its remaining-work section
grows into a chronicle, its dependencies become the union of everything it bundles, and bundling is what
manufactures dependency cycles between sprints that individually have none.

---

## Gates and validation

### A source-byte guard reads bytes, because a locale-decoded read freezes the wrong thing

A frozen source digest exists to say "this module has not drifted". Computing it by decoding the file to
text through the process locale and re-encoding makes the digest a property of the host's active code
page as much as of the file: the same bytes hash differently on a UTF-8 host and a legacy-code-page one,
and on Windows the read additionally strips carriage returns, so a guard meant to freeze a module instead
freezes a console setting and a newline convention, and the failure it reports names the wrong culprit.
Reading the bytes removes both. The suite driver still fixes the encoding once, because the same
reasoning covers a golden comparison over captured command output, and fixing it centrally is what stops
each spec fixing it locally and differently.

A frozen digest also has a subject, and the subject is what the sprint owns. Freezing a whole shared
package description instead of the stanza a sprint claims couples every later sprint to that evidence:
adding a test module to the file falsifies a digest owned by phases that have nothing to do with the
change, and § A's numerical order has no edge to express that (§ C).

*Absence guard:* the suite asserts that no spec derives a frozen digest from a locale-decoded read, and
that the driver **applies** the locale fix rather than merely importing it (§ JJ).

### A host fixture is absolute on its own host, because a POSIX literal asserts a platform

A `HostConfig` tool table names executables the **outer host** resolves and invokes, and § K requires
every one of them to be an absolute path admitted by one total constructor. A fixture that writes
`/usr/bin/python3` into that table is not stating the contract; it is stating that the developer's host
is POSIX. On Windows the same value is drive-relative and the constructor correctly rejects it, so the
suite reports a broken contract where there is none — while the actual guard, that no bare command name
can be invoked, was never in question.

The split that makes this safe already exists in the architecture: a guest path names a file on a
different machine, reached through one host-provider command, and stays POSIX. Only the host side is a
host path.

*Absence guard:* the suite asserts that no host tool-path fixture bypasses the fixture-path constructor,
and that repo-relative module allow-lists are compared separator-neutrally (§ JJ).

### A root encoder is tested through a real filesystem root

A test that splices its own encoded root bytes observes its own encoder. The production encoder must
instead consume two actual canonical filesystem roots, one containing a lone surrogate and one the
replacement character, under the same profile, configuration and step graph. The test inspects the
root frame itself, including the big-endian surrogate code point, as well as the distinct snapshot
bytes and digests. A configuration difference cannot stand in for preservation of the root.

Some host filename APIs refuse the surrogate name. One fixed conditional family records the actual
`createDirectory` filename or encoding refusal after an ASCII control proves its parent writable.
The case and manifest share one cached capability observation. Permission, resource and cleanup errors
fail; a successful create requires the complete canonical-root encoder proof. Later canonicalization
or assertion failures cannot become an unsupported result.

*Value and completion guards:* the case remains present on every host and completes either the real
encoder row or its observed filename-refusal branch through the existing conditional-case accounting.

### Outer-host portability is not a substrate, and a static gate is not a substrate gate

*Substrate* in this entry means the plan's hardware-context declaration — the `**Substrates**:` header
field (§ II) — not the detected outer host that `SubstrateName` classifies. Two claims are easy to
conflate. "These sources build and self-test on this outer host" is a portability claim; "these effects ran
inside the `linux-cpu` realization" — the native Linux container path, the Lima/Colima VM, or the WSL2 VM
of § II's table — is a substrate claim. Treating a native
static run as a substrate gate would let a phase claim provider, container, and POSIX-process coverage it
never exercised. Treating outer-host portability as a *substrate* would be the opposite error: every
phase would appear to declare `windows` merely for compiling there, exhausting the one-substrate budget
that exists to keep acceptance obligations legible.

Keeping them apart is what makes § N honest. A binary the plan builds host-native on every substrate is
built from sources that compile and self-test on every supported outer host; a repository whose own
suites only run on POSIX cannot claim that.

A third term is needed to say either sentence without ambiguity. § II's *outer host* pairs a physical
machine with the provider it realizes a hardware context through, because that pairing is what selects a
substrate and what an acceptance phase confirms. But a gate run is evidence about the machine the gate
*process* ran on, whatever created it — which is why the same words could not describe a container run on
macOS: read one way it is Linux evidence, read the other it is macOS evidence, and without a separate term
the plan would record it both ways in different places. § JJ's *gate host* names the reading gate
evidence uses: the OS family, architecture, and toolchain of the gate process, so a Linux container on a
Mac is a Linux gate host. Provisioning machinery is not a source of gate hosts: `ensure wsl2`, `ensure
lima`, and the provider reconcilers establish the substrate the project under test runs in, while a WSL2
distribution a developer installs to compile on Linux is a Linux gate host like any other, and how it was
obtained is outside the plan.

*Absence guard:* the substrate budget check, plus the § JJ rule that a phase whose suites do not hold the
harness rules is `Active` until they do.

### A fake is a symptom of an effect that swallowed a decision

A suite reaches for a stand-in binary when the logic that decides what to do with that binary's output
lives inside a subprocess, and for an injected executor when the classification that follows a command
lives beside the command. In both cases the fake is not the problem; it is the only way left to test a
decision that has nowhere else to be called from.

That is why "remove the fakes" and "lift the logic into pure functions" are one task rather than two.
Once the decision is a total function over a closed sum, the test applies the real function to real
values, and the stand-in has nothing left to stand in for. What remains impure is a short enumerated list
of kernel operations, and those are tested against the real kernel in a temporary directory — because a
fake `open` proves nothing that the real one would not prove more cheaply.

The failure this prevents is specific and quiet. A gate that drives a stand-in proves the stand-in works.
When the real tool changes behaviour, or the real kernel refuses where the fake agreed, every test still
passes and the number at the bottom of the run is unchanged. A seam whose only production instance lives
in an opt-in component has the same shape: the ordinary gate exercises the substitute, and the thing it
claims to cover is covered somewhere nobody runs.

*Absence guard:* `PortabilitySpec` confines PATH bindings to the recursive process-transport fixture's
named environment and the native resolver's single bracketed ambient-state probe. The latter plants
hostile executable candidates and saves, sets, checks and restores PATH/HOME and the current directory
while calling the real in-process observer; it proves that ambient discovery cannot select a tool.
The guard requires exactly one PATH write inside that named probe and no additional PATH binding
elsewhere in its spec. No production module names a transaction crash point.

A process-global or thread-local `ResolverOverride` in the production resolver lets a fixture
supply the home, bootstrap identity and command result before actual host admission. Making its
installer Cabal-private does not remove that alternate producer from the operator binary.
Fixture observation and pure settlement/revalidation views keep the test inputs descriptive;
they cannot redirect production discovery or mint a backend capability. ColimaSpec's source
absence guard scans every Haskell module in the Colima backend and the ensure source tree for
`ResolverOverride` and `currentTrustedResolverOverrideHomeForTesting`, with nonempty roots.

### A skipped case is worse than a failing one, because the total does not change

A conditional that changes an *expectation* keeps the evidence: the row is real, the host differs, and the
case still runs. A conditional that removes the case removes the evidence and leaves nothing behind that a
reader could notice — the suite reports a smaller number, and a smaller number looks exactly like a
smaller suite.

This is the most complete form of spoofing available, because it requires no bad faith at all. A module
excluded by a Cabal `os` condition is not compiled, so nothing about it is asserted; a group behind a
platform `#ifdef` is not counted, so its absence is invisible. A gate can report every test passing while
the whole subject of the phase went untested on that family.

Platform rows are therefore compiled everywhere and stubbed to a total refusal where they cannot apply,
and the suite reports what it did not run so the gate can compare that against a declared expectation.
The point is not to run impossible cases; it is to make an unrun case say so.

*Absence guard:* `PortabilitySpec` holds that no host `os`/`arch` condition in the package description
decides which modules are built (only `build-depends` may be host-conditional); `CoverageManifest` checks
each conditional family's case count against its declared size on every gate host.

### A test reads a file in full before it returns, because a lazy read holds its descriptor

A lazily read file keeps its descriptor until a major collection, so a suite that reads many files holds
many descriptors at once. The count grows with the cases that read, not with anything a case asserts, so a
host with a small default open-file limit fails cases for a reason unrelated to the code under test: 95 of
6,123 cases at the Ubuntu default of 1,024 on 2026-12-15, while the same suite passed with the limit raised.
Raising the limit only moves the host at which the suite breaks.

A strict read returns the whole file and releases the descriptor before the next line runs, so the number a
suite holds at once is fixed by its helpers rather than by its size, and the gate holds at each host's
default limit.

*Absence guard:* `PortabilitySpec` holds that no core or demo test source applies the lazy `readFile` of the
Prelude; a qualified read of strict bytes or text and the strict `readFile'` of `System.IO` are the forms a
test uses.

### The warning policy belongs to the package, not to the caller

A warning policy supplied as a command-line flag is a policy each caller must remember, and it is weakest
exactly when someone is in a hurry: a plain `cabal build` without the flag accepts what the gate refuses,
and a warning lands unnoticed. Declared in the `common warnings` stanza every component imports, `-Werror`
and `-Wpartial-fields` make a plain build refuse what the gate refuses (§ R). A per-module options pragma
is the same weakening scoped smaller and therefore harder to see.

*Absence guard:* `PortabilitySpec` holds that the `common warnings` stanza carries the required warning
flags and that no production module carries a GHC options pragma.

### A gate prefers the in-tree command, because a covers digest cannot see the program that ran

A `**Gate evidence**` row's digest measures repository bytes under the `**Evidence covers**` paths and
nothing else. A gate driven through a separately installed program — a pipx-installed `hostbootstrap` that
predates the tree, for example — exercises a program the source no longer describes, yet records the same
digest over the same tree as a run of the current source would. The evidence then certifies source the run
never executed, and no later check can tell the two apart.

A gate leg invoking `cabal` or `poetry` against the tree is guaranteed to exercise the source the digest
measures, so a gate prefers it (§ G). Because the repository ships two programs named `hostbootstrap` — the
Python bootstrapper and the bare core executable — a row that names one says which.

*Absence guard:* partial. `checkGateEvidenceLegs` holds that each `**Gate**` leg's tokens appear in a
recorded command; nothing reads which program the command invoked, so the in-tree preference is a rule
rather than a check.

---

## Effects, frames, and paths

### A script is a fork of the binary, and it is the fork nothing can check

A `.sh` or `.ps1` file in the tree is host-level logic the binary is supposed to own, written in a
language with no types, no tests, no access to the prepared-operation and authority machinery, and one
copy per platform. Its failure modes are the ones the Haskell surface was built to make unrepresentable:
an unquoted argument, a bare command name resolved against ambient `PATH`, an effect that runs twice
because a retry could not tell whether the first attempt landed. It also splits the operator surface —
some capabilities are verbs and some are files you must know to run — which is exactly what § P's fixed
command tree exists to prevent.

Compiled-in interpreter text is the same fork with the file inlined. A Python program in a string literal
is not more typed for living inside a Haskell module; it still parses its own protocol, still reimplements
the invariants the caller already states, and still has to be read in two languages to be reviewed. Where
it exists because the host capability looked unreachable — locking, descriptor passing, process groups,
no-follow opens, atomic replace — the platform binding was always there, and the host-wall backend proves
it by using it.

The one place the argument does not reach is a frame the binary has not been established in yet, because
§ N forbids copying a binary across hosts and a fresh guest has no toolchain. That bootstrap is small,
ordered, and finite, so it is a closed vocabulary with one owner rather than a licence (§ KK).

*Absence guard:* `EffectSpec` holds that the tree carries no script file, by extension or by `#!` header,
and that the shell quoter, the PowerShell quoter, the process runner (within its declared launch
boundaries), and the effect interpreter each have exactly one definition site; exact-argument cases in
`ProviderSpec`, `LiftSpec`, and `RegistrySpec` pin the crossing shapes. § KK's further requirement, that
interpreter-invocation tokens appear only in the guest bootstrap module, has no guard and does not hold:
production modules outside that module still compose `sh -c` and `bash -lc` programs — the registry
credential lift and programs in the provider backend. § KK is owned by the
[host-tools-and-substrate-detection phase](phase-3-host-tools-and-substrate-detection.md).

### A provider is a row, not a workflow, because two copies drift where no gate looks

The tempting shape is a module per provider: `Lima.hs`, `Incus.hs`, `Wsl2.hs`, each owning "how this
provider does the lifecycle". It reads well and it is wrong, because almost none of the lifecycle is
per-provider. The guarded destructive delete, the existence probe, the readiness wait, the budget-to-wall
rendering, and the four ownership clauses are one computation each, and writing them once per provider
produces copies that pass their own tests while disagreeing with each other — which is undetectable,
since no gate compares two providers' answers to the same question.

The guarded delete shows the shape of the failure exactly. Three copies each asked whether the name carries
the project's prefix, and each was tested by asking whether a differently-prefixed name refused. None of
them was asked what an **empty** prefix does, under which the guard is a prefix of every name and removes
whatever it is pointed at. One computation can be asked that question once; three copies have to be asked it
three times, by someone who thought to.

What genuinely differs is small and enumerable: the tool that reaches the frame, its argument shape, the
frame's path grammar, its sizing vocabulary, and its ownership primitive. That is a table, and a table has
the property the modules do not: a new provider cannot silently omit a behaviour, because a missing row
entry is a type error rather than an absent file.

WSL2 is where the cost is clearest. A WSL2 distribution is a Linux machine; treating it as a fourth
platform means writing Linux behaviour a fourth time and maintaining it against three others. Treating it
as a Windows-owned frame onto Linux leaves exactly one genuinely new problem — a single utility VM every
distribution shares, so its wall is host-global — which is a real, and realistically sized, module.

*Absence guard:* one crossing renderer; no per-substrate `case` outside the frame table and the detector;
no second implementation of an ownership clause.

### A provider builder has a production consumer

An exported argument builder expresses an operation the lifecycle actually selects. An argv fixture
alone proves only that an unused function can produce a list; exports, signatures, and equations do
not prove a production call. A provider row carries no builder solely for that fixture.

WSL stop releases the host-global resource wall and shuts down the shared utility VM. Per-distribution
termination cannot establish that postcondition, so `wslTerminateArgs` has no lifecycle role.

*Absence guard:* `test_provider_surface_has_one_dispatch_and_no_definition_only_builders` counts
expression uses and refuses the unused termination builder.

### A path belongs to the frame that reads it, because derivation says nothing

Asking "is this a host path or a guest path?" by looking at where the string was built gives the wrong
answer often enough to be a trap. A cluster state directory is derived from the canonical project root
with the host's own separator, which looks decisive — and is not, because the path is handed to an
ownership driver running inside the `linux-cpu` realization (the provider guest or container), which is
the only process that will ever
interpret it. The frame that reads a path is the frame whose grammar admits it.

Getting this backwards is expensive in both directions. Validate a guest path with the host's grammar and
the suite fails on an outer host where nothing is actually wrong. Validate a host path with a POSIX
grammar and it silently passes everywhere the author ran it, failing only on the platform nobody tried —
which is the same defect class § JJ exists to catch, arriving through a door § K did not cover.

*Absence guard:* a path validator's grammar matches the frame its value is declared to belong to, and
fixtures respect the same split (§ MM, § JJ).

### A service handler returns a closed effect-indexed program

An opaque role-parameter input does not bound an `IO ()` result. `ProgramServiceHandler` therefore returns
`ServiceProgram payload service effects ()`; the registry retains the declared row and matching payload
backend in the same existential package. Signed admission validates that row and Ready supplies acquired
handles. An unrestricted handler constructor or IO-returning selector would bypass this boundary.
`IOServiceHandler.hs`, the registry ownership guard, and `DocValidatorSpec` reject those shapes.

### Init publishes complete config bytes

An existence check before a write cannot decide an existing-output policy: another writer can take the
name between the check and publication. Refuse and keep therefore publish a flushed temporary through a
create-if-absent hard link; overwrite publishes through a same-directory atomic rename. A reader sees a
complete file, and a refusing or keeping writer never replaces a peer's bytes. Writing the destination in
place would expose truncation or partial output.

Identity provisioning follows publication and has its own failure outcome. A published config remains
available after provisioning fails, and an init rerun with the keep policy completes provisioning.

*Absence guard:* the scoped publisher's complete definition contains no `BS.writeFile`; schema publication
tests pin concurrent refusal, exact winner bytes, all three policies, and temporary cleanup.

## WSL readiness comes from platform status

A platform readiness probe observes the installed platform. WSL's `--status` reports the local
platform's condition; a no-installed-distributions diagnostic still identifies an installed platform.
Virtualization-disabled diagnostics take precedence over an exit-success code or a distribution
message, so the status classifier reads normalized stdout and stderr together.

The online distribution catalogue observes a separate network service. Its availability can change
while the local platform stays ready, and a reachable catalogue does not establish the platform's
virtualization capabilities. The readiness path therefore uses one local status response. Native
prerequisite observations and remediation remain a separate decision over that status.

*Absence guard:* `EnsureSpec` pins the complete `wsl2Ready` definition's one status observation and
rejects the removed `wsl2OnlineListReady` helper and online catalogue argv. Its classifier cases pin
diagnostic precedence and the installed-platform meaning of a no-distributions report.

## WSL prerequisites use native machine observations

Prerequisite decisions consume machine observations through native bindings. A text-producing
interpreter adds executable discovery, process startup, output decoding, and a textual protocol to a
boolean observation. The native boundary reports the value it can observe, or an explicit unsupported
result when the platform or architecture cannot supply it.

Hypervisor presence takes precedence over the firmware feature report. Windows's firmware feature
reports virtualization enabled and available to the operating system; a zero result can also mean the
HAL cannot detect availability. It is not a direct, infallible reading of a BIOS switch. A running
hypervisor therefore makes that flag irrelevant to installation, while an unavailable report without a
hypervisor produces a refusal asking the operator to check BIOS/UEFI and host configuration. See the
[Windows processor-feature contract](https://learn.microsoft.com/en-us/windows/win32/api/processthreadsapi/nf-processthreadsapi-isprocessorfeaturepresent).

Successful reconciliation includes the requested default version. The shared install driver may see
readiness change between its caller's observation and its own probe and legitimately skip installing.
Its completion therefore refreshes tool resolution and uses the same default-version action as the
direct-ready path. This also supplies the installed WSL executable when the caller's original host
configuration predates installation.

*Absence guard:* `EnsureSpec` rejects the removed PowerShell probe helpers, the PowerShell tool token,
and `-Command` in `Ensure.Wsl2`. Its complete decision table and production-used ready argv hold the
replacement behavior; a structural guard pins refresh and the common setter after install completion.
`PortabilitySpec` requires the native C source to be registered for every build;
platform guards inside that source provide the supported observation or its explicit refusal.

## Incus convergence observes gaps before executing argv

A host provider daemon is shared with other project operations. Its installer observes actionable
capability and root-daemon gaps before selecting package, initialization, and restart work. Client
installation establishes the executable; daemon initialization belongs to the observed convergence
plan. A usable provider therefore has no package or restart action, and two gaps share one restart.
The admitted absolute Incus path stays bound to the probe and initialization, while installed tools
are re-resolved before later work.

Capability is architectural: QEMU, firmware, and virtiofsd must match the Linux host. Grouped argv
preserves the conjunction between capabilities and the alternatives within firmware or daemon paths.
A configured virtiofsd path is observed as executable too, because a retained resolver entry can outlive
the file. Typed PATH discovery has one owner in the host-tool catalog.

Host setup also depends on each command's result. An absent Docker forwarding chain skips its rules;
a failed rule check alone permits insertion. A module-load exit cannot prove the KVM device exists,
so the ordered attempts each recheck the device. Argument vectors and Haskell control flow retain these
observations without interpreter programs that swallow failures or merge steps.

*Absence and flow guards:* `EnsureSpec` rejects the three removed interpreter programs and pins
architecture-specific argv, observation-driven convergence, refresh, chain-missing skip, and per-attempt
KVM rechecks in the real definitions. `HostToolSpec` pins typed virtiofsd discovery and resolution.
Descriptive convergence facts select setup work; capability admission performs its own configured
observation.


## Incus capability admission performs its own observation

A descriptive status reports facts; it does not establish authority to mint a provider capability.
Even a Ready status returned by the pure classifier describes only its supplied observations. The
capability gate therefore accepts host configuration and runs the configured provider probe itself,
then consumes the descriptive result before minting the existing opaque capability. There is no
public status-to-capability path. Hiding the Ready constructor makes the public status vocabulary
clearer, while the gate's internal observation supplies the actual admission boundary.

The six non-ready statuses remain public so callers can report actionable failures. The descriptive
eliminator preserves their exact refusal text and reads a classifier-derived Ready as success without
creating authority. Daemon permission failure precedes VM and egress failures, and VM failure precedes
egress. The opt-in live harness consumes this same descriptive result for its read-only preflight.

The observation uses the caller-configured tool paths. Admission does not authenticate executable
contents or promise that a daemon remains ready indefinitely. It admits the scoped continuation from
the configured probe's current result, with no callback admitted on refusal.

*Constructor and flow guards:* independent public-only compile-fail fixtures reject the opaque
capability constructor and Ready constructor for their own diagnostics. `EnsureSpec` pins all six
literal refusals, a classifier-derived Ready control, failure precedence, and the actual empty-tool
configuration gate's refusal. Its callback test executes any admitted action before checking that no
callback ran. A balanced-definition guard links the real configured probe, descriptive eliminator,
and sole mint, and requires the reconciler to pass configuration to that gate directly.


## NVIDIA repository publication follows validated fetches

Fetching repository inputs and publishing them under system directories have different failure
boundaries. Both downloads must succeed and their bytes must be read and accepted before a privileged
publication command runs. Owned scratch storage keeps incomplete or refused inputs away from both
destinations and is cleaned after success, ordinary IO refusal, or asynchronous interruption.

A repository list is data, including its literal `$(ARCH)` marker. Haskell rewrites every supported
active HTTPS entry with the fixed signed-by keyring and preserves comments, blank lines, and final
newline behavior. An unsupported active entry refuses rather than remaining unsigned. Strict UTF-8
handling and rejection of absent or empty downloads keep decoding and missing-file failures before
publication too. This boundary does not promise atomic publication of both destination files or
rollback after a privileged command has started, and it does not establish the remote key's trust chain.

The runtime workflow consumes real bootstrap-tool and toolkit-tail command lists around an explicit
scratch stage. A static command vocabulary cannot represent a Haskell rewrite by pretending an
executable performs it. The resolved runner therefore receives only actual Curl and Sudo argument
vectors; the reconciler observes complete satisfaction before doing setup and refreshes installed tools
before using them. Its final nvkind smoke establishes default runtime and volume-mount GPU visibility;
CDI is configured separately and is not proved by that smoke.

*Absence and flow guards:* `EnsureSpec` rejects the removed repository interpreter program and pins
the real bootstrap, fetch, publication, and runtime-tail argv. The production-used scratch workflow's
recording runner supplies bytes only to its requested download paths and checks fetch/content refusal
before any publication, exact successful ordering, and cleanup. Pure list cases pin supported and
refused input bytes. A balanced-definition guard connects the no-op, tool refresh, scratch stage, tail,
and verification. These static controls make no live repository, GPU, or CDI acceptance claim.


## Docker future-login checks observe group and socket permissions

A newly granted group belongs to the user's account database before it belongs to the current
process. `id -nG <user>` observes that future-login membership directly. Haskell compares whole group
names against the actual Docker socket's owning group and requires its group-write bit; a substring,
a different owning group, or missing write permission cannot establish that access route.

The result-producing runner retains exit status and stdout. The shared checked-step callback returns
only completion and cannot supply this observation. Command and socket-metadata failures therefore
refuse explicitly before the existing current-session ACL path. Native POSIX metadata supplies the
group and mode, while native Windows reports an unsupported observation. Ordinary IO failures refuse;
this read-only verification does not mint authority or change host users or socket state.

The reconciler retains its existing group grant before verification. Current-session direct Docker
and ACL work follows successful verification. The check describes group-based socket permissions; it neither executes a
future login nor independently proves daemon connectivity. The Linux package plan refreshes apt
before installation. Every command is an argument vector, with no `sg` interpreter program.

*Absence and flow guards:* `EnsureSpec` pins whole-token and actual-group decisions, the group-write
bit, command and metadata refusals, and the exact `id -nG` observation order through the production-used
verifier. A balanced caller guard links refusal before the real ACL continuation and preserves the
existing direct-info and ACL path. Metadata-source guards pin native group/mode observation and the
explicit Windows refusal. The named absence guard rejects `sg` and interpreter argv, and the Linux
plan case pins apt update before installation. Portable fixture observations make no live-login or
host-permission mutation claim.


## Guest bootstrap steps come from admitted targets

Path admission must survive storage and observation. An opaque GuestPath retains the original spelling
of a POSIX-absolute guest path; target and step payloads carry that proof until argument rendering.
Common path admission precedes role labeling. The target receives six admitted purpose roles and
checks the toolchain pin before the toolchain home, preserving argument bytes and the frame that
interprets each coordinate.

A hidden target constructor alone does not close construction when exported record selectors still
permit updates. Private labels and ordinary readers prevent a caller from replacing an admitted field
outside the factory. Hidden step constructors likewise ensure the public vocabulary's steps come
from an admitted target's plan. The provided driver fixes their order; callers retain descriptive
kind, label, probe, and action readers without unchecked payload construction.

A common GuestPath establishes path validity, not coordinate identity. Six distinct purpose roles
separate the source, project, toolchain, bootstrapper, built-binary and installed-binary coordinates.
Each role is stored in the target and matching step payloads and adopted at the actual demo caller,
with its underlying path eliminated only for predicates or rendering. No raw factory path slot remains.
Toolchain-pin and `.ghcup` target checks retain their order, and presentation remains compatible. A role
labels a planned coordinate; runtime probes observe the properties each step declares.

*Constructor and reader guards:* public-only RepointGuestBootstrapTarget and ForgeGuestBootstrapStep
fixtures use admitted, correctly typed payloads and reject the actual selector or constructor access.
Their payload types match the current signatures so an unrelated type error cannot mask leakage.
The exact export inventory is registered in the real supplemental discovery list and keeps path,
target, and step constructors opaque. GuestBootstrapSpec checks ordinary reader definitions, path
admission, presentation, and the existing complete argument vectors and driver journals. Role controls
pin each coordinate's intended rendering positions; the final binary-role fixture rejects direct
transposition. Static validation makes no claim of bootstrapping a live guest.

## Why a tool supervisor retains its PID outside the tool group

A supervisor in the tool's process group cannot kill every remaining member and then return the
leader's status: its own fatal group signal prevents that return. Leaving the group while keeping
its PID live reserves the original group identifier. The tool and its descendants remain in that
group, so the supervisor can kill and observe them before it exits. An unreaped launcher child
similarly reserves its identifier while timeout or cancellation may still send a later group
signal. Reaping before final escalation permits identifier reuse between observation and signal.
After the last kill, bounded reaping cannot direct a later signal at an unrelated group.
A completed process handle has released the leader's identifier, so a later exception's cleanup
cannot send another group signal through it. Reader threads can hold Handle locks while waiting
for pipe input; stopping those threads before closing the handles makes capture cleanup bounded
even when a writer has left the retained process group.

Closed stdin is an absent descriptor, so a child can fail a read rather than observe end of file.
A binary null device opened read-only supplies actual EOF without inheriting the owner's input.
The shipped tool has no reason to inherit any other supervisor descriptor.

## The numbered-citation check reads comments, not code

A phase or sprint number written as prose rots when phases are renumbered, so documentation and source comments cite the owning phase
by name and link. The check once read every line of a source file as prose, which refused legal code: a term application whose local
binder is called `phase` followed by an integer, or a runtime literal that spells the words, is a value and not a citation. It now
classifies a source file's documentation comments first (Haskell line comments and nested block comments, Python comments and
docstrings), skips string and character literals so a comment marker inside a quoted string opens no comment, and keeps each
comment's own line number so a refusal names where the citation is. Markdown stays prose throughout, so the named-link rule is
unchanged there.

## A step execution carries the plan facts its capabilities need, because the plan itself stays out of the action

Several demo sprints were blocked on one fact: a cluster, chart, or image action holds only its `StepExecution`, and
every plan-indexed budget, workload, and binding API took a `ProjectPlan` that an action must never reach. The rule is
that no accessor, constructor, or witness hands a `ProjectPlan` to project code. The design that satisfies it is the
one the planned-resource accessors already use: when core mints an execution from the exact admitted plan
(`stepExecutionFor`), it projects into that execution's package exactly the plan facts that a capability needs, and
core functions taking the execution mint the capabilities with the execution's own nominal indices.

The first fact is the retained configuration's resource envelope, read through an optional `ProjectCfg` method
(`cfgResourceEnvelope`, default `Nothing`). `withExecutionValidatedBudget`, `withExecutionProviderBudgetCapability`,
`withExecutionPlannedWorkloadSet`, and the composite `withExecutionClusterBudget` derive the validated budget, the
provider admission, the verified workload set, the partition, and the cluster's own slice from it. Nothing about the
plan crosses a frame: a child frame mints its own execution from its own admitted plan, so it carries its own
envelope and there is no carried or signed witness to forge. The package already travels by the same private mint, so
no new authentication is added and none is weakened.

The second decision removes a circularity. A chart declaration carries a workload key and digest at plan authoring time,
before any plan exists, while the generative `PlannedWorkloadSet` and `BudgetPartition` exist only after admission. Both
sides are now one computation: plain `WorkloadShape` data, `workloadSetIdentity`, `budgetPartitionIdentity`, and
`chartDeclarationIdentity` produce the digests, the generative values call those functions, and `clusterBudgetPlan`
runs the whole pure derivation (fit, slice after overhead, provider minimum). A drift between the declaration and the
derived value is therefore a refusal at `withMatchingChartWorkloadDeclaration`, never two formulas disagreeing.
`withMatchingChartWorkloadDeclaration` yields the opaque `ChartWorkloadBinding`, and the chart preparer requires it.

Rejected alternatives:

- Exposing a `ProjectPlan` or a plan-projection accessor on the execution. It is the escape hatch the sealed-export
  inventory exists to prevent, and it makes every plan fact reachable by every action rather than the few a capability
  needs.
- A project-supplied envelope or budget handed to a core function (the shape `withActionResourceSlice` has). Any caller
  could name any budget, so the slice proved nothing about the plan.
- Making `BudgetCfg` a superclass of `ProjectCfg`, or threading it through the interpreter. Every config family, test
  fixtures included, would have to define a budget, against the rule that the universal project interface needs no
  resource fields. A defaulted optional method keeps the cost to the families that carry an envelope.
- A carried, signed witness transferred across frames like a runtime dependency package. The facts here are derived from
  the receiving frame's own plan, so nothing is transferred and nothing needs authenticating.

What this does not decide: the plan-indexed readiness probe mint (the in-VM Docker and registry resources are not
declared in the demo plan), role listener and durable-path facts for service handlers, a per-leaf slice below the
cluster slice, and the WSL provider-wall settlement adapter. Each needs its own plan declaration or backend adapter
beyond the execution projection, and the demo sprints that own them record what is missing.

## A provider with no guest declares no overhead explicitly, and only a backend without a guest may

The Bare route's live cluster takes its whole configured envelope, because its provider is the host Docker daemon and
nothing sits between the daemon and the kind node. The execution-bound budget chain, though, required a positive
provider overhead: `mkResourceBudget` refuses a zero dimension, and `clusterBudgetPlan` and `withBudgetPartition` summed
an overhead of that type. Moving the Bare route onto the chain with a positive overhead would have shrunk a live kind
control plane that no assistant session can run, and leaving it on a project-supplied slice kept a public function that
minted a `ResourceSlice` outside any partition.

The decision is a typed overhead, `ProviderOverhead`, with private constructors and two smart constructors:
`providerKeepsBack` takes a positive `ResourceBudget`, and `providerKeepsNothing` declares the absence. The partition
kernel is one function over that type (`withBudgetPartition` is it applied to a kept overhead, so its public signature
and every existing caller are unchanged). The absence is not free: `withExecutionClusterBudget` checks the provider
backend before any derivation, and `backendKeepsNoGuestOverhead` (a total function, no wildcard) answers true only for
`DockerNodeBackend` and `BareLinuxBackend`, so declaring no overhead for Colima, Lima, Incus, or WSL2 is a refusal
(`InvalidBudget`) naming the backend. Everything else is unchanged: the validated budget is the plan's own, the
provider admission and its exactness check run, the workload set must fit, the slice must meet the provider minimum,
and the slice comes from `withResourceSliceFor` over the partition. The partition identity encodes the two forms apart
(a kept overhead as its three decimal quantities, the absence as the non-numeric field `overhead:none`), so a
declaration that assumed one cannot match a partition that applied the other.

Rejected alternatives:

- A bare zero `ResourceBudget` (relaxing `mkResourceBudget`). It makes a zero quantity representable everywhere, so every
  other budget, slice, and workload would have to re-prove it is not zero, and a typo in a VM provider's overhead would
  silently size the guest as if it kept nothing.
- A `Bool` such as `providerHasOverhead` on the shape. It carries no quantity, nothing ties it to the backend, and a
  boolean cannot be told apart from a default.
- A second, no-overhead partition kernel used only by the Bare route. It would duplicate the fit, minimum, and identity
  logic that the declaration and the derivation must share, and the two kernels could drift. One kernel over a typed
  overhead cannot.
- Keeping `withActionResourceSlice` for the Bare route. It is the project-supplied-budget shape the earlier section
  rejects: any caller could name any budget, and a slice proved nothing about a partition.
- Putting the backend check in the plan-free `clusterBudgetPlan`. That function is the declaration-side derivation and
  has no provider; the refusal belongs where the provider key is in hand, in the execution chain, which is the only
  place a slice is minted.

What this does not decide: the live confirmation that the Bare cluster still reaches readiness with the declared
shape (one control-plane workload of 1 CPU, 1 GiB, and 1 GiB, with the same minimum), which needs a host that can run a
live kind control plane.

## The host durable root is the frame's project root, checked against the configuration's claim

Two spellings of the host durable root existed in the demo. The canonical project root a plan admits (core resolves it from
the configuration's own source root, anchored at the config's directory and canonicalised) fed `ensureProfileDataPath` and the
plan's share and provider descriptions; the exact-plan projection computed `scopeHostDurableRoot` from the configuration's raw
source root, which may be relative or unresolved. Reverse callbacks hold no canonical root at all and read the process working
directory. Nothing proved the three named one directory.

The decision is that the authority for a filesystem effect is the project root of the frame that performs it: the canonical
root for a forward step, the working directory for a reverse callback. The projection's `scopeHostDurableRoot` is the
configuration's claim about that directory. `requireHostDurableRoot` canonicalises both, refuses before any directory is
created when they differ, and on agreement creates and returns the frame root's own durable path. The plan's descriptions
already built the share from the canonical root, so an agreeing frame produces byte-identical descriptions and admission is
unchanged.

Rejected alternatives:

- Making `scopeHostDurableRoot` the path an effect uses. It is a spelling of an unresolved string, so a relative source root
  would create a directory relative to wherever the process happens to run, and the plan's share description (built from the
  canonical root) would disagree with the share that was created.
- Making the process working directory the authority everywhere. The working directory is ambient state, not an admitted
  fact; it is the weakest of the three and is used only where no admitted root exists, and there it is checked.
- Dropping the check because the lanes the suite builds coincide. A frame started from a directory other than its
  configuration's project root would otherwise create and share a durable root the plan does not describe, and the refusal costs
  one path comparison.
- A core change that hands a canonical root to reverse callbacks. The callbacks' signature is a sealed boundary and widening it
  for one demo check adds a root witness to every project's teardown for no gain over comparing the working directory.

## A leaf is sized by the request the partition admitted for it, not by a nested partition

The delivered service and daemon `<project>.dhall` carried the parent's whole resource envelope. The execution-bound budget
chain holds one slice, the cluster's, and the workload set whose requests it proved fit; a leaf below it is not a partition
slice. Two designs could size a leaf: a nested partition of the cluster slice with one slice per service resource, or the
leaf's own request taken from the workload set the partition already admitted.

The decision is the request. The partition's fit check proves that the replicas' requests sum to no more than the cluster
slice, so a replica's request is a bound the plan has already proven for that leaf. The shape builds its web workload from three
per-replica constants and the web leaf carries a `Resources` built from the same three, so the two cannot disagree and the leaf
projection stays total, because the quantity is not a function of the parent's envelope. The accelerator daemon is not a
workload the shape declares, so no request was admitted for it; the only partition-derived bound that contains it is the slice of
the cluster it dials, and its leaf carries that slice, derived from the same pure `clusterBudgetPlan` the declaration uses. The
sizing lives in `projectLeafConfigFromContext`, which is `projectConfigFromContext` with `resources` replaced, so the VM and
container frames, which are not leaves, keep the parent's whole envelope and no frame is narrowed twice. The leaf file is not
authority either way: `service run` takes its authority only from the narrowed role wire.

Rejected alternatives:

- A nested partition of the cluster slice. It needs a per-service planned resource and a second partition kernel layered on
  `withBudgetPartition`, for a field no consumer reads, and a second kernel is exactly the duplicated fit and identity logic
  the single-kernel decision above rejects.
- Declaring the accelerator daemon as a third workload in the shape. The shape depends on the substrate and the frame's
  context (the daemon's placement), so the declaration authored on the host and the derivation run in the container could
  disagree, and the workload-set identity every chart declaration carries would change on every lane for a bound no consumer
  enforces.
- Giving the daemon the web replica's request. It would be a quantity no plan admitted, presented as if one had.
- Leaving the parent's envelope in the leaf. A leaf configuration that says it may use the whole host budget misstates the
  plan, and a later consumer that reads `cfgResourceEnvelope` from a leaf would size against the wrong number.

## A project mints a plan-indexed probe through the kind-checked kernel mint, and only polling returns the witness

The earlier note on the image push claimed the probe mint was an obstacle: `withBackendProbe` is internal and has no production
caller. The mint is already kind-checked, twice. Its `BackendProbeKey` is a GADT fixing the resource family and the readiness
type (a Docker-daemon probe cannot be built for a registry resource, and a registry probe cannot yield a Docker readiness), and
the `PlannedResource` it takes fixes scope, plan, and resource identity. What the project supplies is only the observation
function and the versions it reports, and the project never receives a `Ready`, because only the polling transition
(`awaitPlanReady`) returns one. So the decision is to re-export the same mint, specialized to `HostConfig`, as `withPlanProbe`
and to keep the kernel module and its compile-fail import hidden.

The registry needs no new plan declaration: the demo plan already contains the `deploy-registry` node, and `push-image` follows
it in the same plan prefix, so `withNodeResourceOfKind` resolves the registry as a planned resource of the push's own
execution. The probe is not registered through `planDependencyProbe`, because that registers against a `Managed` handle with
generation and observation versions, and no demo-reachable path acquires the registry as a managed resource. The demo reports
the first generation because it tracks none; the resulting `Ready` is a polling witness bound to the plan and resource that the
blob route requires, and it is not a precondition-set member. The Docker daemon is a different shape of gap: the plan has no
`core:ensure-docker` node at all, because the in-VM install is a step inside the one bootstrap. Declaring one splits that
transaction and changes the plan digest every VM-backed chain admits, so it is its own sprint.

Rejected alternatives:

- A new exported factory that supplies fixed versions itself. It would let core stamp a generation it never observed, and a
  `Ready` carrying invented versions can match a managed handle whose generation happens to be one.
- Exporting the kernel module. It would give every project the `Probe` constructor and the unchecked observer, where the
  specialized mint gives only the key- and resource-checked construction.
- Gating the push on the existing `ObservedReady` plus a runtime check that the endpoint belongs to the plan. A check on a value
  that proves nothing about the plan is the shape the witness exists to replace.
- Declaring a placeholder `core:ensure-docker` node that does nothing, to obtain a Docker resource for the build. A node that
  owns no install is a plan claim the executed steps do not make.

## The assertion phase observes the registry at the declared exposure target, because it holds no execution to resolve one

The registry persistence proof was asked to pull the pushed image "through the resolved registry exposure". A
`ResolvedExposure` is the result of one execution's relay inspection (`withDemoResolvedExposure` over a `StepExecution`), and the
harness opens assertions with an `AssertionPhase` and a `VariantId` only: no execution, no plan, and no way for the assertion
to run the backend's inspection. Handing the assertion a resolved exposure would need the harness to carry one out of the forward
interpreter, which is a transferred capability with a lifetime the assertion outlives (the exposure is revalidated per call
precisely because a relay can change), or would need the assertion to mint one itself.

The decision is that the assertion does neither. It observes the registry at the target the plan's registry exposure intent
declares: the semantic intent is rendered into the cluster config with the control-plane node and `registryNodePort`, and the
assertion's manifest and tag URLs are built from that same node and constant, with a test that the rendered intent and the dialled
authority are the same. The by-digest manifest request and the tag list on that authority are the registry protocol's pull, taken
before and after the restart, so what the assertion proves (the registry the plan names keeps the digest it was pushed with, and
holds exactly one tag) does not depend on the relay.

Rejected alternatives:

- Carrying the push step's resolved exposure to the assertion through the generated config or a file under the durable root. It is
  an unauthenticated side channel for a runtime fact that expires, and a stale authority would make the assertion observe a
  registry it was not asked about.
- A harness-to-assertion exposure handle minted by core. It widens the harness boundary for one case and adds a long-lived
  capability to a phase that is meant to hold only observations.
- Replacing the manifest request with `docker pull`. The frame's Docker daemon cannot resolve the node authority, so it would
  pull through a relay the assertion did not choose, which is the unobserved thing the proof exists to avoid.

## A service role's resource and effect backends are built from the decoded role, because acquisition and serving share state

The demo's service backends are static values: `serviceAcquireResource` sees only a resource name, the role's ports are visible
only to the handler, and `ServiceBackend` is a second static value. A project that wants the listeners the role declares to be the
sockets its applications serve on needs two things no static pair can give: the decoded fields at acquisition, and one value both
the acquire callback and `backendServe` can see. A global `IORef` behind `unsafePerformIO` would supply the second and is an
ambient singleton two roles in one process would share.

The decision is a backend builder: given the decoded `RoleParams`, one `IO` action returns the resource backend and the effect
backend together, run once when the role starts. The existing static form is the builder that ignores its argument, so no current
definition changes. The program stays pure data built from the same params, so the effect-row and authorization guarantees do not
move; the builder only closes the gap between "which ports" and "which sockets". The accelerator role then becomes what it does:
a `call` over an acquired ingress peer and a `work` over an acquired worker, with the readiness path, shutdown path, and substrate
in its role fields instead of the process environment and `detect`. That is a separate sprint because it changes the role wire,
and therefore the signed specification digest.

The durable-root half needed no core change. The web application owned a literal that equals the engine's own root for the `web`
service (the pod's `HOSTBOOTSTRAP_SERVICE_DURABLE_ROOT` joined with the service name), so the handler now mints the marker path
through `withServiceDurableRoot` and `serviceDurablePath`, and a core-executed `writeDurable` creates the root.

Rejected alternatives:

- A role-fields argument added to each of `serviceAcquireResource`, `serviceProbeResource`, and `serviceReleaseResource`. It gives
  the fields but not the shared state, and the sockets would still need a global.
- A socket type in core. Core has no `network` dependency and must not gain one; the payload family is the project's, and the
  builder keeps socket values entirely inside the project's closures.
- A core-provided test mint for `ServiceDurableRoot`. It would be a public constructor of the value the engine alone is meant to
  mint. The web application takes a plain marker path instead, so a test needs no root at all.
- Keeping `serve` for the accelerator role and declaring `network-listen` it does not use. The declared row is the role's
  ceiling, so a role that never listens should not be signed as one that does.

## The provider wall reservation belongs on the wall, not the partition, and a WSL wall settles inside a provider start

`withProviderWallReservation` takes a `BudgetPartition` and `prepareProviderWallCall` ignores it. The demo's provider step
cannot produce one: a partition needs the cluster's planned resource, and a node may name only its own resource and its plan
prefix's, so the provider (which precedes the cluster) holds none. The reservation's job is to bind a wall call to the exact plan,
provider operation, and journal gate; the workload fit the partition proves is the cluster step's concern, and the wall spec
already carries the validated budget the wall applies. So the decision is to drop the partition (and the two indices that name it)
from the reservation and to mint it from a step execution's plan digest and `PreparedGate`, the facts an execution already carries
for the execution-bound budget chain.

The second decision concerns where a WSL wall is applied. The typed settlement path consumes a `PreparedProviderStart`, and the
Colima backend applies its wall inside its start so the wall cannot be settled apart from the VM it cordons. The WSL wall is
global to the shared utility VM, so it deserves the same coupling: it is applied by `applyGlobalWall` inside a WSL prepared
provider start, and its `WslGlobalWallLease` is what release consumes. Today the WSL provider-up path is a list of host effects
whose wall callbacks the demo supplies with only the `.wslconfig` body, which is why no plan, gate, or partition could ever reach it.

Rejected alternatives:

- Moving the wall call from the demo's callbacks into core's effect interpreter. It removes the demo's direct calls but not the
  gap: the wall would still be applied without a reservation, a gate, or a lease, and the typed chain would still have no
  production caller.
- Minting a partition for the provider step by letting it name the cluster. A node acting on a resource later in the plan is acting
  on a precondition the plan never ordered, which is exactly what the prefix rule refuses.
- Wrapping `applyGlobalWall` in a standalone adapter that returns a permit with no provider start. The permit's authority is the
  prepared start's gate and preconditions; a permit minted apart from one would be an observation presented as settlement.
- Implementing the adapter without a production caller. The provider-builder rule is that an exported builder expresses an
  operation the lifecycle actually selects, so the adapter lands with the demo's adoption, not before it.

## A builder-form service declares its role plan draft beside the builder, because signing runs no IO

The decision above makes the backends a function of the decoded role. Two consumers read a definition, and they differ in what
they may do. The runtime (`withDecodedServiceProgram`) has `IO` and a decoded role, so it can run the builder. Signing
(`withSelectedServiceProgram`) is pure and runs before any role exists on the target frame: it renders the role wire and reads
exactly one more fact, the role plan draft digest the activation measures. If that digest could be read only by running the builder,
signing would allocate sockets and workers in the signing frame, or the builder would have to be total and effect-free, which is the
property it exists to drop.

The decision is that a builder-form definition declares its `RolePlanDraft` as plain data beside the builder
(`serviceProgramBuilderDefinition`), selection hands its callback that draft and nothing the builder would produce, and the runtime
refuses a built backend whose own draft digest differs from the declared one (and a builder that throws) before the lifecycle
starts. The static form is the builder that ignores its argument and takes its draft from its backend, so no existing definition
changes meaning. The callback of `withSelectedServiceProgram` loses the backend and program arguments; no production caller used
them, and the demo's signing path reads only the draft.

Rejected alternatives:

- Keeping the backend and program in the selection callback by having selection refuse builder-form definitions. The demo's two roles
  would then be unsignable, because they are the builder-form definitions the sprint exists for.
- Running the builder at signing time. It binds sockets and builds a worker in a frame that serves nothing, and it makes the
  measured draft depend on an effect.
- Taking the draft from the built backend only. The activation measures the draft before the role runs, so a draft that exists only
  after the builder ran cannot be the one that was measured; the comparison makes the declared draft the authority and the built one
  a checked copy.
- A second constructor for the draft that the builder cannot contradict (a builder returning callbacks without a draft). It would
  change the public `ServiceResourceBackend` record every existing definition and test builds, for a check the digest comparison
  already gives.

## A listener application is served on the engine's acquired socket over a hub the builder allocates

With the builder, the web role's acquire step binds the two declared listeners and `backendServe` serves on them. The two listener
applications share one accelerator hub (the public application's accelerator route and the daemon ingress dispatch through it), and
the role's program is pure data built from its params, so it cannot allocate the hub. The decision is that the builder allocates the
hub beside the socket table and `backendServe` supplies it, which makes the payload family's `ListenApp` the function
`AcceleratorHub -> Socket -> IO ()`. The program names applications, the engine names sockets, and the backend joins them by
resource name; an application that names a port, or a socket the engine did not acquire, is not expressible.

Rejected alternatives:

- A global `IORef` hub behind `unsafePerformIO`, which two roles in one process (the test suite runs several) would share.
- Creating the hub inside the public application and handing it to the ingress application through a second resource. It makes one
  listener application depend on the other's initialization order, which the linked-lifetime rule exists to avoid.
- A `Socket`-only `ListenApp` with the hub built per application. The two applications would hold different hubs, and the daemon
  would register with one while requests were dispatched through the other.
- Releasing by dropping the sockets with the process. Release is the engine's idempotent reprobe-and-release operation after a lost
  acknowledgement, so it must close what it holds and report an absent socket as released.

## The accelerator role is a worker warm-up and an ingress session, and its launch facts are closed over by the registry

The accelerator role does not bind; it dials the web service's ingress and runs its own worker process. It is therefore declared as
what it does: a `work` over an acquired worker (one warm-up addition, so a worker that cannot run fails the role before the daemon
advertises a connection) and a `call` over an acquired ingress peer (the daemon client session, which returns when the shutdown file
appears). Its row is `network-connect` and `process`, it requests no listener, and the declared row is the ceiling the activation
signs, so it no longer claims a listen it never used. The wire gains fields, so the signed specification digest changes.

Everything the role used to read from the environment and from `detect` moves into its role fields: the source root, the substrate
and architecture, the readiness file, the optional shutdown file, and the ingress endpoint. Four of these are facts the
configuration does not hold (the substrate, the readiness and shutdown paths of a host launch, and the host's resolved ingress port),
and a role projection is a pure function of the configuration. The decision is that the deploy step that knows them states them in
an `AcceleratorLaunch`, and the registry is built for that launch (`demoServicesFor`); the projection closes over it. Every codec,
digest, and role plan draft is independent of the launch (only values differ), so the runtime registry and the signing registry
finalize to one specification digest. `demoServices` is the registry with no launch, and selecting the accelerator through it is a
refusal, so a wire with invented facts cannot be signed.

Rejected alternatives:

- Adding the facts to the project configuration. It changes the schema of every frame's configuration, and a host launch's ports and
  paths do not exist when the configuration is authored.
- Leaving the process environment as the carrier, with the role fields only naming the variables. The wire would then not describe
  the role, and the signed digest would not cover the paths the role uses.
- A default launch in `demoServices`. A default readiness path and substrate would be quantities no deploy step stated, presented
  as if one had.
- Making the warm-up part of the ingress session. A worker that fails to start would then surface as a reconnect loop and a missing
  readiness marker, not as a failed role, and the program would declare `process` for a step it never ordered.

## The in-VM Docker daemon is a planned resource whose install is a node and whose Ready the build consumes

The demo's VM bootstrap was one transaction: stage, build the binary, install Docker, wait, build the image. The plan had no
`core:ensure-docker` node, so the image build could hold only an `ObservedReady`, which proves nothing about the plan. The decision
is to cut the transaction at the two seams that are separate resources: the Docker install and daemon wait become an `ensureStep
"docker"` node, and the image build and verification become a `buildImageStep` node. The build node resolves the Docker resource of
its own plan prefix, mints a `DockerDaemonProbe` over the same `docker info` observation the wait used, and passes the `Ready` that
only polling returns to `buildProjectImage`. Each node re-derives what it needs from its own execution and the host (the
provider, the VM observation, the registry credential, the verification keys), because a plan node holds nothing the previous node
computed; the cost is one more VM observation per node, the same re-observation each frame already makes.

The install node also waits for the daemon, so a failed install fails its own node and the build node starts only after the plan
has recorded the install. The Direct lane has no provider VM and its host Docker is the project's tool, not a planned resource, so
it declares no Docker resource and its image build takes no `Ready`; that is stated, not hidden, and the `DockerDaemon` observation
tag is deleted with its only consumer.

Rejected alternatives:

- A placeholder `core:ensure-docker` node that does nothing, to obtain a resource for the build (already rejected for the registry
  half): a node that owns no install is a plan claim the executed steps do not make.
- Threading the first node's `ObservedReady` or its `HostConfig` to the next through a file or a shared reference. It is the
  unauthenticated side channel the carried-resource design exists to replace, and it would make the second node's inputs depend on
  the first having run in the same process.
- Keeping the build in the bootstrap node and adding the Docker node as a pure declaration. The build would still run behind an
  observation, not behind the plan's `Ready`.
- Probing generation from the daemon's start time in this sprint. A generation the demo does not register against a managed handle
  is the first generation (as the registry's is); reporting a real one is the managed-acquisition work recorded where it is owed.

## The in-VM daemon is not a precondition-set member

A linear plan gives every node an edge to each resource declared before it, so declaring the daemon as a resource gave the
durable share and the cluster an edge to it. Neither preparation holds a daemon handle or probe, and the first live run
after the declaration refused at the share. The cluster prepares inside a container the daemon itself hosts, where the
daemon's service cannot be read. The daemon stays a planned resource for its own record and for the image build's `Ready`;
it contributes no precondition edge.

Rejected alternatives:

- Carrying a daemon dependency package across both frames. It is a new package family whose probe the receiving frame
  cannot service from the daemon's service state.
- Sealing the edge in the share only, by handing it the daemon handle. The cluster would still refuse, and the share does
  not use the daemon.
- Ordering the daemon node after the share. The cluster's edge remains, and the image build that needs the daemon precedes
  the frame descent.

## A registry generation is the Deployment's own, and a managed record needs its end before a node carries it

The registry Deployment's `metadata.generation` is the generation a probe reports, and the version it reports is the one on the
managed record it is held against, because the Deployment has no observation count of its own. A consumer that owns no resource
cannot run a dependency snapshot, so `awaitManagedPlanReady` applies the snapshot's version check at the readiness transition.
Only `(NotFound)` from the API server reads as absence; a missing tool must not.

The demo does not yet carry a managed registry record. A handle reaches a later node only through a persisted settlement, and an
owned row with no release would outlive the destroyed cluster and then refuse the next `project up` as a conflicting settlement.

Rejected alternatives:

- Carrying the handle in demo memory beside the plan carrier. It is a second, unchecked route for managed authority.
- Carrying the row as already released. It records a release that did not happen in order to get a handle.
- Reporting the first generation against a handle. It is the constant the sprint exists to remove.


## A hosted resource's generation is the instant its incarnation began

A stable resource record replaces a released member only at a strictly newer generation, so a generation a host restarts
or a cluster resets cannot be recorded twice. The registry Deployment's `metadata.generation` restarts at 1 when a
destroyed cluster is recreated, and the Docker daemon has no revision counter at all. Both therefore order by when the
observed incarnation began: the daemon's generation is the start instant of its service, and the registry's is its
creation instant, scaled to leave room for `metadata.generation`, which keeps a respecified Deployment a different
generation. A host clock that moves backwards yields a generation that does not advance, which the record refuses.
Starts or creations within one second share a generation; that is the resolution both sources give.

Rejected alternatives:

- A counter kept in the record. It counts acquisitions, not incarnations, so a daemon that restarted between two probes
  would still report the generation the handle holds.
- The Deployment's `metadata.uid` or the unit's invocation identifier. Both identify an incarnation and neither orders
  two, so the released-successor check would have to accept any difference.
- Relaxing the successor check to any changed generation. It would let a stale record overwrite a newer one.

## A recreated resource reacquires its released record at its stable generation

A cluster's record generation is a projection of its plan-owned identity, fixed before the cluster exists, and a
provider, its share and its guest alias report one generation for every incarnation. A resource destroyed and recreated
under one plan therefore carries the generation its released record holds. The strictly-newer rule then refused every
`project up` that followed a release, which a live Harness restart showed for the cluster and a live Production sequence
showed for the provider. A released record is now replaced by an owned one with the same coordinate, generation,
operation and adapter, for the cluster's adapter and for the provider, share and guest-alias operations that core's own
descriptors name. Every other resource still requires a newer generation, and an owned record is never replaced this
way. Because the new record can equal the earlier incarnation byte for byte, the
reacquisition first deletes any recovered release kept for that member; otherwise recovery would read the old release as
the new resource's.

The generation is the consumer's to name, and the prepared gate's fence is not it. The fence belongs to the plan and
rotates whenever a later lifecycle command fences the permits of a session of that plan that is still open, which the
next `project down` does. The demo observed its provider, share and guest alias at that fence, so the first `project up`
after a `project down` expected the retained VM's owner claim at generation 2 while the VM carried generation 1, and
refused it as under another claim; a live linux-cpu sequence showed it. The demo now names one generation for the
provider family, the one its existing records hold, and reads the fence nowhere in the module that observes them.

Rejected alternatives:

- Ordering clusters by the creation instant of the control-plane container, as the registry and daemon are ordered. The
  generation is prepared before the container exists.
- A release count carried in the generation. The preparing frame does not read the root store.
- Admitting an equal generation for every adapter. A registry's and an ordinary resource's generations order, and an
  equal one there would be a stale record.
- Selecting the provider and share by adapter name. Those names belong to the consumer.
- Admitting the successor over an owned record whose object is gone. Absence observed at acquisition is not the durable
  release the replacement rests on.
- Rewriting the instance's owner claim when the fence advances. The claim would follow the value it is checked
  against, and could no longer refuse an instance that belongs to another incarnation.
- Making a caller-chosen provider generation unrepresentable in core, by taking it from the descriptor. It changes the
  observation entry that every consumer and every covered phase calls. The core still accepts the generation a consumer
  passes, so a consumer that passes a rotating value reproduces the refusal; the demo's own source case holds its call
  sites to the one named generation.

## The root records the release of what its own reverse deletes

A successful `destroy` deleted the provider and left its provider, share and alias records `owned`, so the next
`project up` refused them. The root's local reverse now publishes the release of each record the node's operation and
its projected operations name, before it records the outcome, when the action deletes: `DeleteFrame`, `DeleteCluster`
or `ReleaseResource`. A stop or a retention leaves the record owned. A preserved step runs no reverse and keeps its
record; a daemon that went with its provider is succeeded by its later start.

## The installed root config records its project root

`project init` without `--source-root` let the assembler write `.`, and the next `project up` refused it: lifecycle
admission compares the recorded root with the canonical project root, and the demo derives its durable and provider
share paths from the recorded value. So the root `project init`, writing the executable-sibling config, records that
config's project root. Any other output, and an explicit `--source-root`, reach the assembler unchanged.

Rejected alternatives:

- Accepting a relative root at admission. The plan would derive host paths relative to the invoking directory.
- Resolving the root inside the assembler. The assembly is restricted to declared inputs and cannot read it.
- Requiring `--source-root` in the documented sequence. The default would still write a config no lifecycle verb
  admits.

## What the registry record, the daemon record, and the WSL wall still need

The WSL wall is decided and not implemented; the registry and daemon releases are decided in the sections below.

The recovered teardown releases a record only through a named adapter, and refuses an unknown one, so no node may carry
an owned record before every reverse dispatcher can settle it. A daemon restarted between two `project up` runs replaces
its own owned record: same plan, frame, resource and daemon adapter, with a strictly newer start. That successor is
admitted for the daemon adapter alone.

A WSL wall release in another process does not store or rebuild the lease value. It reconstructs the wall request from
the plan digest, the provider resource and the fence retained in the provider's ownership record, and runs inside the
recovered provider delete or stop, where `restoreGlobalWall` checks that request against the wall's durable record. The
wall spec needs no cluster resource: `withExecutionValidatedBudget`, `withExecutionProviderBudgetCapability` and
`admitProviderBudget` derive it from the provider's own execution.

A repeated `project up` re-acquires by rendering the record already held, so the registry and daemon acquisitions
carry the first record version instead of the invocation's journal version. No prior-commit proof is stored or
reconstructed. The restart successor is further bound to the `core:ensure-docker` resource and an unchanged operation.

Rejected alternatives:

- Admitting any strictly newer owned successor. A respecified registry or a replaced cluster would then overwrite the
  record of an object that nothing released.
- Recording the registry as released without removing it, on the ground that the cluster delete follows. If that delete
  fails, the record says released while the Deployment still runs with a generation that can never advance.
- A release that treats an unknown adapter as already released. It turns every future owned record into a silent leak.
- A separate `project destroy` step that restores the wall from the `.wslconfig` body. Nothing would tie it to the
  provider the wall cordons.
- Persisting the `WslGlobalWallLease` in a file. A lease read back from disk is data that any writer of the file can mint.

One acquisition is not covered by the WSL decisions above. The `project destroy` descent re-applies the wall after
`project down` released it, from a reverse effect that receives no execution or journal gate, so it has nothing to reserve
with and no record to resume. The adapter's caller cannot adopt the reservation until the recovered teardown has a way to
make one. This is open.

## A hosted registry's record is released only on proof of removal, read from the snapshot

A recovered teardown holds the persisted plan snapshot and no live plan, so the release of the registry record names its
target from the cluster object the snapshot retains for `project:deploy-registry`. The live child reverse reads the same
bytes through the same reader, so the two paths cannot name different objects.

The release holds the hosting cluster's protected-store lock, refuses a cleanup generation older than the one the cluster
has admitted, and deletes the Deployment with the cluster's own kubeconfig. The release is recorded only when that delete
succeeds, or when the container runtime lists no node of the cluster. In the live reverse a removal that cannot be proven
reports the node retained: the record stays owned and the reverse goes on to the cluster, which is what it did before. A
recovered batch has no retained outcome, so there the same failure stops the batch; it refused every registry record
before. The migration, root and harness-root dispatchers get no registry adapter: the registry lives in a cluster that a
child frame holds.

Rejected alternatives:

- Treating a missing kubeconfig as absence. Lost state does not remove a running cluster's objects.
- Failing the live reverse on an unproven removal. It would stop a destroy that completes today.
- Widening the cluster cleanup fence admission to the registry operation. The registry only reads the fence.
- A release callback supplied by the project. The recovered dispatcher runs no project code.

## A registry release reads the cluster state of the frame that runs it

A VM chain's cluster state has two names: the provider guest's, where the root reads the declared object, and the
project container's, where the forward writes and the reverse runs. The retained declaration holds the first. The
release therefore keeps the declared directory wherever it exists, and otherwise uses the executing frame's state
directory for the same cluster name, derived from the retained root, profile and project as the cluster's release
derives it. The declaration, the plan digest, the lift and the records are unchanged, so a deployment recorded before
this rule is released under it. The delete, no-node and superseded-cleanup checks are unchanged and now read the
cluster's own store.

Rejected alternatives:

- Declaring the container's path. The root reads the declaration in the guest, where that path does not exist, and the
  plan digest of every recorded deployment would change.
- Mounting the guest's path into the container as well. It changes the child lift, and a plan recorded under the earlier
  lift would not gain the mount from its retained snapshot.
- Always deriving the directory from the plan. A declared cluster need not be the frame's own, and the Direct chain's
  nvkind cluster is not at the path the Kind derivation names.

## A provider guest reads a cluster object through the cluster's own node

The root reads a declared object by shipping the request to the provider guest that holds the cluster. The kube tools
are baked into the project image and a fresh guest has only the container engine, so a query that needs the guest's
`kubectl` can never answer. The guest therefore runs it in the cluster's control-plane node, which carries a `kubectl`
of the cluster's own version and its administrator kubeconfig. The cluster's state directory is still required to
hold that cluster's kubeconfig, the request is unchanged, and a frame that has `kubectl` uses it as before.

Rejected alternatives:

- Installing `kubectl` during the guest bootstrap. It adds a downloaded tool and a version pin that can drift from the
  cluster, to read a few fields the cluster's own node already reports.
- Running the query in the project container. The observation would need a second lift and a second state path to read
  what the node answers directly.

## A workload with no managed record is observed by its declared object alone

The root reads each declared cluster object a granted node depends on. The cluster and the registry acquire managed
records, so the root also requires each record to be current around the query. The object store and the chart workload
acquire none: their steps apply the workload and carry no settlement. Requiring a record of them refused every grant
that depends on one, on every VM chain. The root therefore asks the cluster for the declared object and refuses when it
is not reported. A record requirement returns for a workload when its node acquires a record.

Rejected alternatives:

- Giving both workloads managed records now. Each needs an acquisition adapter, a release in both child reverse paths
  and a Production migration admission, which is new ownership design and not a repair of the observation.
- Dropping the observation for them. A missing store or chart behind a guest frame would then grant.

## The Direct registry's object is declared where its container sees it, and the root does not read it

The Direct chain's cluster is made from inside the direct project container, so its ownership state and kubeconfig are
named by the container's path. The reverses that release the registry record run there, so that is the path the plan
retains. The root cannot name it, and a Direct provider's plan has no guest route, so the root reads declared objects of
its own frame only on such a plan. Nothing was read there before, and plans without a Direct provider are read as before.

Rejected alternatives:

- Declaring the host's path. The container does not have it, so the release could not delete the Deployment.
- A second declaration kind that the root never reads. It would change the canonical snapshot grammar to restate what the
  admitted Direct provider already says.
- Skipping any declared object the root fails to read. A missing object behind a guest frame would then grant.

## A hosted record is released with the cluster that hosts it

The registry Deployment lives in the cluster, so deleting the cluster removes it. The two child reverse paths reach that
fact differently. A recovered batch releases members in record-key order within a frame, and `core:` keys sort before
`project:` keys, so the cluster is deleted before the registry's release runs: its Deployment delete fails and the
container runtime then lists no node of the cluster, which is the existing proof of removal. No new rule is needed there.
The live reverse follows the plan's dependency order and reaches the registry first. When that removal is unproven the
node is reported retained, so the root, on the authenticated release of `core:deploy-kind` in a frame, also releases the
owned records of the operations that retain a cluster object in that frame. The hosted set comes from the persisted plan
snapshot and no child supplies it. The hosted records are written before the cluster's own record, and a retry skips
those already released.

Rejected alternatives:

- Settling the registry node's record from the cluster node's child observation. A second transition on another node's
  settlement would widen what the root accepts from a child.
- Reordering the teardown forest so a hosted resource is released after its host. Charts must be removed while their
  cluster answers, so the order is right for every other hosted object.
- Carrying the release in the recovered batch too. The batch's own registry member would then name a predecessor that
  no longer exists.
- Admitting a newer owned successor for a stuck registry record. It would overwrite the record of an object that nothing
  released.

## The Docker daemon's record has no release

`ensure-docker` preserves on reverse, and a preserved step's own resource is no member of the recovered record set: the
persisted snapshot enumerates members for reverse-managed operations only. The record still lives under the plan's
record prefix, which the verifier of the complete set reads whole, so that verifier passes over it: the daemon's
coordinate, under the daemon adapter, owned by a step the snapshot preserves. Without that, one acquired daemon made
abandoned Harness recovery and the migration freeze refuse the set. With it, no release dispatcher, migration admission
or reverse forest meets the daemon's record, so it needs no release and none is written. The record ends by
supersession alone: a later `project up` over the same plan observes a strictly newer start, which the restart successor
admits. A `down` or `destroy` that fails to stop or delete the machine therefore leaves a record the same start still
satisfies. The record stays owned after the machine is destroyed; it authorizes no effect, because the daemon has no
release and an acquisition succeeds it only at a newer start.

Rejected alternatives:

- Releasing the record before the stop or delete of the machine. A failure then leaves a released record at a start the
  released successor refuses.
- Releasing it as part of a proven machine removal, in every root dispatcher. It adds a writer, an adapter admission and
  a proof for a record that nothing reads after the machine is gone.
- Making the daemon a reverse-managed member. The daemon is not the project's to stop apart from its machine.

## A node's own released record is no grant prerequisite

The root prepares a child's grant against the records of the node's resource dependencies and of the node itself. A
destroy leaves the node's own record released under the same plan, so a root that required it to be unreleased refused
the first `project up` after a `destroy` at the first child node holding such a record. The root now treats the node's
own released record as it treats an absent one. Settlement still admits only an owned successor at a strictly newer
generation, and a released dependency still refuses the grant.

Rejected alternatives:

- Deleting the released record on destroy. The tombstone is what stops an older generation from being recorded again.
- Dropping the node's own identity from the prerequisites altogether. An owned record under that identity is still
  rechecked in the entry that publishes Unknown.

## The demo's cluster package assertion builds its base through public functions

The `withExactPlanOwnedClusterConfig` assertion needs a bound `PlanOwnedCluster`. A consumer test builds one from
public functions only: a temporary project root and protected store, the Production lifecycle brackets,
`withProjectPlan` over the demo's chain, the plan's resource and budget projections, and `withPlanOwnedCluster`. An
earlier record said only the core suite's private fixtures could; that was not checked against the compiler, which
admits the public route. The one gap was the demo's own missing `BudgetCfg` instance.

Rejected alternatives:

- Compiling the demo's modules into the core test suite through `hs-source-dirs`. The library package would then depend
  on a consumer's source, which inverts the ownership boundary between them and breaks a source distribution of the
  library.
- A public fixture library that builds the base. It publishes the constructors the sealed exports keep closed, and no
  consumer needs it.
- An orphan `BudgetCfg` instance in the test. The demo's warning policy refuses the pragma it needs.

## A Done sprint cites a test case as quoted text beside its spec file

`checkValidationCitations` already reads `#### Validation`: a case is cited by the spec file in backticks and the case
name in double quotes, which resolves against the tree. A backticked identifier in a plan document is therefore a claim
that the tree declares the name today, and history is written as prose without backticks.

Rejected alternatives:

- Backticked case names. A case name is a sentence, not a declaration, so the identifier corpus cannot resolve it.
- Exempting every Done sprint from identifier resolution. It is the part of the plan that goes stale.
- An allowlist per retired name. It grows with every rename and records no decision.

## A fresh Up rebinds the lease a terminal Down retained

A settled `project down` keeps the Production mode and leaves the run lease bound, because the `project destroy` that may
continue it verifies that exact mode and lease against the terminal row the Down wrote. A fresh `project up` is the other
successor that row names, so run-lease admission accepts the retained bound lease for Production Up when the intent row is
a version-three Down terminal that recorded that lease's exact version and bytes. The rearm is then the closed lease's: it
deletes the terminal row under the new broker generation, rewrites the lease unbound at that generation and leaves the
project journal open. Down then Up is as ordinary as Destroy then Up. The Up takes the place of the Destroy continuation
and starts a new lineage, so a later `down` or `destroy` continues that one.

The comparison is exact because the row is the only evidence that a bound lease is the Down's. A bound lease with no row,
or with a row that recorded another lease, belongs to an invocation that still owns it, and a frozen or migrated lease
belongs to a migration in progress. Rearming either would rewrite a lease its holder still uses. The bytes compared are the
bytes the Destroy continuation verifies, so the lease an Up may rebind is the lease a Destroy may continue.

The rearm deletes the terminal row before the Up's steps run, as it does for a closed lease. An Up refused after that point
(a changed project configuration is the case the suite drives) leaves the lease unbound at the new generation and no row, so
`project destroy` refuses until a `project up` over the recorded configuration succeeds. That `up` retries through the
retained unbound lease, and the `destroy` after it settles the run.

A crash after the row's deletion and before the lease's rewrite leaves the mode and the broker counter at the new
generation beside the old bound lease and no row. `project up` then refuses on the epoch mismatch and `project destroy`
on the generation mismatch, each leaving the store unchanged, so neither recovers it. The closed lease's rearm has the
same window, and no case drives either crash.

*Absence guard:* `LifecycleSpec` holds that a bound lease with no row, and a bound lease that is not the one a terminal Down
row recorded (moved to another version, or holding other bytes at the recorded version), keep their refusal and leave the
store unchanged, and that Down and Destroy keep that refusal over the lease a terminal Down retained.

Rejected alternatives:

- Admitting every bound lease for Up. An Open run's lease is bound too, and a fresh Up would take it from the invocation
  that holds it.
- Closing the lease at Down. The Destroy continuation verifies the lease the Down retained, and closure belongs to Destroy.
- Refusing with advice to run Destroy first. It deletes the provider VM and its disk to reach a state a settled Down
  already leaves rebindable.
