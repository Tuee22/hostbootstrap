# Generic Project Model

**Status**: Authoritative source
**Supersedes**: N/A
**Referenced by**: [hostbootstrap_core_library.md](hostbootstrap_core_library.md), [harness_workflow.md](harness_workflow.md), [../engineering/schema.md](../engineering/schema.md), [../engineering/secrets.md](../engineering/secrets.md), [Dhall configuration and project model phase](../../DEVELOPMENT_PLAN/phase-7-dhall-configuration-and-project-model.md)

> **Purpose**: Define `hostbootstrap-core` as a fully generic library with no hardcoded defaults,
> parameterized over a project's own scope-indexed config family; define the single restricted
> `psAssemble` boundary used by Production init and Harness generation; define the opaque finalized
> project/step/role-codec boundary; and distinguish those implemented root-local identities from later
> child-handoff and receipt-driven lifecycle contracts.

## TL;DR

- `hostbootstrap-core` is a **library of pure shapes + the lift algebra + the harness**. It owns **no
  default config values** and **no fixed config type** — the project supplies both.
- The finalized extension contract is opaque `ProjectSpec cfg tcfg`, generic over the project's config family
  `cfg :: Type -> Type` (its `<project>.dhall`) and test-config type `tcfg` (its
  `<project>.test.dhall`). `ProjectCfg cfg` has three methods: `withProductionProjectCodec` and
  `withHarnessProjectCodec` install the identity-generative Production and authority-closed Harness
  `ProjectCodec`s, and `cfgContext` is the universal field accessor core uses. Optional domain interfaces
  add pure projections of retained configuration: `BudgetCfg` supplies the resource envelope read by
  plan-owned budget admission, as defined in [resource budgeting](../engineering/resource_budgeting.md).
  A scope-polymorphic closed typed
  service registry is jointly finalized with the full codec under one canonical `specDigest`; each opaque
  `RoleCodec` reflects a wire containing mandatory `FrameworkValidation` plus only that service's fields.
  Deployment projects the role wire: `withSelectedServiceProgram` runs each definition's structural
  projection over an admitted config and requires exactly one match. `service run` never reads the
  sibling `<project>.dhall`. It verifies the signed service activation, selects the definition that
  activation names, decodes the activation's narrowed role wire through the matching `RoleCodec`
  (`runInstalledServiceProgram` → `withDecodedServiceProgram`), and gives the handler only its typed
  `RoleParams`; neither a caller-chosen selector nor the full `cfg` reaches the handler. Effect-indexed,
  one-use execution through `runRoleLifecycle` is owned by the
  [service-runtime phase](../../DEVELOPMENT_PLAN/phase-22-service-runtime.md).
- `psAssemble` is the sole project-config default-bearing assembler. Its closed request distinguishes
  Production init from one exact generative Harness run, and its restricted effect permits only
  declared reads. `psTestInit` separately constructs the project's `tcfg`; the demo's Web ports and
  accelerator timeout are explicit assembled fields preserved through child projection, with no fallback
  literals or duplicated optional service payload.
- Raw `ProjectSpec`, `Step`, `StepKind`, `ProjectStepId`, role-request, and role-parameter constructors
  are hidden. Builder contributions append; every step carries its own descent and reverse effect, so
  there is no lifecycle slot beside the plan.
  `mkStepPlan` preserves exact declaration order and rejects empty plans, duplicate typed
  identities, conflicting frame labels, non-contiguous `A → B → A` returns, a post-handoff suffix that
  does not unwind deepest participating frame first, and any frame that does not declare exactly one
  descent (none, for the innermost) before any admitted project plan is returned. The one exception is a
  declared empty terminal child: `declaresEmptyChildFrame` on the innermost step-bearing frame's descending
  step names a frame with no step, which the plan digest binds and the topology places last with no node and
  no descent; it is refused on any other step, twice, without a descent, or under a reused identity.
  A step may carry one plan-bound, read-only `RecoveryObserver` whose identity and revision the plan digest binds.
  Its check sees only the step's own operation and frame; its bound result is admitted only against that admitted
  step and observer revision, and an absence counts only when the observer declares that no delayed effect can
  land.
  `Step.isPostHandoffStep` exhaustively classifies every core and project step kind. Validation and frame
  partitioning use it directly; the plan facade applies it to its retained raw step, so interpretation
  and validation share one decision. A new step kind requires a classification before the warning-clean
  library builds.
- `<project>.test.dhall` is a **thin override**; `TestCfg` validates the executable cases and pure
  `VariantDraft`s into an opaque total `TestMatrix`. The harness **generates** each run's `<project>.dhall`
  through the scope-aware restricted assembler, retains one exact Harness-scoped `ProjectPlan`, and drives
  the hidden fixed root-Up entry plus exact reverse boundary. The entry alone reaches the lower Chain; the
  five-field `TestSuite` is assertion-only.
  The generated config is unlinked only when its re-observed kernel identity **and** its re-read payload
  both still match the run's record; anything else remains in place and is reported. The check and the
  unlink run inside the run's `ProtectedSession`, which serializes them against every other run; a
  writer outside any run (an operator editing the file) that changes the bytes between the re-read and
  the unlink is outside the guarantee, because the check is not an atomic compare-and-delete. That guard is
  `HostBootstrap.Harness.GeneratedConfig`, which holds all four § EE ownership clauses over the file rather
  than relying on a cooperative pathname sidecar. Restart-spanning cases run their two assertion phases around
  an engine-owned settled reverse, protected invocation rotation, exact snapshot rebind, and second forward;
  the assertion surface receives no lifecycle authority.
- `SecretRef scope` carries references rather than raw secret `Text`, and core never resolves secrets.
  `testPlaintextSecret` requires exact `HarnessConfigAuthority projectId runId` and builds the hidden
  `ScopedTestPlaintext` constructor; the Production schema has no plaintext constructor. Root assembly is scope-safe now, and authenticated config refinement can produce
  exact `ChildPlanAuthority`. The standalone `AuthenticatedRootScope` signer/verifier is implemented in the
  Handoff facade and adopted by the unchanged four-field Offer plus private Relay/Receiver. The recursive
  catalog, rooted recovery carrier, and storeless child execution are owned by the lifecycle phases.

## Current Status

The generic scope-indexed config boundary, typed test-matrix foundation, and opaque project/step/service
specification are implemented. `hostbootstrap-core` owns no
`defaultResources` / `defaultDeployConfig` / `defaultProjectConfig` and no fixed `ProjectConfig` type;
projects finalize `ProjectSpec cfg tcfg` from additive builder contributions, one
`psAssemble`, and `psTestInit`. Production commands
open the executable-verified `InstalledProjectIdentity projectId` once and accept only
`cfg (Production projectId)`. Each selected test variant retains that same project identity and opens a fresh Harness authority,
assembles only `cfg (Harness projectId runId)`, validates it through the matching mapped codec, writes
that run's `<project>.dhall`, admits one exact Harness plan, interprets it forward and reverse directly,
then removes the generated config only when both its recorded kernel identity and its recorded payload
still match. Project and core step
identities are disjoint. Production
dispatch admits the authored `StepPlan` into one exact `ProjectPlan`, retaining or reconstructing that
value across rendering and persistence/binding. Its root-Up path then passes the root-refined lifecycle
context through the Cabal-private `LifecycleEntry` producer/fixed interpreter, which derives journal/cursor
admission, calls generic `authorizeRootProject`, and alone reaches public Chain. Current-frame reverse
projection remains on the same plan. Harness uses those same common boundaries under the distinct
`Harness projectId runId` scope and never self-invokes a Production lifecycle. Typed service definitions bind projection, role codec, and handler
without a separately supplied selector. Validated opaque `CaseId`/`VariantId` values, pure
`VariantDraft`s, and the total non-empty matrix relation are the sole result representation. Rejected
concrete-config and pre-existing-config alternatives are explained in
[design rationale](../../DEVELOPMENT_PLAN/rationale.md). The canonical
contract statement is [development_plan_standards.md § BB](../../DEVELOPMENT_PLAN/development_plan_standards.md).

The public `KnownScopeKind scope` class supplies `scopeKindOf`: `Production projectId` maps to
`ProductionScope`, and `Harness projectId runId` maps to `HarnessScope`. This descriptive tag follows
the scope index and carries no authority. `frameworkEnvelopeCodec` takes the retained codec alone and
derives the envelope's tag through this class; sibling-config gates use the same factory. Project
finalization's separate explicit scope-tag adoption remains with the
[recursive-lifecycle-command phase](../../DEVELOPMENT_PLAN/phase-17-recursive-lifecycle-command.md).

Project lifecycle and `check-code` sibling reads first use `inspectConfigWireKind` to inspect the
descriptive framework record. A positively decoded `ServiceRoleWire` declaration is refused before the
full-config decoder or command callback runs. A full project wire carries no framework record; absent or
malformed declarations leave that input to the full decoder and preserve its diagnostic.

The full-config route uses `FrameworkEnvelopeCodec`, which retains the existing scoped `ProjectCodec`,
its specification digest, and the scope-derived tag. `decodeFrameworkEnvelopeWithSettings` delegates to
that retained codec with the same source and import-root settings used for classification. This staged
selection changes which decoder receives a wire; it supplies no authority from the descriptive record.

The recursive coordinator extends this finalized-project boundary without giving a child durable authority. A real
project installs `addForwardChildPlan` exactly once; the exact `FinalizedProjectSpec` retains that
scope-polymorphic projector and the bare default refuses. Its parent and child frame identifiers use distinct
`ParentFrameId` and `ChildFrameId` types, so a projector cannot exchange their roles. Cabal-hidden
`withFinalizedForwardChildProjectionKernel` invokes only the retained projector, canonically validates the
projected configuration through the exact finalized codec, discards the wire, and supplies only the target
descriptor/path, exact `ValidatedConfig`, and opaque `StepPlan` to a fixed callback. The existing hidden
catalog-admitted package retains the exact `HandoffBindingInput`, exposes no live binding or
caller-polymorphic result, and grants no runtime authority.
The core test fixture supplies a minimal project config for generic machinery; the demo separately tests its
own refined schema. Fixture initialization uses `failConfigAssembly` for an incompatible role combination,
so the command reports the refusal before publishing a configuration file.
The private finalized-plan owner supplies the bare default refusal; the CLI uses that same function when
constructing the bare plan. A real one-layer catalog admission exercises the projector retained by the
finalized project before the first effect.
Specification-index source guards scan each production implementation root, preserve constructor-export
syntax, and check the contents of reviewed public module re-exports when looking for hidden authorities.

Canonical snapshot data and the opaque stable reporting wrapper share one production private
`HostBootstrap.Lifecycle.Snapshot.Core` representation. The plan kernel still owns admission and canonical
encoding/decoding, and the public facade exposes the opaque reporting view. Package tests open that same
private wrapper on a genuinely admitted plan to obtain its retained canonical writer input. This preserves
the actual bytes and digest without adding a public reader or recreating an opaque input from raw fields.

The [recursive lifecycle command
phase](../../DEVELOPMENT_PLAN/phase-17-recursive-lifecycle-command.md) makes the root coordinator recursively
run that projection for every reachable frame before any remote effect, admitting the canonical config bytes,
separate config/payload digests, target plan digest, ancestry edge, and projected node keys into one
`RootedPlanCatalog`. A child independently rebuilds its narrowed config and plan, then exact-matches those
values and its `ChildPlanAuthority` against the catalog coordinates before the Cabal-private boundary admits a
storeless `FrameExecutor`. The root alone owns the protected store, journals, prepared transitions,
settlement, and receipts; the executor compares root-signed node grants, runs only the named local effect, and
returns a bounded observation.

The [worked demo phase](../../DEVELOPMENT_PLAN/phase-24-worked-demo.md) installs the demo projector. Its
provider choice derives from retained topology: Incus builds the Linux-CPU child graph, Lima/WSL2 build the
common VM-backed graph, and the direct edge builds the direct graph. VM/container configs share one canonical
newline-terminated rendering helper. Exact catalog admission also retains the special direct-edge durable-path
rebase only when the ancestry edge, image, arguments, remove policy, socket, target, read-only flag, and
configuration delivery all match. Descriptive `Text`, `LiftContext`, executable, route, or durable-path values
alone prove none of those joins.

## What is universal versus project-defined

The genuinely universal core is **not** the config record — it is the compositional lift and the test
engine:

| Universal (`hostbootstrap-core` owns) | Project-defined (the consumer owns) |
|---|---|
| `BinaryContext`, `ContextKind`, `ProviderKind`, `Capability` — the pure context shape | The scope-indexed config family `cfg` (its `<project>.dhall`) and test-config type `tcfg` |
| `childContext` / opaque `Step` and validated `StepPlan` — the lift algebra | The single restricted `psAssemble`, separate `psTestInit`, and project-owned typed role projections |
| `runMatrix` / the harness engine, generic `.test_data` helper, safety preconditions | The chain `cfg -> [Step]`, the providers, the resource/VM budget (if any) |
| Validated `CaseId`/`VariantId`, opaque `TestMatrix`, pure `VariantDraft`, and the harness engine | Executable case handlers, `TestCfg` matrix projection, and project-owned draft assembly |
| Scope-indexed `SecretRef`, Production/Harness wire vocabulary, root-local codec validation, common framework envelope, and opaque role requests (no resolution) | How secrets resolve (Vault, prompts, env), which declared assembly input supplies test fixtures, and each service's typed fields/handler |

The resource budget, and the VM sizing and node [cordon](../README.md#glossary) (glossary sense: the
applied resource wall) derived from it, are a **provider** concern carried by a project's `cfg` — not a field
every consumer config must have. A secrets-strict, RKE2/EKS-sized consumer (`~/prodbox`) carries no VM
budget at all; the demo carries `Resources { cpu, memory, storage }`.

A field a project's workload reads and renders is likewise a field of **its own** `cfg`, never a core
slot. The demo's `cfg` carries a mandatory `message : Text` (its `psAssemble` default
`"Hello, world!"`). The current flow is:

```text
parent/locally admitted ValidatedConfig scope specDigest configId (cfg scope)
  → deployment: withSelectedServiceProgram (exactly one projection returns Just WebRoleFields)
  → narrowed RuntimeRoleWire fields + signed activation revision (ConfigMap-mounted)
  → service run: verified activation names the service
  → withDecodedServiceProgram: matching RoleCodec validation
  → fresh local configId + spec/config/secret-bound ValidatedServiceRequest
  → RoleParams specDigest configId secretDigest WebRoleFields service
  → servedMessage → BudgetView.message
  → SPA #message
```

The service process verifies its signed activation, decodes that activation's narrowed role wire, and
mints an opaque request before running the closed typed program. Authenticated cross-process child handoff mints a fresh child identity;
the parent never transports an opaque request or reuses its `configId`. Core owns no
project-specific field, and in particular **no generic
`extra : Map Text Text` slot**: a map would re-couple core to a demo concern, and its lookup is a runtime
`Maybe`, reintroducing exactly the decode-time optionality the strict-decode contract removes. A typed
`message : Text` on the demo's own `cfg` stays mandatory and strict-decoded, while its closed consumer
set makes it available to the service-projection plan and Web handler without exposing unrelated fields.

> **WRONG** — a generic core escape hatch the project writes through: core's project configuration carries a
> free-form `extra` map of text to text, the demo stuffs `message` into it, and the web handler reads it back with a map
> lookup that defaults to the empty string when the key is absent.
>
> This re-couples core to a demo concern, makes the message optional at decode time, and is deleted by the
> very phase that moves `cfg` out of core.
>
> **RIGHT (implemented)** — `message` is a typed mandatory field of the demo's own `ProjectConfig`, and
> the Web role's own record carries it to the handler. In
> [the demo's service registry](../../demo/src/HostBootstrapDemo/Commands.hs) the role record `WebRoleFields` holds
> `servedMessage` and `webParameters`; the projection `selectWeb`, registered through `serviceProgramDefinition`, returns
> that record only in the cluster-service context and nothing in any other context; and the handler `runWeb` sees only the
> role record inside `RoleParams`, reading it with `roleParamsValue` and serving `servedMessage` with `webParameters`.
>
> `serviceProgramDefinition` takes the projection as `forall scope. cfg scope -> Either String (Maybe
> fields)`, so one definition serves Production and every Harness scope. Child-local codec validation
> creates the Web request and its parameters under the same fresh `configId`. `roleParamsValue` is total
> because the project's own projection constructs the complete `WebRoleFields` record from the
> mandatory `message` field; core checks no per-field visibility. The handler receives neither
> `ProjectConfig` nor a config-reading effect. Its type is `ProgramServiceHandler payload effects fields`,
> which is polymorphic in the service index and is what a `FinalizedServiceDefinition` stores.

## The extension contract: `ProjectSpec cfg tcfg`

The public construction surface is the builder export list of
[`HostBootstrap.CLI`](../../core/hostbootstrap-core/src/HostBootstrap/CLI.hs); the signatures live
there. `projectSpec` starts an unfinished `ProjectSpecBuilder cfg tcfg`, each other builder appends one
contribution, and `finalizeProjectSpec` returns either a `ProjectSpecError` or the opaque
`ProjectSpec cfg tcfg`:

| Builder | Contribution | Required | Finalization refusal |
|---|---|---|---|
| `projectSpec` | test suite, check-code action, initial `ConfigArtifact`s, test-config `CodecWitness`, `psTestInit`, and the scope-polymorphic `psAssemble` | yes, once | `EmptyProjectTestSuite`, `DuplicateProjectCaseIds` |
| `addArtifacts` | more `ConfigArtifact`s | no | `CoreArtifactShadowing`, `DuplicateProjectArtifacts` |
| `addAssemblyInputs` | the `ConfigInput` read allowlist for `psAssemble` | no (an empty list allows no reads) | `DuplicateAssemblyInputs` |
| `addSteps` | one step fragment over `CanonicalProjectRoot scope rootId` and `cfg scope` | at least one | `MissingStepPlan` |
| `addForwardChildPlan` | the forward-child projector | exactly one | `MissingForwardChildPlan`, `DuplicateForwardChildPlan` |
| `addServices` | one `ServiceRegistry cfg` | no | `InvalidServiceRegistry` |

`finalizeProjectSpec` checks in the row order above: the test suite and case identities, artifacts,
assembly inputs, step fragments, and the forward-child slot, then merges the service registries. The
project's test-config type separately implements `TestCfg`, whose associated `TestVariant` names the
draft payload and whose `projectTestMatrix` projects the executable `CaseId`s and decoded `tcfg` into
either a `TestMatrixError` or a `TestMatrix`.

`ProjectSpec`, its builder representation, `Step`, and `StepKind` constructors are hidden.
Step/artifact/input/service contributions append in declaration order; duplicate identities are
structured errors. The forward-child projector installed by `addForwardChildPlan` is the one explicit
single-assignment slot: absence (`MissingForwardChildPlan`) or a second installation
(`DuplicateForwardChildPlan`) prevents finalization. Descent and reverse work are per-step declarations,
not builder slots. Each decoded Production
config is projected to one opaque `StepPlan`; validation preserves exact declaration order or rejects the
plan before effects. Production plan admission binds that graph as
`ProjectPlan scope specDigest planId configId cfg`, defined in
[composition methodology](composition_methodology.md#single-representation-the-chain-is-the-representation):
one non-empty validated step sequence, with topology and current-frame reverse work derived from it. The
declared reverse callbacks remain non-authorizing until receipt-aware lifecycle traversal supplies exact
release authority.

The static specification cannot choose an installed project identity. `runHostBootstrapCLI` verifies the
declared name against the actual executable basename through `withInstalledProjectIdentity`, then keeps the
resulting generative `InstalledProjectIdentity projectId` inside its continuation while it instantiates the
Production codec, service registry, assembler, plan, command tree, and every Harness run.
The `InstalledProjectIdentity` constructor lives in `HostBootstrap.Authority.Kernel`, inside the
Cabal-private `authority-internal` library; `HostBootstrap.Authority` exports the type abstractly, with
`withInstalledProjectIdentity` as its only producer and `installedProjectName` as an observer. Neither a config family nor project source declares a marker type that
fixes `projectId`.

The project config is a family `cfg :: Type -> Type`. Production init/decode/dispatch uses only
`cfg (Production projectId)`; Harness projection requires opaque
`HarnessAuthority projectId runId` and returns only
`cfg (Harness projectId runId)`. `HarnessAuthority` and its narrowed `HarnessConfigAuthority` both
declare their project and run indices nominal in
[`Config.Authority.Internal`](../../core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Config/Authority/Internal.hs),
so `coerce` cannot transfer authority between runs. Their constructors and minting functions remain
private. `HarnessConfigAuthority` yields no run name: it only answers
`harnessConfigAuthorityNamesRun` for a candidate, which a Harness codec uses to refuse another run's config.
`HarnessAuthority` retains the descriptive name that public `harnessRunName` observes without recreating authority.
The single default-bearing seam is `psAssemble`:
`ProductionAssembly args` and `HarnessAssembly authority root tcfg draft` are the disjoint constructors of
that sole closed `AssemblyRequest`. `ProductionAssembly` carries only the parsed `InitArgs`; an omitted
source root reaches the project assembler unfilled, so its default remains project-owned.
`HarnessAssembly` carries the run's `HarnessAuthority projectId runId`, the canonical project root path,
the decoded test config, and one already-validated `VariantDraft`. The constructor fixes the result scope,
and the draft is the run's validated variant selection: its stable identity and typed override payload
come from the opaque matrix rather than from the assembler. The assembler also sees the whole `tcfg`
(the demo reads its test resource overrides there), so reading variant data from `tcfg` rather than from
the draft is a project discipline, not a structural guarantee. Init and test projection share
defaults without ever converting an already constructed Production value. `ConfigAssembly` is a restricted read-only effect for declared
config/secret inputs; it exposes neither general `IO` nor lifecycle/backend mutation. For a fresh
harness run, `withAssembledHarnessConfig` consumes its `HarnessAuthority`, scope-correct
`ProjectCodec scope specDigest cfg`, and assembled value, then canonical-renders, hashes, and strictly
re-decodes it while jointly yielding the root-local verified wire identity and
`ValidatedConfig scope specDigest configId (cfg scope)`. That validated value retains the canonical digest
derived from those same bytes; `validatedConfigDigest` observes it without accepting a second caller-supplied
digest.

Ordinary init publishes the scoped codec's complete bytes through `publishScopedProjectConfigFile`.
Its `ConfigPublishOutcome` records whether publication, keeping, or refusal occurred at the destination;
the publisher uses a same-directory temporary and no-replace link or atomic rename according to policy.
Root identity provisioning follows publication or an explicit keep and is not rolled back with the config.
A provisioning failure leaves the published config; rerunning with `--if-missing` can finish provisioning.
[Config generation](../engineering/config_generation.md#project-init-fresh-root-default-and-explicit-writes)
owns that publication contract.

`ProjectPlan scope specDigest planId configId cfg` construction requires
`ValidatedConfig scope specDigest configId (cfg scope)` and a
`NonEmpty (PlanDraft scope specDigest (cfg scope))`. Child projection preserves the exact scope and stable plan
revision but, because the narrowed child bytes differ, mints a fresh child `configId`; the link back to
the parent is the `childConfigDigest` and the `PlanDigestBinding` joined at projection time, not a
reused exact-byte parent identity. A
secrets-strict config uses `SecretRef scope`. Its public `testPlaintextSecret` producer requires the
exact `HarnessConfigAuthority projectId runId`; the private `ScopedTestPlaintext` constructor retains
only the `TestSecret`. The nominal scope indices bind it to the run, without a second stored run-name
field. The reflected Production Dhall schema has no plaintext alternative. A
harness Dhall secret reference decodes only to untrusted `HarnessSecretRefWire`. The standalone `AuthenticatedRootScope` primitive and
its unchanged four-field Offer/Relay/Receiver transport are implemented. The root link mints the capsule,
nested links copy its exact canonical bytes, and the receiver first verifies
`AuthenticatedRootScope (Harness projectId runId)` against the independently installed project key;
received payload bytes cannot choose that phantom. Challenge/grant verification inside the authenticated
scope yields only transport-level `VerifiedHandoff (Harness projectId runId) brokerGeneration`. Exact-byte
verification through `ProjectCodec (Harness projectId runId) specDigest cfg` separately mints
`VerifiedConfigWire (Harness projectId runId) childConfigDigest childConfigId`, a fresh local
`HarnessConfigAuthority projectId runId`, and
`ValidatedConfig (Harness projectId runId) specDigest childConfigId
(cfg (Harness projectId runId))`.
`Config.Schema.withAuthenticatedConfigWire` checks the signed digest and UTF-8 before parsing the
original expression. Any import, including one in an unused `let`, returns `ConfigWireCodecRejected`
before file, environment, or network resolution and before its continuation runs. Import-free payloads
still pass through the exact scoped codec and must re-render to the authenticated bytes before a fresh
local config identity is minted; no independent caller-supplied digest replaces that comparison.
`Config.Schema.withVerifiedConfigHandoff` checks the signed payload kind, wire/config and specification
digests, closed verb, and lifecycle phase and alone yields fully indexed `VerifiedConfigHandoff` inside a
rank-2 continuation. Those values do not directly authorize dispatch:
`ProjectPlan.Construct.withChildProjectPlan` consumes that refinement with the same wire/config and
`NonEmpty (PlanDraft (Harness projectId runId) specDigest
(cfg (Harness projectId runId)))` and jointly yields a fresh child
`ProjectPlan (Harness projectId runId) specDigest childPlanId childConfigId cfg`,
`PlanDigestBinding (Harness projectId runId) specDigest planDigest childPlanId`, and exact
opaque `ChildPlanAuthority`. Those values still grant no command or durable authority. The Cabal-private child
boundary exact-matches the rebuilt config, plan, frame, ancestry, and projected node keys against the root
catalog and admits only a storeless `FrameExecutor`. It verifies each root-signed prepared response against
the exact local node and projected keys, performs the selected local effect, and returns a bounded observation;
the root alone advances journals, settles observations, and confirms terminal receipts. No raw projection,
store opener, child cursor, or public producer exists. The child does not receive the root's non-serializable
authority. The
[authenticated-handoff phase](../../DEVELOPMENT_PLAN/phase-13-authenticated-handoff-and-child-admission.md)
owns authenticated root scope, config refinement, recovery packaging, and the closed rooted wire; the
[test-harness-and-run-ownership
phase](../../DEVELOPMENT_PLAN/phase-19-test-harness-and-run-ownership.md) supplies exact live Harness run
evidence to its generic scope producer; and the
[recursive-lifecycle-command phase](../../DEVELOPMENT_PLAN/phase-17-recursive-lifecycle-command.md) owns its
catalog, coordinator, executor, Production process adoption, and traversal. There is
no raw-wire promotion, direct scoped `FromDhall`,
unscoped record update, or coercion from a harness config to Production. The detailed secret boundary is defined in
[secrets](../engineering/secrets.md).

Bound Production restart has one deliberately narrow specification-brand refinement. Repeating the same
project finalization and config validation after a crash creates a new local `candidateSpecDigest` even when
its stable text describes the exact protected specification. Independent finalizations remain non-pairable
by ordinary types. Only `withRecoveredProductionProjectPlanInputs` may re-admit the candidate's
non-authorizing `FinalizedProjectSpec` and `ValidatedConfig` under the specification phantom fixed by the
recovered profile. Its invariants:

1. Its hidden token is issued only after exact profile/finalized-codec digest agreement.
2. The hidden config kernel independently checks the config's retained specification.
3. One hidden join relabels the specification's codec and finalized registry under that same token.
4. The public bridge also checks the config's canonical digest.
5. The bridge preserves the existing `configId`, digest, and decoded value and regenerates drafts through
   the retained private builder, so the yielded specification, configuration, and drafts share the
   recovered index by construction.
6. Both root `project up` entries therefore hold a specification at exactly their plan's index — the fresh
   entry holds the invocation's own, the recovered entry the relabelled one — and each proves that
   agreement against its bound plan snapshot before any lifecycle effect.
7. The recovered-spec config and drafts grant no authority; `withRecoveredProductionProjectPlan` yields a
   fixed-identity plan only when the exact canonical root, bytes, digest, and origin reproduce the
   verified bound snapshot.

The hidden `withRecoverySpecReindexKernel` compares two caller-supplied `Text` digests; its continuation
fixes the token's target index. The public reconstruction bridge supplies the recovered profile's
specification digest and the candidate codec's retained digest, with the profile's `specDigest` fixing
that target. This call site owns the provenance binding that the equality kernel cannot inspect.

The same token is the only relabelling authority for the two other carriers a finalized specification
retains, `ProjectCodec scope specDigest cfg` and `FinalizedServiceRegistry scope specDigest (cfg scope)`:

1. Each carrier keeps its representation in a Cabal-hidden owner whose sole importer is the facade that
   re-exports the abstract type and every producer and eliminator it owns.
2. Each owner holds exactly one reindex kernel, and a kernel changes only the phantom.
3. A kernel compares the token's digest with the digest the carrier itself retains. The finalized
   registry retains the exact digest its finalization stamped, so a project that registers no service is
   checked too, and every role codec is checked in turn.
4. A kernel preserves the retained label, schema, digest, decoders, renderers, service identities,
   projections, declared effect rows, handlers, and role codec terms unchanged.
5. No public facade exposes either kernel, neither kernel mints a token, and neither admits a
   caller-selected index, so an unequal pair is a refusal rather than a silent relabelling.

Every field a project supplies is pure or project-owned. `ProjectCfg cfg` has three methods and no
defaults: `withProductionProjectCodec` installs the Production `ProjectCodec` under a fresh specification
identity, `withHarnessProjectCodec` installs one run's Harness codec and closes over that run's
`HarnessConfigAuthority projectId runId`, and `cfgContext :: cfg scope -> BinaryContext` is its universal
accessor. Optional `BudgetCfg` projects resources only for configuration families using budget admission;
it adds no method to `ProjectCfg`. Scope-correct
`ProjectCodec scope specDigest cfg`, verified wire identity, and
`ValidatedConfig scope specDigest configId (cfg scope)` govern root-local admission. Later child
projection/promotion adds the handoff and child-plan authority described above. Service finalization
jointly binds the full `ProjectCodec scope specDigest cfg`, closed typed registry, and opaque role-wire
`RoleCodec` values under one canonical `specDigest`. Each definition binds identity, structural
projection, reflected role-field codec, and handler. The service request chain holds these invariants:

1. A parent/local admission can project only `RuntimeRoleWire fields`; the wire type carries no service
   index. The service index is carried by `RoleCodec scope specDigest fields service` and by the
   `ValidatedServiceRequest` its validation yields.
2. Child-local verification of the installed role-wire bytes yields
   `ValidatedServiceRequest specDigest configId secretDigest fields service` under a fresh local `configId`
   and verified secret-bundle digest. That request inseparably contains
   `RoleParams specDigest configId secretDigest fields service`.
3. `service run` reads no sibling config. `runInstalledServiceProgram` verifies the signed activation,
   reindexes the finalized registry only after its retained digest equals the activation's specification
   digest, and `withDecodedServiceProgram` selects the one definition the activation names, so no
   caller-supplied selector exists. The handler receives only `RoleParams`; the full config does not
   cross the handler boundary.
4. The selected closed `ServiceProgram` runs under a
   `VerifiedServicePlacement scope specDigest planId frame revision instanceId service permittedEffects`,
   whose `authorizeServiceEffects` producer proves the handler's exact effect row is authorized.
5. Before Prereq, `authorizeServiceEffects` admits the declared row against the signed placement's
   `permittedEffects` ceiling and derives the lease requirement from that declared row; callers cannot choose
   a no-lease branch for a row that names an exclusive effect, and Serve can select only a row proved within
   the ceiling.
6. The core-owned engine `runRoleLifecycle` consumes the `RolePlan`, that placement, the authorization's lease requirement, the one-use
   `RoleCursor scope planId frame instanceId PrereqPhase`, and the project's `RoleEngine`, and returns only
   a `RoleExitReport`; every `RoleServeOutcome` advances into Drain.
7. Each mutating effect seals its exact target and arguments under a call digest and threads every
   prepare/call failure or unknown outcome with the sole session and retained package. Only the private
   full-lineage same-key recovery transition may resume an unknown call.
8. Project code never receives the selected package as an arbitrary callback. Callers cannot choose the
   hidden field row, transport the parent identity/request, project the full config or raw `IO` into the
   handler, or substitute a request, parameter, handler, revision, instance, phase, or effect row.

Core strict-decodes and renders `<project>.dhall` only through the installed scope-correct
`ProjectCodec`; `runHostBootstrapCLI` places no `FromDhall` or `ToDhall` constraint on `cfg`. Core's command tree
(`project`/`test`/`service`/`context`/`check-code`) stays fixed (§ P); only the **types** it threads become
generic.

## One assembler and the harness-generated config

Core stores one scope-polymorphic `psAssemble` for project config and one `psTestInit` for the distinct
test-config type. Production init and Harness variant generation therefore share one structural default
source without converting a Production value into Harness. Demo service projection is total from that
assembled value: Web and Accelerator parameters are mandatory sibling fields, child projection preserves
both, and validated leaf context selects the one admitted role. There is no optional service payload or
fallback literal.

The current flow is:

```text
project init  : InitArgs --psAssemble ProductionAssembly--> cfg Production ---write---> <project>.dhall
                (InitArgs carries one ExistingOutputPolicy — refuse, overwrite, keep — so an output
                 that is already there has one answer rather than two switches to resolve)
test init     : InitArgs --psTestInit (defaultTestConfig)--> tcfg --write--> <project>.test.dhall  (no pre-existing <project>.dhall needed)
test run      : executable [CaseId] + tcfg --projectTestMatrix--> opaque total TestMatrix
                  --typed selection--> [VariantDraft payload]
                  --fresh HarnessAuthority + psAssemble HarnessAssembly--> cfg Harness
                  --matching ProjectCodec canonical validation-->
                  --own/write--> <project>.dhall --admit exact Harness ProjectPlan-->
                  --common forward--> assertion-only TestSuite --common reverse-->
                  --settled-destroy evidence--> terminal Harness close-->
                  compare-and-delete generated <project>.dhall   (keep <project>.test.dhall)
```

The five `TestSuite` fields are the safety precondition, assertion-environment opener, case matrix,
per-case assertion, and post-reverse absence assertion. None receives lifecycle actions. Core's private
`harness-lifecycle-internal` Cabal component lets `HostBootstrap.Command` construct the opaque lifecycle
from the retained plan and lets core test that engine ordering without making a constructor available to a
consumer package.

The generated demo config and exact Harness plan carry the run-scoped cluster identity and
`.test_data/<runId>` root. `durable-readback` declares `AssertAcrossRestart`; the engine allocates a fresh
same-run lifecycle-invocation generation and interprets write → settled nonterminal destroy → exact rebind
and forward → read before the final settled destroy authorizes terminal close. The other four cases run once,
so two variants still yield ten report rows. See [harness workflow](harness_workflow.md).

`ConfigAssembly` can read only declared inputs — for example a project-specific
`test-secrets.dhall` — and otherwise has no arbitrary `IO`, process, write, backend, or lifecycle escape.
Harness assembly receives one already-validated pure `VariantDraft` and returns one exact-run-scoped
`cfg`; it cannot create, omit, duplicate, or relabel variants. `TestCfg.projectTestMatrix` owns the pure typed projection,
and `mkTestMatrix` rejects empty registries/rows, duplicate IDs/rows/pairs, unknown references, and
orphan variants before mutation.
The demo declares its drafts in `TestConfig.testVariants`; `demoTestMatrix` validates and projects the
configured stable IDs (currently `hello-world` and `hello-universe`) into the typed total matrix.
The expected served message is read from the generated config after bring-up, rather than conflating an
assertion value with the stable variant identity. A
secrets-strict consumer reads `test-secrets.dhall` through the declared-input capability and can
build a plaintext reference with `testPlaintextSecret` only with the matching Harness config authority. See
[harness_workflow.md](harness_workflow.md) for the full flow and [secrets.md](../engineering/secrets.md)
for the secrets seam.

### WRONG / RIGHT

> **WRONG** — two independent defaults that drift:
>
> ```haskell
> -- core
> defaultResources = Resources 4 "8GiB" "20GiB"   -- project init writes this
> -- demo
> demoFullLifecycleResources = Resources 6 "10GiB" "80GiB"  -- deploy-vm rejects anything smaller
> ```
>
> The shipped `project init` default cannot pass the shipped gate; the budget is declared twice and must be
> kept in sync by hand.
>
> **CURRENT ASSEMBLY AND ROLE PROJECTION** — one project-owned assembler feeds init and Harness config;
> the finalized role projection consumes that same validated value without fallbacks:
>
> ```haskell
> -- abridged from the demo's Config module
> demoAssemble request =
>     case request of
>         ProductionAssembly args ->
>             either failConfigAssembly pureConfigAssembly (demoInit args)
>         HarnessAssembly authority root tc draft ->
>             either
>                 failConfigAssembly
>                 (pureConfigAssembly . withRunProfile (HarnessRun (harnessRunName authority)))
>                 (configFor root tc (variantDraftValue draft))
> -- demoInit and configFor share demoInitWithMessage, the one default-bearing builder;
> -- plan construction consumes one ValidatedConfig scope specDigest configId (cfg scope);
> -- service projection invents no fallbacks
> ```

## Plan-authored provider targets

A step may author a provider resource only through the closed
`ProviderResourceDeclaration` vocabulary: the declaring operation's current frame or its unique immediate
child. The declaration accepts neither a frame string nor a resource key, is retained in the stable plan
snapshot (whose current wire version is `canonicalPlanSnapshotFormatVersion`), and is rejected if duplicated or if a child target has no unique validated descent. Resource identity comes
from the authoring operation. Consumers enumerate those admitted resources and join a cluster only to the one
provider at its topology-derived immediate parent; ancestor, sibling, absent, and duplicate candidates do not
reach backend work.

## Plan-authored chart workloads

One `core:deploy-chart` step may declare one chart workload. Its stable plan record binds the chart artifact
digest, release, namespace, canonical values digest, image identity, workload declaration key and digest,
service role, and exact non-empty effect set. Admission also requires exactly one preceding
`core:deploy-kind` dependency in the same frame, so the existing canonical dependency record binds the exact
cluster resource without accepting a second caller-authored cluster key.

Each coordinate of the declaration is its own type (`ChartArtifactDigest`, `ChartRelease`, `ChartNamespace`,
`ChartValuesDigest`, `ImageIdentity`, `WorkloadKey`, `WorkloadDigest`, `ActivationFrame`, `ServiceRole`), and
`declaresChartWorkloadResource` takes a `ChartWorkloadDeclaration` whose constructor is private and whose
producer, `mkChartWorkloadDeclaration`, refuses an empty coordinate. A swapped release and namespace is a type
error (`SwapChartDeclarationRoles.hs`), not a sealed plan. `declaresServiceActivation` takes the same
`ActivationFrame` and `ServiceRole`. The canonical bytes are unchanged.

The public `ChartWorkloadResource` constructor is hidden. A generative fold projects it only from the exact
admitted chart operation and exposes descriptive operation/frame identity plus the release, namespace, and
workload key needed for reverse identity. Those projections carry no executable, gate, backend, or live-listing
authority; preparation remains a later lifecycle transition.

The generative budget algebra now derives length-framed SHA-256 identities from the exact ordered workload
fields and the exact ordered partition overhead/slices. The workload-set key is itself hash-framed, so names
containing separator-shaped text cannot collide. A pure binding fold compares those derived identities, the
cluster operation/frame, and the retained stable plan digest with the hidden chart declaration. It releases the
declaration fields only after every comparison succeeds and accepts no caller-authored expected digest.

The exact forward projection also supplies only neutral canonical terms for the hidden
`PlanExecutionPackage`. A typed action that needs its project configuration must re-render through the
finalized codec and match the package's retained configuration digest; independently supplied configuration is
not package authority.

The demo keeps no whole-plan role partition of its own. Each action reads only its admitted `StepExecution`:
the cluster action admits the execution's dependency keys (`core:deploy-vm` always, `core:copy-source` unless the
lane is Direct) before any backend work, and a typed action that needs its project configuration re-renders canonical
bytes and matches the execution's retained digest before exposing only the refined resources, replica count,
cluster-internal service targets, and profile-owned durable root.

Cluster consumption then proceeds through two indexed joins. `withPlanOwnedCluster` joins the admitted cluster
resource to its unique immediate provider, topology, and budget slice without runtime dependency or rendered
configuration. The demo's canonical renderer feeds those exact bytes into the sole smart binder for opaque
`PlanOwnedClusterConfig`, which attaches the closed driver, bytes/digest, deterministic paths, semantic exposure
intents, driver-derived node mapping, and workload slice to that same base identity. The selected host ports
arrive later only as runtime-owned resolved exposures. Reconcile preparation consumes the
completed package directly; it has no parallel driver, profile, root, path, or config argument. The runtime
provider dependency is consulted only after this pure package is complete.

An action holds its `StepExecution` and never the `ProjectPlan`, so the plan-indexed budget and workload
capabilities are minted from the execution: when core mints it from the exact admitted plan it projects the
retained configuration's resource envelope (`cfgResourceEnvelope`) into the execution package, and
`withExecutionClusterBudget` derives the validated budget, provider admission, verified workload set, partition, and
the executing cluster's own slice with the execution's indices. The chart declaration's workload key and digest are
the plain-data form of that same derivation (`clusterBudgetPlan`), and the chart preparer requires the
`ChartWorkloadBinding` that proves they match. No accessor returns a plan.

## Validation

`cabal test all` from `core/` runs the specs and compile-fail fixtures that machine-check this page's
invariants; the full host static gate is canonical in
[development_plan_standards.md § JJ](../../DEVELOPMENT_PLAN/development_plan_standards.md).

| Invariant | Checked by |
|---|---|
| Builder finalization refusals (missing or duplicate forward-child projector, duplicate assembly inputs, empty suite) | [CLISpec](../../core/hostbootstrap-core/test/CLISpec.hs) |
| One complete specification field set and no raw context updater anywhere in package sources | [SchemaSpec](../../core/hostbootstrap-core/test/SchemaSpec.hs), using the balanced record and identifier checks in [SourceGuard](../../core/hostbootstrap-core/test/SourceGuard.hs) |
| The public scope-kind class maps Production and Harness indices to their descriptive tags | [SchemaSpec](../../core/hostbootstrap-core/test/SchemaSpec.hs) |
| Runtime executable identity matches the declared project before dispatch | [CLISpec](../../core/hostbootstrap-core/test/CLISpec.hs): mismatching-name subprocess with valid arguments and matching-name control; [AuthoritySpec](../../core/hostbootstrap-core/test/AuthoritySpec.hs) |
| Raw `ProjectSpec`, `Step`, and unfinished-builder dispatch are unrepresentable | compile-fail [RawProjectSpec](../../core/hostbootstrap-core/test/compile-fail/RawProjectSpec.hs), [RawStep](../../core/hostbootstrap-core/test/compile-fail/RawStep.hs), [DispatchUnfinishedBuilder](../../core/hostbootstrap-core/test/compile-fail/DispatchUnfinishedBuilder.hs) |
| `mkStepPlan` ordering, duplicate, and descent rules | [StepSpec](../../core/hostbootstrap-core/test/StepSpec.hs), [ProjectPlanSpec](../../core/hostbootstrap-core/test/ProjectPlanSpec.hs) |
| Recovered-specification bridge and reindex kernels, including empty registries, mismatched registry carriers, and canonical recovered draft bytes | [ProjectPlanSpec](../../core/hostbootstrap-core/test/ProjectPlanSpec.hs); compile-fail [OpenFinalizedServiceRegistryReindex](../../core/hostbootstrap-core/test/compile-fail/OpenFinalizedServiceRegistryReindex.hs), [CoerceFinalizedProjectSpec](../../core/hostbootstrap-core/test/compile-fail/CoerceFinalizedProjectSpec.hs), [CoerceProjectCodecSpec](../../core/hostbootstrap-core/test/compile-fail/CoerceProjectCodecSpec.hs) |
| Harness config never becomes Production; plaintext only under the matching run | compile-fail [HarnessConfigAsProduction](../../core/hostbootstrap-core/test/compile-fail/HarnessConfigAsProduction.hs), [ProductionPlaintext](../../core/hostbootstrap-core/test/compile-fail/ProductionPlaintext.hs), [CrossRunPlaintext](../../core/hostbootstrap-core/test/compile-fail/CrossRunPlaintext.hs), [ForgeHarnessAuthority](../../core/hostbootstrap-core/test/compile-fail/ForgeHarnessAuthority.hs); [SchemaSpec](../../core/hostbootstrap-core/test/SchemaSpec.hs) |
| Harness root and config authority cannot be coerced to another run | compile-fail [CoerceHarnessAuthorityRun](../../core/hostbootstrap-core/test/compile-fail/CoerceHarnessAuthorityRun.hs), [CoerceHarnessConfigAuthorityRun](../../core/hostbootstrap-core/test/compile-fail/CoerceHarnessConfigAuthorityRun.hs) |
| Typed test matrix validation | [HarnessSpec](../../core/hostbootstrap-core/test/HarnessSpec.hs) |
| Generated-config release only on identity and payload match | [GeneratedConfigSpec](../../core/hostbootstrap-core/test/GeneratedConfigSpec.hs) |
| Handler receives only `RoleParams`, cannot forge them, runs no raw `IO`, and declares every effect | [ServiceProgramSpec](../../core/hostbootstrap-core/test/ServiceProgramSpec.hs), [ActivationSpec](../../core/hostbootstrap-core/test/ActivationSpec.hs); compile-fail [ForgeRoleParams](../../core/hostbootstrap-core/test/compile-fail/ForgeRoleParams.hs), [IOServiceHandler](../../core/hostbootstrap-core/test/compile-fail/IOServiceHandler.hs), [UndeclaredServiceEffect](../../core/hostbootstrap-core/test/compile-fail/UndeclaredServiceEffect.hs) |

## Cross-references

- [hostbootstrap_core_library.md](hostbootstrap_core_library.md) — the module surface and the fixed
  command tree the generic `ProjectSpec` feeds.
- [harness_workflow.md](harness_workflow.md) — the harness that generates and cleans up the run's config.
- [../engineering/schema.md](../engineering/schema.md) — the project-defined, explicit config schema.
- [../engineering/secrets.md](../engineering/secrets.md) — `SecretRef` and the `test-secrets` seam.
