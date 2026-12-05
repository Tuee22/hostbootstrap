# Execution-Shape Taxonomy

**Status**: Authoritative source
**Supersedes**: N/A
**Referenced by**: [documents index](../README.md), [composition methodology](composition_methodology.md), [test harness and run ownership phase](../../DEVELOPMENT_PLAN/phase-19-test-harness-and-run-ownership.md)

> **Purpose**: Define four useful names for behavior already expressed by lifecycle steps while
> preserving the project chain as the sole executable representation.

## TL;DR

- `OneShot`, `HostNative`, `HostDaemon`, and `Cluster` are useful names for four execution shapes.
- They are documentation/reporting labels, not Haskell dispatch values or Dhall configuration.
- One admitted `ProjectPlan scope specDigest planId configId cfg` is the public Chain representation.
  `StepPlan` remains its opaque authoring and validation input, not a public execution boundary.

## Current Status

No detached Haskell selector, selector-only topology/key type, or configurable Dhall execution union exists.
The `ContextKind` union a binary context carries records which frame a process occupies; it is not an
execution-shape selector (see [The Four Names](#the-four-names)). A substring test in `HarnessSpec`
refuses four selector tokens in `HostBootstrap.Harness` and one selector `let` binding in
`Core.dhall` (see [Single-representation guard](#single-representation-guard)).

The real demo path contributes
`demoChainFor :: Substrate -> CanonicalProjectRoot scope rootId -> ProjectConfig scope -> [Step]`. Plan
admission validates that authored sequence and retains it as the exact non-empty `forward` projection of
one `ProjectPlan`. Public `HostBootstrap.Chain.renderChain` renders that full projection, while
`runChainFromFrameWithDescentFailure`, the root-coordinator descent interpreter that `LifecycleEntry`
drives, interprets only its non-empty current-frame segment. No project or test config carries a second
execution-mode literal.

`HostBootstrap.Chain` exports no argument-vector descent: the interpreter that launched the binary's own
`project up` at a descent, and the renderer of that vector, were deleted, and the root coordinator is the only
descent route. `ChainSpec` pins that the export list carries none of them and that neither `Chain` nor `Command`
can launch an argument-vector descent. [The recursive-lifecycle-command
phase](../../DEVELOPMENT_PLAN/phase-17-recursive-lifecycle-command.md) closed that deletion.

Production dispatch retains or reconstructs one exact `ProjectPlan` and uses it for dry rendering and
snapshot persistence/binding. Effectful root Up then admits the root-refined lifecycle context and enters the
Cabal-private `LifecycleEntry` producer/fixed interpreter, which alone derives the journal/current cursor,
calls generic `authorizeRootProject`, and reaches the lower public Chain. Its reverse verbs derive work
from that same exact representation. Harness does the same inside each generated-config ownership
bracket: it admits one `ProjectPlan (Harness projectId runId) ...`, packages that plan's fixed root-Up entry
interpreter and reverse action in an opaque `HarnessLifecycle`, and lets the engine invoke those actions
directly. No Harness lifecycle action
re-enters the CLI or a Production plan. These are call-site boundaries around one authored graph, not
alternate execution selectors. Nested lifecycle entry authenticates the exact root-selected catalog edge
and executes only its signed prepared grants. `project down` and `project destroy` cross each declared
descent child-first through the authenticated reverse-child protocol: the root opens the plan's teardown
forest once, and a parent advances only on the `SubtreeSettled` value its child's signed close produces.
[Composition methodology](composition_methodology.md#the-recursive-project-up-interpreter) is the
canonical home for that traversal, which
[the recursive-lifecycle-command phase](../../DEVELOPMENT_PLAN/phase-17-recursive-lifecycle-command.md)
owns.

The [step-algebra-and-project-plan phase](../../DEVELOPMENT_PLAN/phase-12-step-algebra-and-project-plan.md)
owns the common plan/Chain foundation and Production command call site. The
[test-harness-and-run-ownership phase](../../DEVELOPMENT_PLAN/phase-19-test-harness-and-run-ownership.md)
owns the Harness command consumer and assertion engine.

Current status and cleanup ownership live in
[the development-plan index](../../DEVELOPMENT_PLAN/README.md).

## The Four Names

| Name | Execution shape | Current concrete examples |
|---|---|---|
| `OneShot` | A bounded container invocation that exits | container/build lifecycle steps that terminate |
| `HostNative` | A host-native binary is built and executed on that host | the Python bootstrap handoff and host worker builds |
| `HostDaemon` | A long-running service/daemon process | config-selected `service run`, in a pod or host placement |
| `Cluster` | A kind/nvkind cluster plus deployed workloads | `deploy-kind`/`deploy-chart` and demo workload steps |

This table is a taxonomy. It does not imply that a separate value controls those paths.

The four names are not `ContextKind` values. `ContextKind`, in
[`Context`](../../core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Context.hs), is the binary-context field that
records which topology frame a process occupies. A parent derives it when it writes a child's context
(`deriveOneShotContext`, `deriveHostDaemonContext`, `deriveClusterDaemonContext`, `deriveServiceContext`),
`validateContext` refuses a context whose kind differs from its current topology frame's kind, and the
command gate reads it: `service run`, for example, requires a `ClusterService` or `Daemon` leaf. It
chooses no work; the chain still decides what runs. The names relate to it as follows:

| Name | Corresponding `ContextKind` |
|---|---|
| `OneShot` | `OneShotJob`; an `ImageBuildContainer` frame is also a bounded container |
| `HostNative` | `HostOrchestrator`, or `VMOrchestrator` inside a provider guest |
| `HostDaemon` | the two `service run` leaves: `Daemon` on the host provider, or `ClusterService`/`Daemon` under the Kubernetes provider |
| `Cluster` | none: the cluster is not a process frame, and its workloads run as `ClusterService` or `Daemon` frames |

## Single-Representation Rule

`StepPlan` validates the authored graph: `mkStepPlan` takes a step list and returns a `StepPlan` or a `StepPlanError`.

Admission then binds that graph to the exact scope, specification, configuration, root, and generative plan
identity. The public forward representation is `forward`, the non-empty projection of planned steps that one `ProjectPlan`
exposes. The signatures live in
[`HostBootstrap.Step`](../../core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Step.hs) and
[`HostBootstrap.ProjectPlan`](../../core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/ProjectPlan.hs).

The plan's rows determine:

- exact contiguous frame segments, descent order, and each frame's declared descent context (provider
  handoff plus child-config payload);
- whether work is host-native, containerized, daemonized, or clustered;
- the order in which those operations run.

Each `PlannedStep` retains the admitted node identity, frame, operation key, ordered dependency prefix,
projected operations, and action. Plan-owned resource and edge projections retain the same `scope` and
`planId`. Execution therefore derives these values from the admitted plan rather than asking a caller to
reconstruct a node or supply a parallel resource selection.

A second configurable execution selector could contradict those facts. For example, a Dhall value
could say `Cluster` while the chain contains only a one-shot container, or a detached classifier could
say `HostNative` while the interpreter still executes a container step. Keeping both values would
violate the single-representation contract.

Raw step and plan constructors are hidden. `mkStepPlan` returns a
[`StepPlanError`](../../core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Step.hs) before effects for each of
these rejection classes:

| Class | Constructors |
|---|---|
| Empty plan, frame id, or label | `EmptyStepPlan`, `EmptyFrameId`, `EmptyStepLabel` |
| Identity and labels | `DuplicateStepIdentities`, `ConflictingFrameLabels` |
| Frame contiguity | `NonContiguousFrameReturn` |
| Post-handoff suffix that does not unwind from deeper participating frames toward the root | `PostHandoffBeforeDescentComplete`, `PostHandoffForUnknownFrame`, `PostHandoffOutOfDescentOrder` |
| Exactly one descent per frame but the innermost, none on a post-handoff step | `MissingFrameDescent`, `DuplicateFrameDescent`, `DescentFromInnermostFrame`, `DescentOnPostHandoffStep` |
| At most one reverse per step, none on a preserved step | `DuplicateStepReverse`, `ReverseOnPreservedStep` |
| Projected operations live under their declaring node and are claimed once | `ProjectionOutsideStep`, `DuplicateProjectedOperation` |
| A step declares at most one provider-resource placement, and a placement at the immediate child needs the step's frame to have exactly one descent | `DuplicateProviderResourceDeclaration`, `ProviderResourceChildWithoutUniqueDescent` |

`renderChain` consumes the full `forward` projection of the admitted `ProjectPlan`; it neither opens a
second plan nor reads the hidden raw step representation.

`runChainFromFrameWithDescentFailure` consumes that same `ProjectPlan`, a matching
`CommandAuthority scope planId frame brokerGeneration VerbUp ExecutePhase`, a matching
`LifecycleCursor scope planId frame brokerGeneration VerbUp ExecutePhase`, and the root coordinator's
descent callback, which receives the exact parent and child frame names and the plan-owned lift context.
On failure it returns the failure together with the operations whose durable gates were published before
it stopped. The private entry policy checks the retained store and acquisition origins, frame agreement
and admitted-topology membership before opening durable state. Verb and phase are fixed by the entry's
types. [Binary-context admission](binary_context_config.md) owns the complete evidence-join contract.
It then selects a `NonEmpty` current-frame node segment and keeps the same plan indices
through execution descriptors, prepared operations, and the resource carrier. A step action's raw
`StepObservation` remains non-authorizing and plan-independent; `runPlannedStep` immediately wraps it
under the projected scope, plan, and configuration indices as opaque nominal
`PlannedStepObservation scope planId configId`, which is what Chain classifies, reports, and settles. The
authority's retained broker epoch and invocation identity name the operation session; the interpreter
allocates neither a second broker generation nor a caller-selected command identity. Every protected
entry also rereads the cursor's exact acquisition source and current durable row under that same entry;
an Execute cursor advanced to Teardown cannot authorize a later session, prepare, settlement, or close.
Recursive handoff derives the next frame and lift context from this plan's `DerivedTopology`, rather than
from a caller-supplied frame graph.

Definite callback failures terminalize all of that node's opened gates and close its exact session.
Chain preserves the original synchronous exception type; the root entry owns operator rendering.
[Terminal acknowledgement](lifecycle_state_model.md#sessions-fences-and-terminal-acknowledgement)
defines the successful and failed settlement paths and secondary-failure context.

Each node publishes settlements for its own and declared projected operations. Dependency readback
retains the owning node's settlement; the [ownership invariant](ownership_invariant.md) defines that
carrier boundary and the declaring frame used by canonical records.

The taxonomy therefore treats the four names as derived documentation/reporting labels, not configuration
or a second dispatch input:

```text
cfg + detected substrate
        │
        ▼
one admitted ProjectPlan
        │
        ├─ renderer consumes the complete forward projection
        └─ interpreter consumes its authorized current-frame projection
```

If a future typed classifier is needed, it must consume the exact plan the interpreter will execute and
return a non-authoritative view. It must not independently choose behavior.

## Launch Channel Shape

A descent edge adds one execution-shape fact the four names above do not carry: whether the argument
vector is the Docker container shape with `-i`. Every provider receives the protocol through piped standard
input; VM shapes do not require Docker's flag. A descent edge is a single lift layer. A composed route, which the rooted reverse
coordinator uses to reach a descendant below its immediate child, keeps each layer's closed checks,
admits a container only as its terminal layer, and takes its channel from that terminal layer.

That fact is a two-case `ChannelInteractivity` — `InteractiveChannel` or `NoninteractiveChannel` — on the
Cabal-private `LifecycleProcessRoute`, and the results that carry it from the closed argument grammar to
the sealed route are named types rather than anonymous tuples. Beside them, admitted text leaves that
grammar as `ValidatedArgument`, and an admitted absolute delimiter-free path as `ValidatedPath`, so
"this text passed the grammar" is a property of the value a renderer receives rather than of the order
in which two functions were called. Like the four names, none of this is a configuration input or a
second dispatch selector: the route is derived from a catalog-admitted package, and the distinction
names a rendering the plan cannot influence. The process owner borrows only the tool and vector and pipes
standard input for every provider.

The route's host tool is resolved to an absolute path before anything is spawned, so a bare command name
cannot be executed even if one reached the argument vector. That resolution reads the typed host
configuration first and re-measures the host only when the configuration has no entry for the tool,
because the configuration is measured once at the start of an invocation and the chain's own `ensure`
step may install the provider partway through it. On a host that already has its provider the two
answers are the same; on a pristine host only the second one exists. Neither branch can produce a
relative or bare path, so the rule the resolution exists to hold is unaffected by which one answers.

## Service And Daemon Shape

`service run` is a leaf process, not a second orchestrator. The finalized project specification binds a
closed typed registry to the full config codec under one `specDigest`. Each definition contains one
typed structural projection, reflected `RoleCodec`, and handler; there is no arbitrary string selector.
Core checks the primary context is a `ClusterService`/`Daemon` leaf, canonically verifies one sibling
snapshot, mints an opaque typed request, and closes the handler over only that role's fields plus a safe
framework view. Demo handlers do not reopen the sibling config.

- An in-cluster service or daemon receives a projected ConfigMap and runs inside the controller-owned
  pod.
- A host daemon receives a host-resident projected config and is started/stopped by the surrounding
  project lifecycle.
- There is no `service down`; `project down`/`destroy` own the enclosing lifecycle.

The demo accelerator uses both placements depending on substrate. Its placement follows the configured
service and lifecycle steps; the per-substrate placement is canonical in
[accelerator daemon](../engineering/accelerator_daemon.md#substrate-matrix).

The [service-runtime phase](../../DEVELOPMENT_PLAN/phase-22-service-runtime.md) owns this boundary, and
no raw handler action survives it. A validated
parent projects only a role-specific descriptive wire; the child verifies those exact mounted bytes
through the same finalized runtime spec and a separate verified secret bundle, then locally constructs
`ValidatedServiceRequest specDigest configId secretDigest fields service` under a fresh `configId`. The request inseparably contains
`RoleParams specDigest configId secretDigest fields service` filtered from the codec's hidden field row.
`withDecodedServiceProgram` selects the matching `FinalizedServiceDefinition` out of the
`FinalizedServiceRegistry` and hands its closed `ServiceProgram` handler to a continuation together with
the declared effect row and the resource draft. `withRuntimeRolePlanForRequest` then binds that request
to a `RolePlan scope specDigest planId configId secretDigest frame revision instanceId` and a
`VerifiedServicePlacement scope specDigest planId frame revision instanceId service permittedEffects`;
the placement is what proves the program's exact effect row is authorized, through
`authorizeServiceEffects` and the one-use workload-instance admission. The mounted wire contains
mandatory `FrameworkValidation` fields plus fields visible to that service; the handler's narrower
`RoleParams` contains only the latter. Framework-only metadata therefore cannot enter the payload, and
plan/build/deploy-only fields cross neither boundary. The handler receives neither the full config nor
raw `IO`/config-read capability. Before any acquisition, the one-use `withRoleLifecycleAdmission`
compare-and-swap binds the measured process instance; a later Serve reservation prevents duplicate
handler start. The phase eliminators are not exposed: the core-owned engine
`runRoleLifecycle` consumes that plan, that placement, a one-use
`RoleCursor scope planId frame instanceId PrereqPhase`, and the project's `RoleEngine` callbacks, and
its sole public result is a `RoleExitReport`. The engine consumes the cursor once and then runs Prereq,
Acquire, Ready, Serve, Drain, and Exit internally; the report's `exitTurnedAtPhase` names the `RolePhase`
at which the role turned around. Four exits happen before any acquisition and report no resources: a
cursor already consumed, a role plan from a different protected store, an unavailable or already-held
exclusive generation lease, and a refused prerequisite. Once acquisition begins, Drain is the sole route
to Exit. A failed or unknown acquisition, a failed readiness probe, and each of the three
`RoleServeOutcome` cases — `ServeCompleted`, `ServeFailed`, and `ServeShutdown` — enter Drain, which
attempts every independent release while aggregating failures. Serve cannot expose bind/spawn to a
handler. A restartable worker instead uses a
stable ready supervisor handle; only a prepared core transition may replace and reprobe its child.
Mutating effects first seal the exact target/arguments behind an operation key and call digest, then
require a matching prepared journal value minted from a Ready session and the retained live lease/fence.
The adapter receives that sealed call only through the prepared value and returns an indexed advance.
Prepare rejection/unknown and call-outcome unknown retain the sole session/resource package in typed
Drain/recovery states; only exact full-lineage reprobe can authorize same-key retry. A serve result cannot
be observed on a path that skips drain.

## Harness Relationship

The harness drives the real project lifecycle:

```text
own and generate run config
  -> interpret exact Harness plan forward
  -> assert compiled cases
  -> interpret that plan's reverse projection
  -> close only from settled-destroy evidence
```

It does not need a separate run-model dispatch to bring up a parallel test topology. `TestSuite` contains
only safety and assertion behavior; the private lifecycle constructor is available to the command and core
test components, not to downstream projects. A case that declares `AssertAcrossRestart` (the demo's
`durable-readback`, for example) spans a restart, while the engine owns the intermediate destroy, fresh
invocation generation, exact rebind, and second forward. The detailed authority path is documented in [harness workflow](harness_workflow.md).

## Single-representation guard

The source/API boundary admits no runtime selector or selector-only topology/key surface, and `Core.dhall`
contains no execution-shape union. The guard is the `HarnessSpec` case "the harness and Core.dhall contain
no parallel execution selector": it reads `HostBootstrap.Harness` and `Core.dhall` and fails if either
contains the run-model selector's tokens (two run-model data declarations, a run-model selector function,
and a topology data declaration in the Haskell module; a run-model `let` binding in the Dhall file). It is a tripwire for those names in those
two files; a selector under another name, or in another module or Dhall file, would pass it.

## Validation

- A source test refuses the run-model selector's declaration tokens in `HostBootstrap.Harness` and
  `Core.dhall` (see [Single-representation guard](#single-representation-guard)).
- Plan/interpreter tests prove each supported topology is expressed by concrete steps, the full exact
  projection is rendered, and an authority/cursor-matched current-frame projection is executed.
- Production and Harness dispatch have no alternate plan/interpreter boundary. Harness retains one exact
  plan through generated-config ownership, and public Chain remains exact-plan-only.
- The Haskell quality gate and documentation validator pass.

## See Also

- [composition methodology](composition_methodology.md) — the current exact plan projections and chain
  ordering.
- [harness workflow](harness_workflow.md) — the test transaction and its current gaps.
- [cluster lifecycle](../engineering/cluster_lifecycle.md) — concrete kind/nvkind operations.
- [build and run model](build_and_run_model.md) — host-native and container build paths.
