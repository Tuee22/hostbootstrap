# Composition Methodology: The Chain Is The Project

**Status**: Authoritative source
**Supersedes**: N/A
**Referenced by**: [documents-index](../README.md), [hostbootstrap_core_library](hostbootstrap_core_library.md), [binary_context_config](binary_context_config.md), [library_hierarchy](library_hierarchy.md), [run_models](run_models.md)

> **Purpose**: Define the foundational composition model of `hostbootstrap-core`: project fragments
> produce one opaque validated `StepPlan` authoring graph admitted into the indexed
> `ProjectPlan scope specDigest planId configId cfg`; the exact public Chain consumes that plan's
> forward/topology projections, and its pure reverse projection is derived from the same representation.
> Receipt-bound traversal and prepared resource effects consume that exact plan. The same step
> algebra composes deployment and runtime business logic.

## TL;DR

- **The admitted project plan is the declared forward order.** A project binary contributes additive
  root/config-scoped `[Step]` fragments; `mkStepPlan` validates the authoring graph, and plan admission
  retains its exact non-empty `forward` projection. Validation preserves the exact order or rejects
  empty/duplicate/conflicting plans, including a non-contiguous `A1, B1, A2` return and a post-handoff
  suffix that does not unwind from the deepest participating frame toward the root, before effects. Each
  frame that has a successor declares exactly one descent on its own plan node, so topology is part of
  the same value. The indexed `ProjectPlan scope specDigest planId configId cfg` also derives a
  `TeardownPlan scope planId frame verb` from that admitted plan and its exact `CurrentFrame`: it retains
  stable step identities, operation keys, reverse policies, and callbacks, omits preserved nodes, and
  schedules only the current-frame suffix. The projection is pure and non-authorizing; receipt-bound
  traversal is a separate layer above this projection
  ([development_plan_standards § W](../../DEVELOPMENT_PLAN/development_plan_standards.md)).
  Validation and interpretation share the [generic model's](generic_project_model.md) exhaustive
  post-handoff classification through the retained plan node.
- **The exact Chain is the current-frame foundation of the recursive, fractal interpreter.** `renderChain`
  consumes the admitted plan's complete `forward` projection. The implemented root-Up entry uses the
  root-only Chain path without loading a signing key, or, when its catalog has descendants, becomes the sole
  lifecycle coordinator: it owns one `ProtectedStore`, global lease/snapshot/acquisition, recursive
  `RootedPlanCatalog`, and every frame journal. Children are long-lived storeless `FrameExecutor`s. For each
  node, the root durably prepares exact own/projected keys and signs a bounded response; the child
  exact-compares its locally reconstructed `ExecutionNode`, reifies a gate for the root's own prepare
  compare-and-swap through a hidden allow-listed mint, performs the local effect, and returns an observation for root settlement. Production
  dispatch retains or reconstructs the exact root plan through rendering and persistence; its Cabal-private
  root-Up `LifecycleEntry` alone derives durable authority. Before Chain starts, the coordinator opens every
  catalog child session root-first. Chain's descent continuation selects only the exact catalog edge and
   policy-validating process route whose crossing argv is derived by the sole Lift fold; rooted requests dispatch only to the matching retained session. A nested child
  repeats the immediate-target projection through a keyless link and receives neither catalog nor root
  authority. Terminal reporting stays fail-closed until exact settlement evidence exists. Rooted child
  execution and proof-complete traversal are owned by the
  [recursive-lifecycle-command phase](../../DEVELOPMENT_PLAN/phase-17-recursive-lifecycle-command.md);
  topology or command arguments alone mint no child admission. Descent is always the same shape:
  *provision the frame → build/install the `pb` in it → launch that `pb` as the authenticated lifecycle
  child*. `project up` is the operator-facing verb at the root; a child frame is entered through the fixed
  `--hostbootstrap-lifecycle-child` marker (see [§ The Recursive `project up`
  Interpreter](#the-recursive-project-up-interpreter)).
- **The wire is closed and lower-owned.** The
  [authenticated-handoff phase](../../DEVELOPMENT_PLAN/phase-13-authenticated-handoff-and-child-admission.md)
  owns `RootedLifecycleRequest`/`RootedLifecycleResponse` v1 and the canonical `RecoveryChildPackage`. The
  hidden neutral request and exact nine-/eleven-field response codecs are implemented and exact-source-guarded
  without a semantic/process/durable importer; only neutral Receiver-internal folds serve transport. The
  public facade introduces no new type of its own: it exports the abstract response and its renderer, the
  fixed-domain live-broker signer, and a continuation-passing verifier keyed to the independently installed
  public key; the opaque signed result remains descriptive
  until a rooted session or executor verifies its exact request and response coordinates. Implemented keyless transport carries exact
  singleton request/response bytes through the bounded sealed requester envelope, checks intermediate suffixes
  and root equality, and verifies the returned signature only at the originating typed operation.
  Recovery's rooted binding commits separately to the complete package payload and its child-config field; no
  adapter-only digest is relabelled as configuration. The lower carrier composes no package of its own. The
  recursive phase's catalog alone produces the package, admits its
  complete config/digest, and routes the exact Offer through the keyless relay to its installed root signer; it
  does not add ad hoc tags. Root signatures authenticate the root, while
  requester path/nonces/ordinals provide cooperating-interpreter routing and replay integrity, not malicious
  launching-parent identity. The root opens a frame session with no predecessor; four-field `OpenFrame`
  contains only its nonce and attaches using the sealed external root-nearest-to-leaf requester envelope. That
  envelope uses the same one-to-256-component, 4,096-byte-per-component grammar as the inner post-open path.
  Exact nine-field signed `Opened` binds the digest of the exact `OpenFrame` request it answers and
  discloses the admitted canonical path, the opaque session and stage, and the next ordinal; it contains no
  digest of itself. The root then hashes and durably reads back the complete signed response; that
  derived digest becomes the first predecessor for the next request. Only after that verified response can the
  storeless executor exist.
  Exact eleven-field post-open responses bind the complete request digest, echo path/session/nonce, carry the
  root-selected successor stage/ordinal, and admit only their closed request family. `Prepared` nests
  node/dependencies/operation-gate/projected-gates packages; `FrameComplete` carries the canonical report;
  `ReceiptRecorded` repeats its predecessor digest; rooted `Refused` is post-open only. The root alone signs
  catalog-selected prepared grants and settles observations.
- **`.dhall` is parameters + context + witness, never the shape.** The root `pb` checks the frame its
  sibling `<project>.dhall` describes, and known mismatches fail fast. A nested lifecycle child receives its
  canonical config and plan only through the authenticated Offer; an on-disk config in a child frame is not
  authority. Those fields are descriptive; authenticated installed evidence supplies authority. The chain is a pure function of root parameters, so the shape lives in code and the
  `.dhall` carries only parameters, context, and witnesses.
- **The Step algebra is the reuse unit.** The core ships host-management step kinds (`deploy-vm`,
  `ensure-X`, `copy-source`, `build-pb`, `build-image`, `context-init`, `deploy-kind`, `deploy-chart`,
  `expose-port`, `post-handoff`); the project contributes workload step kinds (`deploy-object-store`,
  `deploy-registry`, `push-image`, accelerator-daemon placement, …) into the *same* `[Step]`. Host and workload steps interleave freely — this is the
  workload-extension seam.
- **The VM producer is exact through Ready.** The demo's one `deploy-vm` adopter selects the closed Incus,
  Lima, or WSL2 strong backend, consumes the interpreter-supplied `StepExecution`, resolves its provider resource by the
  execution's opaque operation key, and derives observation, provision, and Ready gates from the same prepared
  journal fence. Only managed Ready settlement is carried with its reverse identity and registered as a pending
  invocation-local provider dependency package. The package contains commitments and a bounded route rather
  than a managed handle or readiness witness; later lexical recovery freshly re-probes the exact retained
  backend. Registration follows settlement, so every refusal and provisional branch leaves the dependency
  registry unchanged.
- **The Direct producer reserves; it does not deploy a VM.** Its plan-declared provider resource is attached
  to the current metal-frame build node. That node receives its own `StepExecution`, admits the canonical host
  root and configured base-image egress through the Direct backend, and uses the same provision/Ready/carry/
  register sequence before CUDA, image construction, or nvkind work. Its carried operation is `reserved`, so
  later reverse work may terminalize the exact journal reservation but cannot claim a physical stop or delete.
- **A VM share is its own exact node.** `copy-source` follows the VM producer and precedes its descent. The
  node freshly recovers the package-bound Running provider, resolves its plan-owned durable-share resource,
  prepares from a live dependency probe, calls and settles the provider share backend, and keeps the managed
  share lexical through mount/alias work. Its host source is the canonical durable root and its guest target is
  the unchanged provider projection. Incus may attach and activate the share through its owned instance row.
  Lima and WSL2 are two realizations of one closed guest-VM backend, which attaches nothing and re-probes,
  from inside the guest, that the writable share retained by its exact backend is present: Lima's create-time
  mount, or the WSL drvfs path below `/mnt/<drive>` that exposes the Windows project directory. Returning closes the
  continuation; neither execution packages nor the generic carried-resource channel contain the
  provider/share handles. Down projects `RetainResource` for this node, keeping its share and alias
  across provider stop/restart; Destroy projects `ReleaseResource` after the child subtree settles. Every
  reverse node in that parent frame waits for the same child operations, which are executed only once;
  independent parent cleanup can still proceed when a sibling fails after the child has settled.
- **The same algebra expresses deployment and runtime business logic.** As a design invariant, "bring up a
  cluster" and "run an inference/training pipeline" are the same kind of composition over durable external
  stores at different altitudes, both expressed as steps in the one chain. L0 realizes the deployment side
  and the `service run` role runtime; pipeline and topic step primitives are L1's delta (see
  [§ Deploy ≡ Business-Logic Unification](#deploy--business-logic-unification)).
- **Fractal bootstrap.** The Python bootstrapper is the **metal-frame instance** of the descent pattern,
  and the descent reaches the container `pb` running the `deploy-kind`/`deploy-object-store`/
  `deploy-registry`/`push-image`/`deploy-chart`/`expose-port` and daemon-placement steps. See
  [§ Fractal Bootstrap](#fractal-bootstrap).

## Current Status

These gaps between the tree and the contract this page states are open:

- The failed-Up authority module still exports an uncalled retry producer, its root-local producer does not
  yet refuse a frame other than the catalog root's, and its report check counts `descent/<child>` settlement
  rows as operations, so a failed frame whose deeper descent failed refuses its own cleanup. The
  [recursive-lifecycle-command phase](../../DEVELOPMENT_PLAN/phase-17-recursive-lifecycle-command.md) owes
  all three.
- The role runner forces callback results only to weak head normal form and reports an asynchronous
  exception during Serve as a serve failure rather than `ServeShutdown`. The
  [composition-and-network-algebra phase](../../DEVELOPMENT_PLAN/phase-21-composition-and-network-algebra.md)
  owes normal-form forcing and that classification.

## The Step And The Chain

The foundational unit is a composable **step**: an action a binary runs and reports inside one execution
frame. Project fragments declare lists; validation makes one opaque authoring graph, and admission turns
it into the exact public interpreter input. `addSteps` appends a fragment that builds a step list from the canonical project
root and the scope-indexed configuration; `mkStepPlan` validates a step list into one opaque `StepPlan` or a `StepPlanError`;
and `forward` is the non-empty projection of planned steps that one `ProjectPlan` exposes. Their exact signatures live in
[`HostBootstrap.CLI`](../../core/hostbootstrap-core/src/HostBootstrap/CLI.hs),
[`HostBootstrap.Step`](../../core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Step.hs) and
[`HostBootstrap.ProjectPlan`](../../core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/ProjectPlan.hs).

Each constructor starts both implementation and reverse-adapter revisions at one. Attaching a reverse
effect with `reversedBy` preserves the declared reverse-adapter revision; `reversedByAt` selects its
explicit replacement. Reordering an independent revision declaration and callback attachment therefore
keeps the same revision.

Named core steps (`ensure` and `post-handoff`) use the same non-empty ASCII token grammar as project
identities: letters, digits, `-`, `_`, and `.`. `mkStepPlan` refuses an invalid name with
`InvalidCoreStepName` before checking projected operations, so a name cannot introduce another `/`
segment or `:` namespace into the operation key.

An action receives `StepExecution scope planId`; its nominal indices bind plan-aware resource APIs.
The prepared gate it exposes is unindexed. `acknowledgeOutcome` compares the gate's plan and session
with the live lifecycle session at runtime, returning `SessionPreparedGateMismatch` on a mismatch,
before checking its fence, journal version, and durable record.

Validation permits at most one declared reverse effect and none on a preserved node. A project-managed
node with no callback records `TeardownForeignRetained`; a core-managed node may use its core adapter.
Those rules also permit the direct-host provider step that acquires no VM to release.

`withProviderGuestAliasProjection` requires the durable-share node to depend on its provider.
`withPlannedStepGuestAliasProjection` also restricts both resources to the node's own resource or its
ordered dependency prefix, with the provider before the share. These checks precede the
alias-declaration check.

Two admissions under the same profile, canonical root, validated configuration and draft stream produce
identical canonical snapshot bytes across fresh local plan identities. `PlanDraftConfigurationMismatch`
reports the admitted configuration digest followed by the draft stream's configuration digest.

Recovered reconstruction retains the admitted identity and reproduces its protected canonical bytes.
Independent candidate refinement reports the profile's expected digest and the candidate's observed
digest on mismatch. The private digest-equality helper checks supplied text; its reconstruction caller
binds those texts and the target index to the recovered profile and candidate codec.

The stable snapshot stores the exact canonical root as framed big-endian 32-bit `Char` code points,
preserving filesystem names that a `Text` conversion would replace. Its indexed representation is
abstract even to kernel importers; the public byte view grants no authority. Structural persisted-snapshot
refusals retain the actual record key and parser reason. Structural admission accepts only an absolute
root. Reconciliation consumes the same admitted `ProjectPlan` as its resource and operation projections.

The project-defined `cfg` is decoded from the root `<project>.dhall` parameters, so plan projection is
pure — there is no hidden, imperatively assembled command graph. Steps differ in execution semantics,
and that difference drives plan/apply and retry:

| Step kind | Semantics | Target / control plane | Layer |
|---|---|---|---|
| `ensure` reconciler | probe-first local install/verify; managed lifecycle authority is separate | the local host frame | L0 |
| `deploy-vm` | provision a provider VM (Lima on Apple Silicon, Incus on Linux, WSL2 on Windows) | the host's VM provider | L0 |
| `copy-source` / `build-pb` / `build-image` | stage source, build the `pb`, build the project image | the current frame | L0 |
| `context-init` | announces the same plan node whose declared descent binds child projection and authenticated delivery | the current frame | L0 |
| `deploy-kind` / `deploy-chart` / `expose-port` | cluster and workload bring-up | an in-frame cluster | L0 |
| `post-handoff` | after-child-frame lifecycle hook, e.g. host daemon startup after ingress exists | the declaring parent frame | L0 |
| cloud / IaC deploy | plan→apply converge | a remote API + external state backend | L2 |
| REST / RPC, pub/sub, observe-and-scale, finite-job | request, publish, control loop, run-to-completion | endpoints / bus / jobs | L1/L2 |

`ensure` (the install-and-verify reconciler, see
[ensure_reconcilers](../engineering/ensure_reconcilers.md)) and the host-management step kinds are what L0
ships. The workload kinds are an **open, extensible set** added through the extension-stream merge (see
[library_hierarchy](library_hierarchy.md)); L0 carries no message-bus or cloud dependency. A project
**contributes its own step kinds** into the same `[Step]` value — the chain, not a tree of noun verbs, is
the project's primary CLI contribution.

## The Recursive `project up` Interpreter

Execution contexts compose as a stack of provider-backed frames, outermost-first; the empty stack is the
local host. The implementation boundary is layered:

| Layer | Owner | Contract |
|---|---|---|
| pure target/context data | [Dhall configuration and the generic project model](../../DEVELOPMENT_PLAN/phase-7-dhall-configuration-and-project-model.md) | public `HostBootstrap.Lift.Context`; target records, context stack, same-root mount, and inner transport argv; no resolution or effects |
| generic self-reference dispatch | [Ensure reconcilers](../../DEVELOPMENT_PLAN/phase-8-ensure-reconcilers.md) | `HostBootstrap.Lift` reexports the context, resolves the outer host tool, folds nested commands, and streams config; no provider realization or Registry import |
| provider lifecycle realization | [Host providers and the self-reference lift](../../DEVELOPMENT_PLAN/phase-15-host-providers-and-the-lift.md) | Incus/Lima/WSL2/direct-host probes and lifecycle builders consume and reexport lower target/rendering data |
| network/registry additions | [Composition and network algebra](../../DEVELOPMENT_PLAN/phase-21-composition-and-network-algebra.md) | `reachLeaf`, blob leaves, and Registry-owned authenticated dispatch consume generic Lift |

These source boundaries and their gates are tracked in numerical phase order in the
[development-plan status table](../../DEVELOPMENT_PLAN/README.md). The recursive interpreter then
operates over that stack:

1. At the root frame, read the sibling `<project>.dhall`, verify the current frame, and select the steps
   belonging to it. A nested frame does not read its sibling config as authority: the lifecycle child
   receives its canonical config and plan through the authenticated Offer, reconstructs the exact plan, and
   executes only the nodes the root grants.
2. Run those steps in order. Config-free reconcilers remain local probe/install helpers. A managed
   resource operation instead receives its opaque scoped transition descriptor. Preparation validates
   its gate, traverses the descriptor's complete edge set against the exact rehydrated resources, and
   runs each required readiness probe once. Its private matching step then returns the matching fresh
   `PreparedOperation`/`PreparedPreconditions` pair the effect adapter consumes. A caller-retained readiness
   capability never enters preparation or the adapter. The transition returns structured
   `ReconcileResult`. Placement
   is determined by the validated plan/frame, not by a caller-supplied descriptive context.
3. At a frame boundary, **hand off**: launch the `pb` inside the next frame as a storeless lifecycle
   child entered through the fixed `--hostbootstrap-lifecycle-child` marker. The root coordinator has already recursively projected that target into its `RootedPlanCatalog` and
   opened its frame session. The launch goes through a sanitized `LifecycleProcessRoute` rather than the
   ordinary lift argv, because the child's standard input and output are the protocol channel. The child
   attaches with `OpenFrame`, verifies the root-signed `Opened`, and only
   then constructs its `FrameExecutor`; it executes only nodes granted through the closed rooted
   request/response protocol. Durable record selection and settlement remain at the root.

`HostBootstrap.Lift.Context` exposes an opaque `VMStack`. Start with `emptyVMStack`; `inVM`, `inLimaVM`
and `inWsl2VM` consume and return that open stack, appending only a VM crossing as the innermost layer.
The outermost-first order is retained. `vmContext` closes the stack as a VM-only `LiftContext`, while
`localContext` closes the empty stack. `inContainer` closes a `VMStack` with one terminal container.
Both the context module and `HostBootstrap.Lift` expose the stack API and opaque `LiftContext`; neither
exports its constructor or a record label. The ordinary `liftLayers` reader derives the ordered layers,
and `liftVMStack` returns the retained open prefix. The fold, requested stdin and landed frame read that
same prefix and optional container; delivery uses `vmContext (liftVMStack context)` as its VM route.

The shared `liftContextFromLayers` constructor accepts an empty list, VM crossings only, or VM crossings
followed by one terminal container. It preserves the original layers, order, equality and presentation
without effects. A VM after a container or a second container is refused; the duplicate-container refusal
takes precedence when both violations occur.

`terminalContainer` reads the retained optional container. `mapTerminalContainer` changes only that
container and preserves the VM prefix; for a VM-only context it returns the original context without
calling its function. Illegal container ordering is refused while reconstructing a raw layer list,
before a `LiftContext` exists. The ordinary readers permit inspection without enabling record update.
Equality, outermost-first order and the record-style `Show` presentation, including nested parentheses,
remain stable.

A VM crossing uses one provider renderer with placement data from the leaf. The lifecycle hand-off
uses the sanitized `LifecycleProcessRoute`; the ordinary lift fold (`foldLeaf` over a self-reference or
raw command) serves non-lifecycle subcommands and is never the lifecycle authority channel:

| `LiftContext` layer | Lifecycle hand-off (`LifecycleProcessRoute`) | Ordinary lift fold (non-lifecycle) | The binary in that frame |
|---|---|---|---|
| empty stack (metal) | run directly | run directly | the running executable (`getExecutablePath`) |
| `ViaLimaVM` | `limactl shell --workdir / <instance> -- sudo -n -H <pb> --hostbootstrap-lifecycle-child` | `limactl shell <instance> -- sudo -H <pb> <subcommand>` | the `pb` the VM descent installed in the Lima VM |
| `ViaVM` (Incus) | `incus exec <vm> --cwd / -T -- <pb> --hostbootstrap-lifecycle-child` | `incus exec <vm> -- <pb> <subcommand>` | the `pb` the VM descent installed in the Incus VM |
| `ViaWsl2VM` | `wsl -d <distro> --cd / --exec sudo -n -H <pb> --hostbootstrap-lifecycle-child` | `wsl -d <distro> --exec <pb> <subcommand>` | the `pb` the VM descent installed in the WSL2 Ubuntu-24.04 distro |
| `ViaContainer` | `docker run` with standard input attached and working directory `/`, then `<image> --hostbootstrap-lifecycle-child` | `docker run <image> <subcommand>`; with config delivery, `docker create <image> <subcommand>`, `docker cp - <id>:<directory>`, then `docker start -a <id>` | the image's project-binary entry point |

`VMPlacement` carries an optional working directory, non-interactivity and elevation. The three
`execVMArgsAt`, `shellVMArgsAt` and `wslExecArgsAt` renderers consume those fields; ordinary leaves use
`foldPlacement`, and lifecycle leaves use `lifecyclePlacement` with working directory `/`,
non-interactivity and elevation enabled. Lima's ordinary wrapper and each Lima crossing in the fold
enable elevation because its default guest user is not root, retaining `sudo -H`. Direct
`shellVMArgsAt foldPlacement` has no sudo prefix. Lima and WSL add the whole sudo prefix only when
elevated, adding `-n` only when that placement is also non-interactive; Incus already executes as root.
The same inner fold applies these renderers to outer and nested VM layers.

Config delivery adds no entry-point override, so the image's tini entry point remains in the launch path.
The ordinary fold describes delivery as staged work; `foldLeafCommand` refuses that description because
it cannot represent it as one command. The effectful stdin entrypoints retain their signatures and run
each stage through the same outer VM crossings and resolved host-tool boundary.

Before creation, the runner validates the write path and archive bounds. It encodes the explicit supplied
stdin as one regular ustar entry under the write path's basename, with UTF-8 byte sizes, checksum, padding
and trailer. Only `docker cp` receives this archive; creation and attached start receive empty stdin.
The destination directory must already exist: [Docker's copy contract](https://docs.docker.com/reference/cli/docker/container/cp/)
permits stdin tar extraction into a stopped container but does not create missing parent directories.
Successful creation must return one full container ID before copy or start can run. Successful intermediate
output is hidden, and the attached start's exit code, stdout and stderr become the returned result.

Once that ID is known, a copy/start refusal, nonzero result or exception attempts `docker rm -f <id>`
through the same route when `clRemoveAfter` is true; false retains the container. An actual cleanup
refusal is appended to a returned failure's diagnostic without changing its original exit code or stdout.
For an exception, cleanup refusal is reported before the original exception is rethrown. An already
auto-removed container may refuse removal, so that refusal does not establish residue. No cleanup
guarantee covers creation without a usable ID, and the workflow adds no timeout guarantee to the runner.
Static tests inspect the actual commands, archive bytes, stage order and cleanup attempts; they do not
establish live Docker extraction, entry-point execution or container absence.

`ConfigDelivery` contains only its write destination and projection payload; invocation belongs to the
image entry point. Canonical snapshot format 10 binds a two-field delivery record containing `write-path`
and `payload-digest`. The payload itself remains absent from those snapshot bytes. The parser consumes
that same shape and refuses earlier formats rather than reinterpreting their coordinates.
Canonical lift binding reads the ordinary `liftLayers` view, preserving the `lift-layers` tag, list count,
layer order and member coordinates under the same format-10 byte, digest and parser contract.

A raw leaf in that container contributes its executable name and arguments after the image; they are
arguments to the image's project-binary entry point. At the local frame, raw leaves instead require an
exact registered `HostTool` name. The fallible `foldLeafCommand` returns a `ToolTarget` for that tool or a
refusal before launch; local self-reference and lifecycle leaves retain their binary `SelfTarget`.
Both ordinary and lifecycle WSL2 crossings append the command vector after `--exec`, without asking the
distro's default shell to parse it. The shared renderer supplies the working-directory and sudo options
from placement; the lifecycle authority channel remains distinct as shown in the table.
`vmShellArgs` checked-reconstructs its singleton layer through `liftContextFromLayers` before the shared
fold. It describes only non-empty VM commands; empty commands and both container placements return
`Nothing`, with outer-tool resolution left to the effectful caller.
[Derived Dockerfile § The runtime launch](../engineering/derived_dockerfile.md#the-runtime-launch) is canonical
for which launches keep tini as PID 1.

`project up` reconciles managed resources through exact prepared adapters. Convenience `IO ()` actions
report completion only and do not mint readiness or ownership evidence. `project up --dry-run`
renders the step plan the same admission would build and runs no step; it opens no protected store and takes no
mode, lease, snapshot, or lifecycle-profile authority.
`project down` stops service/VM frames and deletes kind clusters while preserving durable state; provider
VMs use provider stop, while kind clusters use `kind delete cluster`. The exact pure library route is

```haskell
teardownPlan
  :: ProjectPlan scope specDigest planId configId cfg
  -> CurrentFrame scope planId frame
  -> ProjectVerb verb
  -> TeardownPlan scope planId frame verb

openTeardownForest
  :: TeardownPlan scope planId frame verb
  -> Either TeardownError (TeardownForest scope planId frame verb)
```

The projection schedules only the admitted current frame and its descendants, visits frames deepest
first, reverses forward order within each frame, and omits every `PreserveOnReverse` node. For `destroy`
only, a provider node whose action is `DeleteFrame` and that still has retained children starts with a
**pre-descent reachability** step: after `project down` that provider is stopped, so the forest first invokes
the node's own `reversedBy` callback with `ReachFrame` to start it again, and only that step's success exposes
the children. `project destroy` can therefore boot a VM that `project down` stopped. A step cannot declare
`ReachFrame` itself; the reverse projection's action table never produces it. A failed node keeps its
parent blocked while unrelated siblings stay schedulable, and a forest containing a failure never completes.
It retains the
forward plan's stable step identity, operation key, reverse policy, and declared callback; action
selection is by `StepIdentity`, never presentation text. `openTeardownForest` is projection-only and
returns a forest whose progress, authorization branches, closed work packages, successors, completion, and
`SubtreeSettled` proof retain the projection's nominal `frame`. The unframed `DestroySettled` proof exists
only after the exact plan/current-frame package proves that subtree is the topology's unique root. Neither function accepts an acquisition
journal, ownership receipt, revision permit, or effect authority, and neither turns a declared callback
into authorized release.
Production `HostBootstrap.Command` retains or reconstructs the exact plan/current-frame pair. That
plan-derived work is not exact teardown command authority; the
[recursive-lifecycle-command phase](../../DEVELOPMENT_PLAN/phase-17-recursive-lifecycle-command.md)
supplies the operator/descent gates used for nested entry.

The [recursive-lifecycle-command phase](../../DEVELOPMENT_PLAN/phase-17-recursive-lifecycle-command.md)
owns the rooted child-to-parent unwind. The root retains the only store, global lease and snapshot, recursive
catalog, every frame journal, and all prepare, settle, replay, completion, and receipt transitions. Children
return bounded observations through the closed rooted protocol; they never receive a durable cursor,
`CommandAuthority`, raw record key, or store operation.

A synchronous exception from a forward child step becomes a failed node observation; a safety refusal keeps
its refusal classification. The child sends that observation for root settlement and closes the failed frame
through the terminal-report and receipt exchange. Asynchronous cancellation still propagates to the process
owner, which reaps the active child group.

Root journal admission and retained-journal validation use the same named immutable acquisition binding.
The validator also consumes the independently expected typed verb: the checked command verb for root
authorization and the source root's Up verb for reverse recovery. Durable resume reports the exact differing
binding field. This descriptive coordinate record grants no admission or command authority.

The frame cursor's canonical record collision-checks its exact acquisition source and semantic frame.
Resume uses the current protected row version without normalization; its byte bounds and refusal rules
are defined in [the lifecycle state model](lifecycle_state_model.md#lifecycle-profile-authority).

The implemented reverse foundation preserves the frame phantom through `TeardownPlan`, `TeardownForest`,
closed `LocalWork`/`DescentWork`, completion, and `SubtreeSettled`. A private verb-tagged root intent
protocol records or resumes exact Down/Destroy source coordinates under root liveness. Durable Prepared and
Bound reverse-descent rows retain the exact plan-owned adapter and edge, support exact retry and token-free
rehydration, and expose no child execution authority. Recovery of an interrupted operation uses the same exchange: the root asks through a
recovery-observe envelope around the exact gate package, and the child answers in its settle body with a canonical
recovery-observation record naming the operation, record version, attempt, observer identity and revision, and a
closed result; admission refuses any mismatch and settles nothing. The adapter has one renderer, `renderReverseAdapterKernel` in the private
reverse-descent library, which both the root producer and the storeless child verifier call, so the two cannot
drift and the child executor needs no root substrate. Canonical reports, semantic completion, root-resident
parent acknowledgement, keyless routing, finalized child projection, and inert planned-forward packaging are
also implemented lower substrate. A prepared reverse descent opens only its retained child projection,
and its rooted service retains the exact Offer and advances one forest through root-owned pre-descent,
child-executed local settlement, completed deeper descent, canonical close, and acknowledged receipt.

Recursive admission is implemented on that same footing. One shared immediate-target kernel,
`withImmediateTargetAtKernel`, which takes no `ValidatedLifecycleContext`, owns descriptor, context,
configuration, and target-plan validation for the named immediate descent. Both the recursive catalog and
the child interpreter supply the selected child identity.

That projection workflow reads route shape through `liftLayers`. Edge selection and child-context
derivation require exactly one layer; direct-host rebasing requires both compared routes to be singleton
containers, including equal placement, before its mount checks. Payload comparison also retains its singleton-container boundary.
Delivery stripping invokes `mapTerminalContainer` only inside that same singleton guard, leaving every
other route, including a VM prefix followed by a container, unchanged. Source guards hold direct-host
rebasing, refusal ordering and the other private checks; the public Linux proxy fixture exercises
host-to-VM and VM-to-container projection and payload stripping. Native Windows retains its declared
fixture refusal.

`RootedPlanCatalog` joins the root's
finalized specification, invocation authority, plan, current frame, and root-resident lifecycle context,
rechecks root residency and the authority's installed project, store identity, and broker epoch, and then admits each
declared edge in turn — each level's admitted target becoming the next level's parent — until a frame
declares no further descent. The recursion is bounded by deliberate ceilings rather than by its
representation: the catalog's canonical manifest admits at most 64 entries and 65,536 bytes, and a rooted
requester path carries at most 256 components; exceeding either is a refusal, not a truncation. Entries are reachable only through rank-2 folds over the catalog itself, so
descent evidence cannot be held, forged, or reordered outside the recursion that produced it. The catalog
is admitted and persisted by the root lifecycle entry before frame sessions or child effects begin.

The storeless forward package sits directly on that recursion. One rank-2 catalog fold selects an edge by
exact parent and child frame: a child frame no entry names is missing, a child frame more than one entry
names is a duplicate, and a child frame reached from another parent is a sibling of the requested edge
rather than the edge itself. The selected entry is then rechecked against the parent level's own retained
plan — the retained parent frame must be that level's current frame, the plan must declare exactly the
retained raw route as its single descent out of that frame, and the frame's plan-owned projected node keys
must be the ones the entry retains — so coordinates, routes, or keys projected independently of this
catalog refuse before any continuation runs. `CatalogForwardHandoff` then rechecks the admitted child
against the evidence the entry itself retains: the child frame must be the target plan's own current frame
and its validated configuration's endpoint, the retained child plan digest must be both the digest that plan
still renders and the digest its binding carries, and the retained configuration and payload digests must
equal one another and the digest the canonical payload still hashes to. Both the retained raw route and
the stripped launch route must also have exactly one layer, read through ordinary `liftLayers`.
A private test fixture injects inconsistent evidence into a real admitted edge and checks all seven
forward-package refusals, including a route with no layer; source guards retain the multiple-layer shape.
Immediate-target projection blocks malformed inputs before producing an ordinary opaque entry. The public
Linux proxy fixture traverses the accepted VM and container edges.

The package's eight indices are nominal; it retains no lifecycle context, parent plan, or specification
index, and its one eliminator exposes only the
stripped route, binding input, and canonical payload under a fixed unit result. No plan, digest binding,
current frame, catalog, or projected node key escapes through that eliminator. Its consumers are the
process-route derivation in
[`HostBootstrap.Handoff.Process.Route`](../../core/hostbootstrap-core/src/HostBootstrap/Handoff/Process/Route.hs)
and the root lifecycle entry in
[`HostBootstrap.Command.LifecycleEntry`](../../core/hostbootstrap-core/src/HostBootstrap/Command/LifecycleEntry.hs),
so the package feeds the production process route while exposing nothing beyond those three values.

Launching that child is a separate closed decision from describing where it runs. The ordinary lift route in
the table above can consume supplied input as a configuration archive before starting a container,
carry plan-authored extra arguments, and inherit whatever descriptors the host frame held; the rooted
lifecycle protocol travels on exactly those descriptors, so a route that does any of that is a channel
somebody else is also writing to. `LifecycleProcessRoute` is therefore derived from a catalog forward package
or a prepared reverse descent, which retains its recovery package and plan-owned lift route, and it renders exactly one
argument vector per provider: Docker keeps standard input attached and runs at `/`, while Incus, Lima, and
WSL run noninteractively at `/`, reaching root through noninteractive sudo where the guest's default user is
not already root. Its closed grammar refuses `ConfigDelivery`, container extra arguments, a container that
outlives its own exchange, and any derived name that reads as an option, a separator, or a descriptor
request, so the detach, TTY, attach, standard-input, entrypoint, working-directory, and signal overrides have
no path into the rendered vector. The child's command is the fixed coordinate-free
`--hostbootstrap-lifecycle-child` entry marker; the authenticated Offer is the sole source of its verb.
Every rendered path is absolute and free of the mount delimiter.

Route derivation reads `liftLayers` and clears valid terminal delivery through `mapTerminalContainer`.
Existing frame, phase and launch-grammar checks retain their order; only their validated, sanitized
single or composed layer lists enter `liftContextFromLayers` before the lifecycle fold. Forward routes
admit exactly one layer; reverse descent may carry a root-relative composition. The closed
context already fixes terminal placement. The private composed-list validator retains its prefix-name
checks and nonterminal-container refusal before any later terminal-delivery policy check.
The native Linux proxy fixture exercises accepted immediate and composed routes. Lima/WSL vectors and
private malformed-route or interactivity decisions remain lower-layer/source evidence; these controls
make no live-provider execution claim.

`Command.Child` reads the ordinary `liftLayers` view when selecting its next child's binary text.
Exactly one `ViaContainer` yields an empty target for the image entry point; every other layer shape
retains the guest binary coordinate derived from the validated config. The Linux public-up fixture
exercises that container arm from its VM child. Source review holds the fallback spelling; the initial
root-to-VM selection belongs to a separate lifecycle-entry helper. Native Windows retains the fixture's
declared guest-row and canonical-root refusal.

The root forward, failed-Up, and reverse coordinators share one target selector. It reads the last layer
through `liftLayers`: a final `ViaContainer`, including one after a VM prefix, selects an empty target for
the image entry point; other endings retain the `SelfRef` guest path. Recorded Linux public-up argv
exercises the root-to-VM coordinate and the separate `Command.Child` container launch. Public-down argv
exercises both the VM guest-coordinate arm and the composed Incus/Docker image-entry arm; native Windows
retains the declared fixture refusal.

Launching that route is one bracket's whole job. The owner resolves the route's host tool to an absolute
path through the installed configuration, spawns it into a new process group with private stdin/stdout pipes
and inherited stderr, hands those pipes to the relay for the exchange's lifetime, runs the fixed completion
operation for the edge's direction, and reaps. After successful completion the child has a bounded chance to
exit naturally; refusal, failure, and cancellation enter cleanup immediately. A remaining group receives
TERM, a fixed grace, and KILL if still present, followed by an unconditional wait and pipe closure. The
group identity remains available after the leader exits, so surviving descendants are included. On POSIX the
private lifecycle child converts TERM into an asynchronous exception in its owner, allowing its own nested
process-group brackets to unwind before it exits. An interrupted prepared effect remains unknown and a later
Destroy refuses it until its outcome can be established. The relay
bounds the frames a peer owes immediately, while the wait between admission and the completed report belongs
to the admitted effect's own policy. Neither EOF nor a zero exit establishes completion.

The same bracket may install one provider reprobe endpoint by narrowing its existing `BrokerLink` for the
duration of the lexical provider kernel and child process. The child-side client uses only the authenticated
duplex already retained by its `ReceivedEdge`: one request is outstanding, each of at most 64 nonces is
consumed once, and only the exact request identity, closed response tag, canonical package commitment, nonce,
and observation/refusal are accepted. A nested parent forwards those field bytes unchanged through its own
keyless parent link, so every depth up to the recursion ceilings above repeats the same edge-local operation
and no intermediate frame gains
a root key, provider handle, package interpreter, or result-minting authority. The upstream response wait is
bounded to one second; frame and codec ceilings bound size. Closing either surrounding bracket removes the
only service path, and no socket, environment, argument, config, or durable-file substitute exists.

A child whose admitted plan contains cross-frame dependencies queries that endpoint only after its config,
plan, current frame, and immediate edge have all been authenticated. The query carries no candidate package:
the Process-owned parent answers with its exact carried provider package or explicit absence. A present
provider-domain package and its hidden nonce client are seeded into the child's one invocation-wide carrier
before the frame executor opens, so all local step runtimes see the same canonical/live pair and a deeper
descent can relay it unchanged. This is carriage, not refinement: no probe runs and no Running provider,
managed handle, readiness proof, receipt, or channel enters plan/config bytes or the carrier.

That carrier is invocation-local and directional: a package seeded into a deployment child is not promoted
back into its parent when the child frame closes. A later parent-frame step that needs a runtime fact must open
the owning frame again. Cluster exposure readback does this with one bounded frame-child transaction through
the selected provider lift; the far frame opens the durable exposure row and re-observes the exact relay before
returning only its loopback port. This is fresh observation, not upward carriage of the child's live package.

The fixed cluster node is the first consumer of that carriage. It selects the one provider package named by
its authenticated plan prefix, rebinds the carried provider receipt, and asks the parent-serviced nonce route
for a fresh generation; it does not rediscover the parent's backend in the child. Its opaque `StepExecution`
then supplies the cluster resource, provider edge, plan/config digest, profile, project root, and frame used to
form the action-side plan-owned package. The one call site writes only its canonical rendered bytes, discovers
the closed Kind/nvkind backend, reconciles and carries ownership, applies the exact cordon, settles a fresh
readiness observation, and finally registers the pending cluster-domain package and separate live service.
No sibling `ProjectPlan`, independent driver/name/path, raw tool invocation, or readiness flag participates.

At the far end, the fixed lifecycle-child marker enters the private receiver before ordinary command
parsing or sibling-config loading. The receiver loads the independently installed public key from
`<executable>.handoff.pub`. A forward package authenticates its exact canonical config wire; a recovery
package independently decodes and canonically re-renders its child config, reconstructs the digest-bound
child plan, and byte-compares the supplied reverse adapter with that plan's exact Down/Destroy projection.
Both arms then open one storeless `FrameExecutor`. Each root-signed `Prepared` response is matched to the
exact plan work before a local effect runs. A reverse `Descend` advances only when its signed body contains
canonical observations that replay to the exact retained child subtree. The child returns observations
through the rooted protocol, confirms the root's terminal receipt, and never opens the protected store or
settles a durable row.

A route points in one direction only: down, at the child a frame is about to launch. It is not that frame's
own place in the conversation, and the distinction matters because a middle frame holds both at once — it is
a nested frame of the root and the parent of a deeper child — so a value carrying both edges would let a
frame open a session for the child it is spawning instead of for itself. Beside the route sits the one
startup step that has no other owner: a frame's own opening. It is admitted through the nested arm of that
frame's installed `RecursiveHandoffRuntime` — a root arm speaks for no authenticated frame and is refused
there — builds the four-field `OpenFrame` from a fresh nonce and nothing else, carries it through the frame's
own carrier to the root, and verifies the signed answer against the independently installed key and those
exact request bytes, admitting only an `Opened`. What it yields is that exact request and that exact signed
response rather than any decoded coordinate, so the storeless executor built from the pair still verifies
both for itself. Everything after the opening is the executor's: it already owns the root-selected path,
session, stage, ordinal, and predecessor and the closed post-open request families, so nothing else builds a
post-open request. The route spawns nothing; it is the description a process owner obeys.

The reverse direction stands on the same admitted edge. Durable reverse-descent preparation takes the
canonical child configuration only from the catalog's own entry for exactly this parent and child frame and
the recovery adapter only from the plan's own reverse projection, then joins them through the [authenticated-handoff phase](../../DEVELOPMENT_PLAN/phase-13-authenticated-handoff-and-child-admission.md)'s frozen
neutral constructor. The complete package is what the prepared record frames, what the binding input's
child-configuration digest names, and what the offer payload must equal, so an adapter-only reverse input
cannot be persisted or offered. The package and child-configuration digests are derived and compared
separately and a conflation refuses. The private preparation decision checks the retained facts before the
root kernel enters the protected store; the kernel alone performs reauthorization, cursor validation, and
record publication. The prepared record is read back before the continuation runs; the continuation can
reopen the store and observe its exact version. Both root reverse entries retain the catalog they were admitted under —
constructed by the same recursion the forward entry admits, and writing no durable manifest, which the Up
entry alone owns. The private relay's reverse route is that durable transition wrapped in the ordinary
four-field Offer exchange: it opens the complete package recoverably through the frame's own keyless link,
proves payload, token, and opened binding agree, and checks the lifecycle scope against the canonical signed
Production or Harness spelling. An unknown scope has no matching offer. It records the Bound row and only then
routes the exact Offer
to the already-installed root signer and serves the existing challenge loop. The route accepts no payload
argument of its own, so an adapter alone is unrepresentable there rather than rejected, and a repeated
attempt recovers the binding and token the root already minted instead of opening a second edge.

Recovery sends the [authenticated-handoff
phase](../../DEVELOPMENT_PLAN/phase-13-authenticated-handoff-and-child-admission.md)'s canonical
`RecoveryChildPackage`, whose exact bytes contain both child configuration and adapter and whose binding
commits separately to the package payload and child configuration. Its standalone bound is 8 MiB; Relay and
Receiver impose a 7 MiB embedded Offer-payload sub-ceiling, while Protocol's authoritative 8 MiB total-body
check may still refuse the other fields and framing overhead. The root selects the catalog edge:
`EdgeAdmission` authenticates the complete config/digest, `RecoveryAdmission` independently authenticates the
extracted adapter, and the exact Offer is routed to the signer already installed behind the private relay.
A storeless executor verifies the authenticated root scope, exact package, root-signed prepared grant, and
local plan/node plus operation/projected-gate packages before any local teardown effect. Its reverse arm
reuses the same request pairing, ordinal advancement, settlement request, close, and receipt-confirmation
loop as forward execution. It cannot construct semantic completion: the bytes it finally hands to Receiver
are the exact report carried by the root's signed `FrameComplete`, and success waits for the matching signed
`ReceiptRecorded`.

Prepared reverse process launch preserves that lineage without exposing package bytes. The private teardown
owner canonically decodes the exact `RecoveryChildPackage` retained in `ReverseDescent` and releases it only
with the plan-owned lift context, binding input, and closed verb. A witness-only route kernel fixes the opaque
route's scope and broker indices to that same prepared lineage; the process owner then derives and launches
the sanitized route inside one lexical continuation. The witnesses are empty proxies, not authority, and raw
package bytes, argv, tools, or route constructors never reach the coordinator.

The reverse broker link is deliberately narrower than the general root link: config opening and activation
signing are closed refusals, while recoverable opening, recovery signing, rooted requests, and lifecycle
acknowledgements remain. Grant first retains the exact Offer in the prepared frame service. That service
derives the child terminal origin from the same prepared lineage and binding, publishes only the canonical
completed report, and retains verified `SubtreeSettled` through receipt. After the child transmits that exact
report, the existing process owner validates Bound and durably adopts it before returning. A mismatched Offer,
observation, descent result, report, or receipt advances no forest. A failed-Up unwind uses a separate
Up-indexed reverse link installed only inside the already prepared descent. Its recoverable opening and
recovery signing consume that descent's edge and adapter admissions; the ordinary recovery kernels continue
to refuse Up. The child orders reached operations against its own plan before rebuilding and checking the
exact reverse adapter. Preparation rows keyed by session permit a direct reverse opening to coexist with its
forward session even when their paths coincide, and a completed authenticated unwind does not trigger a
second root unwind.

The root command frame and a descent's parent frame are separate nominal coordinates. A prepared reverse
descent existentially retains the root lifecycle context, teardown cursor, and command authority while its
public indices name the selected parent/child edge in that same root plan. Preparation therefore validates
the command against the root context and independently validates the edge against topology and the recursive
catalog. Deeper descent neither forges a child command authority nor coerces the root frame into its parent.

The private reverse-descent route collector reads each retained topology edge through `liftLayers`,
collects the complete root-relative crossing sequence in plan order, and admits that sequence through
`liftContextFromLayers` before exposing a context to its continuation. A checked-shape refusal becomes
a descriptive retained-route refusal. Parent, child, subtree and verb checks, together with the existing
cycle, missing-parent, missing-edge and duplicate-edge diagnostics, remain part of that boundary.

Its prepared descent has no public constructor. Rooted catalog admission checks each immediate edge and
permits host-to-VM, host-to-container or VM-to-container descent, rejecting container descendants before
a prepared collector input exists. Invalid-shape tests therefore exercise the public checked constructor;
a scoped source guard holds the actual private collector's adoption. The native-filesystem Linux
recursive fixture drives the public CLI and records the composed crossing argv at its compiled test proxy,
including the Incus prefix before Docker, while observing child-first reverse work. Native Windows
retains its declared guest-row and canonical-root refusal. These controls establish the static process
and route contract, with live provider execution owned by the
[worked-demo phase](../../DEVELOPMENT_PLAN/phase-24-worked-demo.md).

Production `project down` and `project destroy` enter that machinery at one call site. The reverse-entry
producer reconstructs the committed target plan, retains the target lease, and lends the command driver an
opaque entry plus a terminalization continuation. The driver opens the plan forest once, executes siblings in
its declared order, and maps every descent to one prepared session/service/process bracket. A parent receives
only the `SubtreeSettled` value retained after the child's signed close, receipt, Bound verification, and
durable adoption; a process exit or an unverified report cannot advance the forest. The terminal continuation
first verifies that all rooted sessions for the retained plan digest are closed and only then consumes the
settled root proof under the retained lease.

The local reverse callback receives that reconstructed `ProjectPlan` together with its opaque `LocalWork`.
For a chart node, the operation key projects exactly one plan-owned chart resource; the command derives the
protected-record key from the stable plan digest, frame, and resource identity, verifies those same coordinates
against the canonical record bytes, and only then derives the Helm release and namespace from the chart.
Missing ownership is retained as foreign, malformed or mismatched ownership fails before mutation, and a
verified released tombstone is already converged. Chart cleanup therefore precedes cluster cleanup by the
forest's ordinary child-first/reverse-forward order without reconstructing a forward execution package.

A failed forward run has a deliberately narrower authority shape. Hidden
`FailedUpUnwindAuthority scope rootPlanId brokerGeneration catalogId` can be produced only from the sealed
root Up entry and that entry's catalog, by one of two producers. `withFailedUpUnwindAuthorityKernel` covers a
failed child frame and is anchored on that frame's failed rooted session and its receipt-recorded
`forward/failed` report. `withRootFailedUpUnwindAuthorityKernel` covers a root-local failure; it has no
session, takes the root frame from the sealed entry, records the fixed coordinates of that frame with token
`root` and ordinal 0, and is anchored on the canonical failed-forward report the root publishes first from the
same live broker. Each producer independently rejoins project, broker generation, catalog record identity,
root plan digest, report binding, and every reported operation with the frozen reached prefix. It freezes both
reached order and its unresolved subset and rejects duplicates or an unresolved operation that was never
reached. Its only operational fold returns the frozen unresolved cleanup order. It exposes no store, Mode
transition, root-authority constructor, or Destroy verb. One failed Up mints its authority once; recovery after
it goes through the reverse entry, never through a second failed-Up admission.

The coordinator admits every planned or recovery edge into `RootedPlanCatalog` before launching a
sealed Process/Receiver bracket, opens one `RootedFrameSession` per exact frame, and issues
`PreparedNodeGrant` only after durable Unknown. Observations settle at the root, and terminal receipt follows
Published → signed `FrameComplete` → `ReceiptConfirm` → Received → signed `ReceiptRecorded`. Successful
reverse completion then terminalizes and rearms the durable root intent; failed-Up unwind uses the same
durable Prepared/Bound child-first recovery driver while the Up command and cursor remain at Execute.

The storeless child checks that each possible local outcome can be encoded in its actual rooted observation
wrapper before executing the effect. A synchronous callback exception becomes a failed observation; empty or
reserved failure details get a nonempty placeholder, and oversized details are shortened at a valid UTF-8
boundary until that wrapper accepts them. Asynchronous process interruption remains an unknown effect for
recovery. A later signed refusal is independently fitted to its smaller text limit before signing.

Forward failure and reverse unwind publish separate canonical terminal records; cleanup failure does not
replace the retained original error. The forest carries every frame level, and each exact child must produce its matching subtree settlement;
a memoized raw result cannot settle a deeper frame. Cleanup aggregates failures, and neither
verb places the plan's data path in its cluster-teardown removal set — `down`'s removal set is empty and
`destroy`'s holds only derived paths. For a plan-owned cluster that derived path is the cluster state leaf
`cluster/<driver>/state`, which sits inside the durable root (see
[durable_state](durable_state.md#what-lives-under-data)), so a workload must not write there. The demo
creates host `<project-root>/.data`. Its VM-backed chains carry it through provider shares and the stable
Linux alias; the Direct Linux GPU chain has no share or alias and binds the canonical host path into nvkind
directly. In both shapes provider teardown preserves that host directory. The worked-demo phase records end-to-end destroy/up/readback;
see [durable_state](durable_state.md). An external hard kill runs no teardown, and cross-process
restart convergence is owned by the [recovery and migration phase](../../DEVELOPMENT_PLAN/phase-18-recovery-and-migration.md).
See
[`HostBootstrap.Lift`](hostbootstrap_core_library.md).

- **WRONG**: a project threads an explicit "execution context" parameter through every reconciler and
  cluster step so they can run "in the VM". This is wrong because it duplicates dispatch in every step and
  couples each step to the context machinery — the very thing the interpreter already composes for free
  from the chain.
- **RIGHT**: the project supplies a `[Step]` value; the interpreter runs each step in whatever frame it
  has descended into and crosses boundaries by launching the `pb` as the authenticated lifecycle child.
  Inside the child frame the binary receives its config and plan through the authenticated Offer,
  reconstructs the exact plan, and runs only the root-granted nodes as local.

The kube tools (`kubectl`/`helm`/`kind`) are baked into the base image and used only by frames that
declare the relevant cluster or workload step (see
[development_plan_standards § L](../../DEVELOPMENT_PLAN/development_plan_standards.md) for the baked-in
kube tools, [§ U](../../DEVELOPMENT_PLAN/development_plan_standards.md) for the lift, and
[§ X](../../DEVELOPMENT_PLAN/development_plan_standards.md) for binary contexts). A failed step is loud,
never swallowed — a deploy step fails closed so a handing-off parent sees a non-zero exit (see
[cluster_lifecycle](../engineering/cluster_lifecycle.md)).

### Forwarding credentials across the hand-off

A frame that pulls an image from Docker Hub (a VM `docker build`, a container's `kind`/`docker run`) hits
the unauthenticated rate limit. Because every binary at every frame knows its place in the chain, the
**host** binary — the only frame that holds the host's Docker Hub login — is the one that can forward that
credential down the descent. The credential is an effect-only, non-serialisable
capability (`HostBootstrap.Registry`): it is **never** in a `<project>.dhall` (it has no Dhall codec),
never retained in durable project/image state, and never in `argv`. It travels through bounded transient
effects — process memory, `stdin`, an environment value, and a temporary `DOCKER_CONFIG` removed on exit;
an environment-forwarded value also stays in Docker's stored container configuration, readable through
`docker inspect`, until the container is removed. Opacity/redaction prevents ordinary config serialization
but cannot make arbitrary OS-level disclosure unrepresentable. The demo forwards a credential only over
`stdin` into the VM, and container-frame pulls are anonymous (see
[registry_credentials](../engineering/registry_credentials.md#current-status)). The active composition-and-network boundary places `liftSubcommandWithAuth` in
`HostBootstrap.Registry`, which consumes the lower generic Lift; generic Lift imports no credential policy.

The pure `registryAuthLiftPlan` supports a non-empty subcommand and one Incus, Lima or WSL2 crossing
followed by one container without config delivery. It reads the complete pair through `liftLayers` and
`terminalContainer`, then uses `liftContextFromLayers` to reconstruct each singleton context for its two
existing `foldLeaf` calls. The credential-reading script and supported argv are unchanged; the effectful
caller resolves only the outer host tool, and nested tool names belong to the guest. Empty argv, staged
config delivery and multiple VM crossings
produce `Nothing`; the effectful caller retains its ordinary-lift fallback. The credential script remains
an interpreter program. Invalid container ordering belongs to checked layer-list refusal rather than
an inhabitable context passed to this planner.

See
[registry_credentials](../engineering/registry_credentials.md).

Networked operations likewise cannot be assembled from unrelated strings. A finalized operation plan
jointly binds client scope, verified exposure, backend scope, and delivery strategy; redirect delivery
requires a reachability proof, and runtime admission requires the exact route observation. The
canonical algebra is [network reachability](network_reachability.md).

## Fractal Bootstrap

Every descent is the *same* three-beat pattern: **provision the frame → build/install the `pb` in it →
launch the `pb` as the authenticated lifecycle child**. The interpreter is self-similar all the way down, with three caveats that the
model makes explicit rather than hides:

- The **Python bootstrapper is the metal-frame instance** of that exact pattern: it provisions the metal
  frame (host prerequisites), builds/installs the `pb`, and hands off to `pb project up`. It is not a
  special case — it is the first turn of the recursion. See
  [python_haskell_boundary](python_haskell_boundary.md).
- The **build step is parent-orchestrated**: at a frame boundary the child `pb` does not exist yet, so the
  parent frame builds/installs it before it can hand off.
- The **container frame skips the build**, because the image already carries the installed binary. The
  root catalog derives its one-layer route through `Lift.foldLeaf`; the process owner launches the hidden
  authenticated child entry and sends the exact admitted package. The receiver verifies root scope,
  installed key, payload binding, and grant before writing or dispatching the child configuration.
  Storeless execution then runs only the catalog-selected local nodes and returns observations for root
  settlement. The [authenticated handoff phase](../../DEVELOPMENT_PLAN/phase-13-authenticated-handoff-and-child-admission.md)
  owns the wire, while the [recursive lifecycle phase](../../DEVELOPMENT_PLAN/phase-17-recursive-lifecycle-command.md)
  owns the live root and child process route.

## Context-Aware Topology

A hand-off can fold to the right `argv` and still be illegal if the callee's local config does not assert
the same frame the process actually occupies. The local Dhall describes that topology as pure **data**,
not just a role name — the chain shape is code, the `.dhall` is parameters + context + witness:

```dhall
{ context =
  { topologyFrames =
    [ { topologyFrameId = "host-orchestrator-0"
      , topologyParentId = ""
      , topologyProvider = ProviderKind.HostProvider
      , topologyKind = ContextKind.HostOrchestrator
      , topologyRoleName = "host-orchestrator"
      }
    , { topologyFrameId = "vm-orchestrator-1"
      , topologyParentId = "host-orchestrator-0"
      , topologyProvider = ProviderKind.LimaVMProvider
      , topologyKind = ContextKind.VMOrchestrator
      , topologyRoleName = "vm-orchestrator"
      }
    , { topologyFrameId = "vm-project-container-2"
      , topologyParentId = "vm-orchestrator-1"
      , topologyProvider = ProviderKind.DockerContainerProvider
      , topologyKind = ContextKind.VMProjectContainer
      , topologyRoleName = "vm-project-container"
      }
    ]
  , currentFrame = "vm-project-container-2"
  , runtimeWitnesses =
    [ { witnessKind = WitnessKind.WitnessUnixSocket
      , witnessName = "/var/run/docker.sock"
      , witnessValue = ""
      }
    , { witnessKind = WitnessKind.WitnessEnvEquals
      , witnessName = "HOSTBOOTSTRAP_CURRENT_FRAME"
      , witnessValue = "vm-project-container-2"
      }
    ]
  , ...
  }
}
```

This is a list of frames plus parent references rather than a closed recursive union, so the representation
admits descents of any shape — host `pb` → VM → Kubernetes cluster → a Pulumi step that creates an EKS
cluster → workloads in that EKS cluster — without L0 knowing every provider-specific payload; the recursive
catalog and rooted path ceilings described above bound what one invocation admits. The core gate
(`validateContext`) checks common invariants: the project and binary match the command's requirement, the
`currentFrame` exists and its declared kind equals the context kind, the topology is a valid single-rooted
acyclic graph whose ancestors exist, the declared witness set is exact, the requested command class is
allowed both by the declared class list and by the frame's validated placement, required capabilities are
declared, and runtime witnesses match the process environment. The full list is in
[binary_context_config](binary_context_config.md). A
host-side `docker run <image> project up` is rejected when the config says `currentFrame =
"vm-project-container-2"` under a VM parent. See [binary_context_config](binary_context_config.md).

The Windows substrate folds the *same* shape with the WSL2 VM provider: on `windows-cpu`/`windows-gpu`
the `vm-orchestrator-1` frame carries `topologyProvider = ProviderKind.Wsl2VMProvider` (the peer of
`LimaVMProvider`/`IncusVMProvider`) and the host `pb` launches the lifecycle child with
`wsl -d <distro> --cd / --exec sudo -n -H <pb> --hostbootstrap-lifecycle-child` into the Ubuntu-24.04 distro, where the `vm-project-container-2` frame is reached exactly as on the
Lima/Incus chains — only the provider builders differ. See [wsl2](../engineering/wsl2.md).

## Deploy ≡ Business-Logic Unification

The same `[Step]` algebra expresses both **deployment** — the *bootstrap* topology that stands a system up
— and **runtime business logic** — the *runtime* topology a system runs once up. Both are declarative
topologies over durable external stores (a message bus carrying work-in-flight, an object store carrying
static artifacts, a relational store, …), executed by **roles**: stateless long-running daemons that
subscribe to a request topic, dispatch to an engine, publish a result topic, fetch/store artifacts, and
recover by replay + refetch rather than by holding authoritative local state. The role lifecycle has the
`HostDaemon` execution shape in the [run-model taxonomy](run_models.md). Activation, config/secret
verification, and one-use lifecycle admission yield the sole initial Prereq cursor; the core-owned runner
privately drives Prereq → Acquire → Ready → Serve → Drain → Exit. The concrete bus/store/role primitives
are L1's delta.

The role admission key is a bounded domain-separated digest of the signed plan/frame/revision and measured
instance. Its durable row moves from `Reserved <role-plan-digest>` to `Consumed <role-plan-digest>`.
`withRuntimeRolePlanForRequest` joins the reservation to the decoded service request. It checks the
config and spec digests, selected service, frame, and leaf context before touching the admission row.
A lost reservation acknowledgement rehydrates the same version-bound reservation. A lost cursor-delivery
acknowledgement reports `RoleAdmissionOpenUnknown`, and `resumeRuntimeRolePlanOpenForRequest` can
reopen the matching Consumed row. Before Prereq the runner compare-and-swaps that exact version to
`Opened`, so competing reopened cursors have one winner. The plan, binding, placement, effect
authorization, and cursor have nominal identity indices. The initial cursor is one-use even in-process.
Callback results are
evaluated to weak head normal form inside the masked exception boundary; a caught exception, synchronous or
asynchronous, becomes the phase's typed failure and the runner still reaches Drain. The target contract
forces each result to normal form, so a failure deferred inside its detail text is also caught, and
classifies a catchable asynchronous exception during Serve as an orderly `ServeShutdown` (see
[Current Status](#current-status)). For an unknown acquisition, the release callback's deliberately narrow
contract is a total idempotent reprobe-and-release: only `Released` resolves the unknown; failure retains it
in the exit report. An orderly `ServeShutdown` is clean exactly when Drain has no failure or unresolved
resource, matching `roleExitReportOk`.

The invariant: **stateless roles + durable external stores + topic-as-contract = repeatable composition
without mutable coordination.** "Bring up a cluster" declares in-cluster services; "run a pipeline"
declares request/result topics and artifact buckets — the same algebra, different altitude, both as steps
in the one chain. That is the design invariant. L0 realizes its deployment side (roles deployed as chart or
service steps) and the `service run` role runtime, which executes outside the project-plan interpreter;
pipeline and topic steps are among the L1 primitives above. A webservice/SPA is the same shape: a serving role whose API and UI are generated from
typed Dhall (see [dhall_generation](dhall_generation.md)).

The implemented accelerator demo is the smallest hardware-backed instance of that runtime shape: the web
service accepts CBOR WebSocket connections from a project-binary daemon, dispatches an asynchronous
`Float` add request, and receives the result from a generated substrate-specific worker. Apple Silicon and
Windows GPU place that daemon on the host; Linux CPU/GPU place it in the cluster. The representation is
still the chain and context graph, not a second hidden accelerator path; see
[accelerator_daemon](../engineering/accelerator_daemon.md).

## What A Node Reaches

A step's action receives the plan-minted `StepExecution scope planId` descriptor and never the plan
itself. The descriptor is therefore the whole of what a node may act on, and it is derived from the
validated plan rather than supplied beside it. The full exported surface is
[`HostBootstrap.Lifecycle.Execution`](../../core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Execution.hs).

**Its own operation.** `stepExecutionOperationKey`, `stepExecutionFrame`, `stepExecutionPlanDigest`, and
`stepExecutionDependencyKeys` are the node's own identities and its exact ordered plan prefix;
`stepExecutionSpecDigest`, `stepExecutionConfigDigest`, and `stepExecutionNodeIdentity` are reporting views
of the admitted specification, configuration, and stable node identity. `stepExecutionPreparedGate` returns
`Maybe PreparedGate`: inside an interpretation it is the gate the interpreter opened for that operation
before running the action — the same gate it settles against afterwards — so an adapter the action drives
prepares the node's own effect rather than a fabricated one. `Nothing` means the descriptor was minted
outside an interpretation, with no journal behind it, so a caller handles absence explicitly; the demo's
producers refuse.

The local `withStepPreparedGate` route in
[`Lifecycle.Session`](../../core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Session.hs) reads the
plan digest and operation key directly from that descriptor and refuses a different session plan before
preparing an effect. The protected store's `mkRecordName` encoding preserves distinct operation identities:
a namespaced token cannot begin or end with a dot, so `core:.x` and `core:x.` refuse with
`ProtectedInvalid`, and registering `core:.x` cannot address the existing record for `core/x`.

**Its host configuration and activation route.** `stepExecutionHostConfig` supplies the host-tool
configuration an ordinary action resolves tools through. `stepExecutionSignActivationManifest` routes one
canonical activation manifest through the admitted invocation to the root signer and returns the signed
grant or a refusal. With no signing service installed for the invocation the call refuses, the reverse
broker link refuses activation signing, and
the root signs only a manifest that names its admitted plan and an exact activation placement declared by a
chart workload or an ordinary plan step (see [§ Activated service composition](#activated-service-composition)).

**Operations projected from it.** A resource that *relates* others has an operation key derived from the
keys it relates: the provider guest alias is `<provider>/<share>/guest-alias`. That key is nobody's own,
so without a route to it no node could prepare the relation at all. A step claims one with
`projectsOperation`, and `mkStepPlan` admits exactly the shape

```text
<zero or more of the declaring step's dependency keys, in plan order>/<its own key>/<suffix>
```

with a non-empty separator-free suffix, claimed once across the plan and never colliding with a node's own
key. The declaring node is thus the **last** resource the key names — the only one that can perform the
relation, because every other resource the key names is already behind it in the plan. The guest alias is
claimed by the durable-share node, whose prefix carries the provider.

The interpreter registers each projection with its node, opens a gate for each in the same exclusive entry
that publishes the node's own unknown phase. A successful action settles the projections it took;
`stepExecutionTakeProjectedGate` hands out each once, and a key the plan did not place under this node
yields `Nothing`. A successful action's untaken declared projection keeps the session open. A returned
non-success or synchronous exception terminalizes all gates opened for that node before session close;
[terminal acknowledgement](lifecycle_state_model.md#sessions-fences-and-terminal-acknowledgement) owns
the complete failure and exception policy.

**Its dependencies' handles.** A prepared call's dependency snapshot consumes the dependency's `Managed`
handle, and a generative handle is never serialised (see [ownership_invariant](ownership_invariant.md)).
The interpreter opens one `ResourceCarrier scope planId` for the whole interpretation;
`carryManagedResourceSettlement` checks the managed handle and matching ownership receipt and retains
the exact durable settlement for the node's own or declared projected operation under its declaring
frame. Chain publishes those bytes before acknowledging that operation's journal outcome. Readback
does not confer publication responsibility: a dependent cannot replace a dependency's settlement.
`withCarriedManagedResource` reads one back under fresh generative indices, for this node's own key or a key
in its exact ordered plan prefix. The own key is admitted so a relation a node performs can depend on the
resource the same node just acquired without threading a generative handle through call signatures.

**Its planned resources.** `withNodeResourceOfKind` resolves the node's own planned resource or one member
of its prefix under the closed `PlannedResourceKind` relation; `withNodeObservedResource` additionally
compares the planned resource's plan digest against the descriptor's; `plannedNodeOperation` plans an
operation on the node's own resource from the same edge set the plan-level route reads; and
`withNodeGuestAliasProjection` derives the alias from the node's own declared projection.

## Single Representation: The Chain Is The Representation

A project has one lifecycle representation. `mkStepPlan` validates the authoring graph; the generative
`ProjectPlan` retains the exact configuration, resources, dependency edges, topology, descent projectors,
operation keys, and reverse policies. Rendering, forward execution, recursive catalog construction, and
teardown consume projections of that same plan. A separate list of cleanup commands is not a second plan.
Forward-child admission uses the projector installed with the finalized project; a bare plan supplies the
private default that refuses forward-child projection.

The pure reverse projection is non-authorizing. The root entry joins it to exact snapshot, lease, journal,
cursor, and command evidence. `TeardownForest` exposes closed local/descent work and preserves the opening
frame through every successor and `SubtreeSettled`. Only complete unique-root settlement yields
`DestroySettled`; Production closure additionally rechecks the live store and complete closure proof.
Unknown effects retain their recorded recovery obligation and cannot be silently treated as absent.

The reusable source contracts live in
[ProjectPlan](../../core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/ProjectPlan.hs),
[Chain](../../core/hostbootstrap-core/src/HostBootstrap/Chain.hs), and
[Teardown](../../core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Teardown.hs).
The [lifecycle state model](lifecycle_state_model.md) owns their journal, recovery, migration, and closure
relationships; it links to the actual signatures rather than maintaining another illustrative API.

Production and Harness use the common interpreter with distinct exact scopes. The test engine generates
one run configuration, acquires its protected ownership, retains its Harness plan, runs assertions, and
reverses that plan. A restart assertion closes the settled generation and reopens the same run before
readback. Generated-config cleanup requires both the recorded kernel identity and matching bytes.

The [worked-demo phase](../../DEVELOPMENT_PLAN/phase-24-worked-demo.md) records Production recursive
lifecycle, distinct automatic service exposures, concurrent signed roles, and Harness durable recreate
acceptance. The substrate acceptance phases separately record the accelerator/provider behavior they
exercise. Those dated records, rather than this guide, own test counts and host-specific evidence.

## Activated service composition

`service run` is the leaf-runtime join, not another project-plan interpreter. The platform supplies four
absolute coordinates: `HOSTBOOTSTRAP_SERVICE_ACTIVATION` names one immutable digest-addressed revision,
`HOSTBOOTSTRAP_ACTIVATION_KEY` names the independently installed public key, and
`HOSTBOOTSTRAP_AUTHORITY_STORE` names the protected store whose identity the activation retains, and
`HOSTBOOTSTRAP_SERVICE_DURABLE_ROOT` names the directory under which the engine mints the selected service's own
durable root. Kubernetes
also supplies `HOSTBOOTSTRAP_POD_UID` plus `HOSTBOOTSTRAP_CONTAINER_RESTART_COUNT`; a host service supplies
the mutually exclusive `HOSTBOOTSTRAP_SERVICE_INVOCATION_NONCE`.

The command hashes its own executable and the installer-owned role/config and private-bundle bytes. Signature,
revision identity, key equality, manifest equality, binary/config/secret measurements, concrete instance, and
protected-store origin must all agree before registry selection. The signed specification digest then authorizes
the one internal nominal reindex of the finalized registry. Selection uses only the activation's service identity
and narrowed role wire; the sibling full project config is neither opened nor passed to the handler. The
signed activation reached through the platform coordinates is therefore the whole selection and admission
gate: `service run` applies no `ServiceCommand` command-class gate and no `cluster-service`/`daemon`
leaf-kind gate, because it reads no project context to apply them to.

One `serviceProgramDefinition` packages its immutable role draft, acquisition/probe/release backend, declared
type-level effect row, payload-family backend, role codec, and `RoleParams -> ServiceProgram` handler. Plan opening
consumes the exact decoded `ValidatedServiceRequest`, retaining its config, secret, specification, and service
indices through `VerifiedServicePlacement`. `authorizeServiceEffects` can therefore mint only the authorization
for that definition's row, and `interpretServiceProgramWithReady` receives only the resource handles which the
engine acquired and probed. A lost Reserved→Consumed acknowledgment reopens that same request-indexed plan; a
different request, frame, service, instance, store, effect ceiling, or specification refuses before acquisition. The handler has the rank-2
`ProgramServiceHandler payload effects fields` type: it consumes only its selected `RoleParams` and returns
`ServiceProgram payload service effects ()`. This is the sole definition path. Selection preserves the
request and program together, and neither the registry nor its selectors expose an unrestricted IO handler.
A definition may instead be built with `serviceProgramBuilderDefinition`, which declares the role plan draft beside a
backend builder `RoleParams -> IO (ServiceResourceBackend, ServiceBackend payload)`. `withDecodedServiceProgram` runs the
builder once, after the decode and before the callback, so the acquire step can read the decoded fields and the acquire
and serve closures can share a value the builder allocated (a bound socket, for example). Signing never runs the builder:
`withSelectedServiceProgram` has no `IO` and hands its callback the declared `RolePlanDraft` only, the one fact an activation
measures. A built backend whose own draft digest differs from the declared one, or a builder that throws, refuses the role
before the lifecycle starts. `serviceProgramDefinition` is the builder that ignores its argument.
Each mutating call (`writeDurable`, `call`, `work`) is sealed in the protected store before it runs, under a
key derived from the role plan digest, the instance, and the call's ordinal in the program, and moves to `done`
or `failed` afterwards. A call found in the unknown phase under its own key is resumed rather than reissued:
a durable write is reprobed against its sealed argument digest, and a `call` or `work` is retried under the same
key. A call whose arguments differ from the digest sealed under its key refuses, and a call already `done` is not
reissued because its reply is not retained. `serve` and `readDurable` are not journaled.

Each acquisition is also durable. Before `engineAcquire` the lifecycle publishes a receipt record in the
protected store in state `unknown`; an acknowledged acquisition moves it to `owned`, a drained release deletes it,
a failed acquisition withdraws it, and a failed release rewrites it with the failure text. Each transition opens
its own protected entry, so the store-exclusive entry is never held across a project callback. A receipt's key is
`role-receipt.<group>.<member>`, with `<group>` a digest of the signed role-plan digest, frame, and service and
`<member>` a digest of the instance and resource name, so `roleReceiptSet` enumerates every instance's receipts for
one role plan, frame, and service from the store alone, which is how a successor finds the acquisitions of an
instance that was killed before Drain.

The effect row bounds which effect families a program may use and which acquired handles it may reach; it
does not bound the contents of project payloads, so a project's `ListenApp`, `CallRequest`, and
`WorkRequest` values are bounded only by the project's own types and payload-family backend.

The protected-store entry ends after that admission transaction mints the sealed plan, placement, and one-use
cursor. The runtime executes the returned lifecycle action only after releasing the global store lock. During
Serve it retains only the named service/frame liveness lease that the declared row's authorization requires
(`authorizationLeaseRequirement`, recomputed from the declared row after `authorizeServiceEffects` admitted it
against the signed ceiling); a row declaring no exclusive effect holds no generation lease even when its ceiling
would permit one, and a row outside the ceiling is refused before Prereq. Independent web and
accelerator roles can therefore share one authority store and run concurrently without weakening either their
transactional admissions or their distinct generation leases.

The worked demo obtains the image binary digest from the exact built image, projects the narrowed role wire from
the jointly finalized Production registry, and sends the canonical manifest through the authenticated child
relay. The root accepts signing only when the manifest names its admitted plan and an exact activation
placement declared by either a chart workload or an ordinary plan step. The two declaration families share one
frame namespace and one exact plan-digest/service/effect comparison; neither carries runtime measurements or a
signing handle. The child verifies the returned grant against the independently supplied key before it creates anything, then
installs it beneath the profile's shared durable root: an already-installed revision is verified in place, a
staging directory never survives a verified publish, a `.installing` file is scratch that is rewritten on every
attempt, and opening a revision checks its directory name against its manifest digest before reading any other
member. The workload receives only the immutable revision basename. Kubernetes mounts that revision read-only, mounts the
separate authority store, supplies pod UID, and reads the matching container restart count through a dedicated
pod-`get`-only service account before entering `service run`.

## Foundational Principles

Three principles keep the foundation general — design rubric, not new mechanisms:

1. **Pure representation ⟂ effectful interpreter.** The chain (and every composed artifact — a deployment
   topology, a message topology, an ML compute graph, an SPA) is a *pure declarative value*, separate from
   the interpreter that runs it. "Topology as data" and Dhall config/schema-gen are instances of this.
2. **Durable external stores are an open, pluggable set** — object store, message bus, relational
   database, …; the role contract is "stateless role + durable external stores", store kinds open.
3. **Composition is recursive / self-similar.** Descent is fractal, and a managed resource can itself be a
   `hostbootstrap`-managed *manager* — a cluster that owns and manages other clusters — deployment-as-
   business-logic at the fixpoint.

The test the L0 foundation must pass: any new consumer shape is expressible as *(pure `[Step]` chain) +
(interpreter) + (durable stores) + (steps composed across frames)* through the extension-stream merge, without
L0 changes.

## Layering

Concrete step kinds and the specific chain are layered per the
[library_hierarchy](library_hierarchy.md):

- **L0 — `hostbootstrap-core`**: the composition algebra, the Step interface, the exact current-frame Chain
  plus the recursive `project up` interpreter, the host-management step kinds, the `ensure` kind, the execution-shape taxonomy, and the
  role-lifecycle skeleton. No bus/cloud dependency.
- **L1 — `daemon-substrate`**: the business-logic step primitives (roles, declared topologies,
  batching/scheduler policy, lifecycle reconciler, the WAN-egress hydrator).
- **L2 — consumers**: their pipelines composed from L1 roles into the chain, plus cloud/IaC deploy and
  concrete RPC endpoints.

The *specific chain* a binary runs — e.g. metal → VM → container → cluster — is project logic composed
from these primitives, never baked into L0.

## See also

- [hostbootstrap_core_library](hostbootstrap_core_library.md) — the `HostBootstrap.Lift` module surface
  and the command-tree / step-extension contract.
- [binary_context_config](binary_context_config.md) — how a frame verifies its place before acting.
- [library_hierarchy](library_hierarchy.md) — the L0/L1/L2 levels and the extension-stream merge that adds step
  kinds (stream 1 = the lift chain).
- [run_models](run_models.md) — the four execution-shape names derived from the validated plan.
- [incus](../engineering/incus.md) and [cluster_lifecycle](../engineering/cluster_lifecycle.md) — the
  Incus VM frame and the fail-closed in-container cluster path.
- [harness_workflow](harness_workflow.md) — the `runMatrix` + `Seams` test engine that `test run all`
  drives, separate from the deploy chain.
- [composition_patterns](../engineering/composition_patterns.md) — the cookbook of shapes that instantiate
  this model.
- [authoring_project_binaries](../engineering/authoring_project_binaries.md) — how a consumer authors its
  additive step fragments and finalizes their `StepPlan`.
