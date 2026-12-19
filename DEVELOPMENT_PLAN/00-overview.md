# Development Plan Overview

**Status**: Authoritative source
**Supersedes**: N/A
**Referenced by**: [README.md](README.md), [development_plan_standards.md](development_plan_standards.md),
[system-components.md](system-components.md)

> **Purpose**: Explain what each phase is responsible for and why it sits where it does in the order, without
> duplicating status.

## Status authority

The [README phase table](README.md) is the sole cross-phase status source of truth. This document contains no
status roll-up and no current test count. Dated validation evidence belongs to the phase whose gate produced it.

[development_plan_standards.md](development_plan_standards.md) is the home of the plan doctrine this overview
summarizes and does not restate; a bare § letter below names one of its sections.

## The architecture these phases build

`hostbootstrap` is a Haskell `hostbootstrap-core` library plus a thin Python bootstrapper. Python asserts the
irreducible pre-binary floor, prepares the native toolchain, builds the project binary host-native, and invokes
it; it also owns the operator-invoked base-image and self-update surfaces. Haskell owns host and provider
operations, typed configuration, lifecycle, testing, service roles, and the fixed command tree
(`project`, `test`, `service`, `context`, `check-code`).

Project behaviour arrives through typed extension streams: one lifecycle chain finalized into a plan, project
configuration, test components, and service handlers. Core owns no default config values and no fixed config
type.

The project specification admits additive checks. The run owner binds expected cases, mutants and receipts
to the candidate. Test command dispatch enforces the declared full-suite selection and supports focused
repair. The service runtime proves routed E2E with its own fixture. The base publisher packages and smokes
the quality release. The worked demo independently adopts it, including its own complete documentation
suite. The final integration audit verifies the assembled source, docs and gate evidence on the same candidate.

## Why the order is what it is

The order is a **dependency layering**, not a subject-matter grouping. That distinction is the whole reason the
plan is executable in [numerical order](development_plan_standards.md#a-well-ordered-construction).
Each phase specifies its own validation inputs from the completed prefix. Consumer adoption is proved
with the consumer's gate.

The layering, bottom to top:

**Governance (0).** The complete authored contracts and plan, released policy and a standalone documentation checker with owned fixtures.

**Bootstrapping (1–2).** The Python floor runs before the binary exists (1). The core package adds the
entrypoint, Cabal inventory, tracked-artifact audit, warning policy and calibrated Haskell AST checker (2).

**The host (3).** Which executable a call names, the shape the call takes, what substrate this is, and where
durable state lives. Everything above invokes host tools, so both invocation axes close here.

**The kernel (4–6).** A durable exclusively-entered store (4); the authority chain that turns an OS fact into
an unforgeable capability (5); and the canonical quantities, opaque readiness, and ownership-indexed result
types every observation and reconciliation is expressed in (6). The last layer also supplies the
provider-neutral capacity, sizing, and storage-cordon policy foundation; it has no project-plan or provider
realization dependency.

**Configuration (7).** The scope-indexed codec, the hand-written Dhall vocabulary held equal to the codec
schemas, and the generic project specification. It sits above the kernel because a codec's scope index is what keeps a test-only secret out of
production configuration, and above authority because a harness codec requires a harness capability. Its
cordon facade adapts `Resources`/`ResourceEnvelope` to the lower opaque `ResourceBudget`, while its public
pure `Lift.Context` vocabulary describes provider targets and nested frame stacks without resolving a tool or
performing an effect.

**Host dependencies (8).** With the binary, the tool boundary, and typed config in place, the binary can
reconcile what it needs. A reconciler is a **row** over the closed host-frame table, so which hosts it
applies to, how they are named in its diagnostic, and what it installs on each are three views of one value.
This layer also folds a self-reference command through the pure context stack, resolving only the outer host
tool; it has no provider-realization or Registry dependency. It owns the one **guest bootstrap vocabulary**
as well — the ordered, separately probeable steps that establish the binary inside a frame that has never run
it, which is the one thing a frame cannot express as the binary's own typed operation.

**Lifecycle state (9–11).** One mode and one lease per project (9); versioned sessions, the single-writer
journal, and durable fences (10); and the prepare compare-and-swap that every external effect must pass (11).
Each needs the one below: a session belongs to a lease, and a prepare revalidates a session.

**The plan (12).** The step algebra and the single project plan whose forward ordering, frame descent, and
reverse effects are three projections of one value. It is above prepare because a step's action must be able to
reach a gate, and above the generic Lift because its Chain consumer dispatches the exact current-frame
projection through that lower fold.

**Crossing process boundaries (13).** The closed v1 tag vocabulary — config admission, activation signing,
recovery packages, rooted lifecycle request/response and receipt frames — plus challenge/grant handoff,
authenticated scope-first child admission, keyless relay, and the Build and Activation authorities. Above the
plan because every grant and rooted session is bound to an exact plan edge.

**Ownership (14).** The four ownership clauses, the one seam that holds them, and the platform rows
beneath it. Above prepare because a reservation is a prepared operation, and above the store because
clause 1 is the store's entry. The clauses are one transaction, so they are written once and instantiated
per platform: what a POSIX kernel and a Windows kernel differ by is the primitive each supplies, and the
clause order is a property of the types rather than of review.

**Providers and clusters (15–16).** Provider lifecycle realizations (15) that consume the target records and
renderers of the pure `Lift.Context` vocabulary (7) and the generic Lift fold (8), then the exact
cluster/direct-Colima consumers inside a declared budget (16). Above ownership because a provider operation
acquires an owned object. This layer adds the frame table's third ownership row — the one that runs a
transaction at the frame that owns the object — which is a transport rather than a third implementation,
because every frame the project reaches across a provider boundary is Linux and what executes there is the
same POSIX row. The host frame keeps its own POSIX or Windows row.

**Interpretation (17).** The recursive lifecycle command: one topology-root coordinator retains the durable
store, lease, catalog, frame journals, prepare/settle transactions, and receipts while long-lived storeless
frame executors run root-selected local work and unwind child-first. Above handoff and clusters because it
consumes the authenticated rooted wire and descends through both. Its own gate is host-static and uses real
local child processes; the worked consumer later owns the live provider/cluster confirmation.

**Recovery (18).** Acting on every durable record the phases below wrote. Above interpretation because
recovering an interrupted run means resuming or reversing an interpretation.

**The test surface (19–20).** The harness that makes a test run an exclusively owned transaction (19), and the
`test`/`context` grammar over it (20). Above recovery because a run's first act is to sweep its predecessors.

**Reusable algebras and the service surface (21–22).** Scope-indexed reachability, proof-gated delivery, and
the opaque role phase machine (21); then the fixed `service` command that adopts them (22).

**Publication (23).** The rolling native base image and the opportunistic warm store. The Python and core
preflight and the publisher's compatibility consumer prove the native publication and pull.

**The consumer (24).** The worked demo — the real application that proves the library composes, including
delivery of the reusable build-authority protocol to its actual command/Dockerfile gate and the terminal live
Production/Harness confirmation of the recursive lifecycle command. It is the last constructive phase because
a consumer depends on everything.

**Reconciliation (25).** The full source-conformance audit with the already adopted documentation rules. It is the last baseline phase
because its subject is every phase below it, and it precedes the acceptance phases because its guards are
source: landing them after a hardware run would expire that run's evidence.

**Acceptance (26–28).** The baseline remains one universal `linux-cpu` execution substrate on every host:
native on Linux, Lima/Colima-backed on Apple Silicon, and WSL2-backed on Windows. Three terminal phases
accept the additional Apple-host, NVIDIA-acceleration, and Windows-host realization behavior on real
hardware, one phase per gate hardware set — an Apple Silicon Mac, an x86_64 Linux machine with an NVIDIA
GPU, and an x86_64 Windows machine with an NVIDIA GPU — and they do not define three competing project
substrates. Each confirms the already-built universal contract through its provider, adds only
realization-specific pieces, including the code only its hardware can build or exercise, and runs the host
static gate on the gate hosts its own machine produces. That is how the claim that the sources § N builds
host-native everywhere do in fact build and self-test on every supported gate host family is confirmed,
without a phase of its own and without any phase needing a second machine (§ II, § JJ). Each gate-host
family's run is independent evidence from an independent machine, so each is recorded as its own dated
`**Gate evidence**` row in the phase that owns that machine.

## Dependency edges worth naming

Most phases depend simply on their predecessor. The list below names every phase with an edge that reaches
further back, plus every phase after the worked demo, and each edge reaches only *backwards*:

- **9** depends on authority (5) and configuration (7): a profile opener needs both a verified root and a
  scope-correct codec.
- **12** depends on authority (5), configuration (7), the generic Lift (8), modes and leases (9), and prepare
  (11): a plan is built from a finalized scope-indexed specification, its root binds an installed identity
  and a lease, its Chain dispatches through the Lift, and every step's action reaches a prepared gate.
- **14** depends on host tools (3), the store (4), and prepare (11): the platform rows act through the
  closed effect vocabulary, clause 1 is the store's entry, and a reservation is a prepared operation.
- **15** depends on the reconcilers (8), the plan (12), handoff (13), and ownership (14): a provider is
  ensured before use, its resources are plan-owned projections, its frame-local ownership transaction
  crosses through the frame-child entry, and its operations acquire owned objects.
- **16** depends on the plan (12), ownership (14), and providers (15): the cluster wall is the generic
  plan-indexed budget boundary, cluster objects are held through the ownership seam, and a cluster runs on a
  provider.
- **17** depends on handoff (13) and clusters (16).
- **21** depends on clusters (16) and the recursive lifecycle command (17) rather than on the test surface,
  because reachability is a property of the cluster's frames.
- **22** depends on the `test`/`context` semantics (20) as well as composition (21).
- **24** depends on clusters (16), the recursive lifecycle command (17), the service runtime (22), and
  publication (23): its terminal live gate is the first real worked-consumer confirmation of the
  host-static recursive interpreter.
- **25** depends on the worked demo (24) only; no acceptance phase depends on it either.
- **26**, **27**, and **28** each depend on the worked demo (24), and 26 also on publication (23) because it
  runs the native arm64 base publisher; no phase depends on any of them: each confirms the demo's universal
  contract and its own realization on real hardware. None of them is a dependency on every phase: the *covers*
  set of each is the host-portable source, so any source change expires its claim, but that is an evidence relation
  rather than a `Depends on` edge.

Each phase header's `**Depends on**` field is the authority for its own edges; the list above names every
edge that skips a predecessor, and every edge of the phases after the worked demo, with why it exists, and
never a different set.

## Non-goals

- Git history remains user-controlled.
- The Python bootstrapper does not become a second lifecycle or configuration implementation.
- A mutable base tag, an unpublished local image, a test count, or a run on another substrate is not substitute
  evidence.
- Definition-only exports and aspirational integration modes are not retained as supported API.
