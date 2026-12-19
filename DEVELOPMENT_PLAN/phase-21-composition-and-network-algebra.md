# Phase 21 — Composition and network algebra

**Status**: Done
**Depends on**: Phase 16 (cluster lifecycle, budgets, and cordoning), Phase 17 (the recursive lifecycle
command)
**Substrates**: linux-cpu
**Gate**: `cabal test all` from `core/`
and `cabal test --offline network-reachability-controls --test-show-details=direct` from `quality/network-reachability/` to
qualify the foreign endpoint scope assertion on the isolated prefix.
**Gate kind**: deferred
**Gate evidence**: 2026-12-18 ; matt-caledon-desktop, native x86_64 Ubuntu 24.04.5 LTS, Linux 7.0.0-44-generic, and its dedicated x86_64 Ubuntu 24.04.5 CPU guest with Linux 6.8.0-151, nested KVM, Incus 6.0.0, GHC 9.12.4 and Cabal 3.16.1.0 ; `cabal test all --test-show-details=direct --test-option=--hide-progress --test-option=--color=never` from guest `core/` with the soft open-file limit at 1,048,576 (6324 of 6324 cases in 5,726.65 s) and `cabal test --offline network-reachability-controls --test-show-details=direct` from `quality/network-reachability/` ; pass ; covers 91eaafa9c851a0d50e12f07c703fad25258ac9f0eaf0fa4b1c388965746bfc03
**Evidence covers**: `quality/scopes/21.yaml`

> **Purpose**: Supply the scope-indexed endpoint and reachability algebra, the proof-gated blob delivery it
> enables, and the opaque role phase machine a long-running workload is driven by.

## Phase Objective

Two reusable algebras sit above the cluster and below the service surface. The first is network reachability:
an endpoint is indexed by the scope that can reach it, so a client cannot be handed an address its own scope
cannot resolve — and a redirect is only delivered once there is a proof the client can reach the target. The
second is the role phase machine: a long-running workload's lifecycle is an opaque cursor rather than a bag of
callbacks a caller can skip.

The [worked demo](phase-24-worked-demo.md) owns the consumer adoption of this phase’s registry, exposure, and reachability proofs.
This phase’s gate exercises the reusable contracts in core.

## Sprints

### Sprint 21.1: Scope-indexed endpoints and resolved reachability [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Network.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Lift.hs`,
`core/hostbootstrap-core/test/RegistrySpec.hs`, `core/hostbootstrap-core/test/RegistryPlanSpec.hs`,
`core/hostbootstrap-core/test/LiftSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/network_reachability.md`

#### Objective

Make "this client can reach this endpoint" a typed fact.

#### Deliverables

- An endpoint is indexed by the scope that can reach it, so a cluster-only address cannot be handed to a host
  client.
- `Reachability` has exactly four constructors — `HostReachesHost`, `VmReachesVm`, `VmReachesCluster`,
  `ClusterReachesCluster` — and every other pair (host→cluster, host→VM, VM→host, cluster→host,
  cluster→VM) is unreachable. The term-level `reachableFrom` is derived from the GADT through an exhaustive
  decision with no wildcard clause, so the two views cannot drift.
- An endpoint authority is a non-empty host with an optional `:port` admitted by `mkPort`. Surrounding
  whitespace, a scheme, a path, an empty host, or a second colon is refused, never stripped or passed through.
- A reachability proof is produced by observation, not assertion, and carries the scope it was taken in.
- A host- or provider-local endpoint is projected only from the cluster backend's exact
  `ResolvedExposure`; configuration and rendered cluster bytes carry semantic service identity and the
  cluster-internal target, never the selected host port.
- The selected port is an invocation/runtime result carried in the dependency package with the exact relay,
  cluster generation, and ownership operation. It is neither serialized back into Dhall nor reconstructed
  from a conventional port number on restart.
- Route readiness is its own observation. The `/v2/` readiness witness (`ObservedReady`) only orders the
  route probe after the registry answers; the route proof is the blob-request observation `settleBlobRoute`
  consumes (Sprint 21.2), because a listening registry is not a working delivery path.
- `reachLeaf` is the additive smart constructor that renders the reachability probe through the lower generic
  Lift. This phase owns the constructor; the fold it renders through, `foldLeaf`, is the lower Lift's and
  is not owned here.

#### Validation

`RegistryPlanSpec` covers each scope pairing, projection from an exact resolved exposure,
cross-service/cluster/generation refusal, and the refusal when scopes do not match. `LiftSpec` covers the
`reachLeaf` fold for the local, Incus, Lima, and WSL2 contexts. Compile-fail coverage rejects a host endpoint
made from text or a raw port. `RegistrySpec`'s source guard checks that `reachLeaf :: String -> LiftLeaf`
stays in the lower generic Lift and that `Network.hs` carries no `30500` literal.

The sprint closes when the cases named under Remaining Work exist and pass under `cabal test all` from
`core/`.

#### Completion Evidence

`RegistrySpec` passes all 21 cases under `-Werror`, including the source guard that keeps `reachLeaf` in the
lower Lift and the dependency direction guard; the `reachLeaf` argument shapes pass in `LiftSpec`.

On 2026-11-27, `Network.hs` gained `decideReachability` (nine explicit clauses, no wildcard) with `reachableFrom` defined
through it, and the `Reachability` Haddock now names the four constructors and the five absent pairs. `mkEndpoint`
parses a host with an optional `:port` admitted through `mkPort` and refuses surrounding whitespace, a missing host, a
second colon, a non-numeric port, and an out-of-range port with `InvalidEndpointAuthority`;
`clusterServiceExposure` refuses an empty or whitespace-bearing service name through it. `RegistryPlanSpec` covers all
nine pairs against `reachableFrom` and each witness's reported pair, the five refused authorities, both
service-name refusals, and the scheme guard's message (`RegistryPlanSpec`, `RegistrySpec`, `LiftSpec` and the
sealed-export pin passed, 125 of 125).
The full `cabal test all` suite from `core/` passed all 5,736 tests (1,780 s), the demo workspace the same 5,736
(1,811 s), and the demo suite 178.

"a local exposure retains the exact runtime identity" now reads the expected relay, generation, operation, and host port
through `withResolvedExposure` and asserts equality with the exposure's `exposureRuntimeIdentity` and `exposurePort`,
so non-emptiness is no longer the check.
The final gate passed: `cabal test all` from `core/` 5,736 tests (1,865 s), the demo workspace the same 5,736 (1,835 s),
and the demo suite 178.

#### Remaining Work

None.

### Sprint 21.2: Proof-gated blob delivery [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Registry.hs`,
`core/hostbootstrap-core/src/HostBootstrap/RegistryPlan.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Lift.hs`,
`core/hostbootstrap-core/test/RegistrySpec.hs`, `core/hostbootstrap-core/test/RegistryPlanSpec.hs`,
`core/hostbootstrap-core/test/CompileFailSpec.hs`,
`core/hostbootstrap-core/test/compile-fail/ForgeReadyBlobRoute.hs`,
`core/hostbootstrap-core/test/compile-fail/RawRegistryPlan.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/network_reachability.md`

#### Objective

Never redirect a client to something it cannot reach.

#### Deliverables

- A blob route is delivered only behind a settled route proof; liveness of the front door is not evidence that
  the backing store is reachable from the client's scope.
- The finalized registry plan renders the registry's blob-delivery and store-address configuration as output.
  `renderStorageRedirect` derives `redirect: disable` from the delivery. The store authority the registry's
  storage driver dials is rendered from `registryPlanStore`, so the registry receives the plan's store
  address rather than a second literal.
- A redirecting delivery settles only on a `3xx` observation whose `Location` authority is the planned
  store's; any other status refuses with `BlobRouteMismatch`.
- `RegistryPlan` and `ReadyBlobRoute` keep their data constructors private, and the compile-fail fixtures
  fail on that privacy rather than on kind arity.
- An image push requires a settled route rather than a successful ping.
- `blobUploadSessionLeaf`, `blobUploadPatchLeaf`, `blobUploadFinishLeaf`, and `blobHeadLeaf` are additive
  Lift smart constructors owned by this blob-delivery sprint, not by the lower generic fold.
- `HostBootstrap.Registry` owns `liftSubcommandWithAuth`: registry policy consumes the lower Lift and its
  generic `shellQuoteArgs`; `HostBootstrap.Lift` never imports Registry or its credential type.
- Both the container invocation and its provider crossing are rendered by `foldLeaf`. Registry inserts the
  stdin-to-environment policy between those two folds and owns no provider or container argument builder.
  Credentials remain absent from argv and are supplied only at the existing stdin effect boundary.

#### Validation

`RegistryPlanSpec` covers the finalized redirect rendering and the refusal when the route is not settled: a
`/v2/` answer, a stale revision, a proxying plan that redirects or errors, a redirect to an unplanned
authority, and a probe of a different published port. `RegistrySpec` pins all four blob leaf argument shapes
and registry-auth lift planning, and its source guard pins the `Registry -> Lift` dependency direction. The
compile-fail fixture `HostLocalClusterRedirect.hs` proves an unreachable configuration cannot be given a
redirecting delivery.


#### Completion Evidence

`RegistrySpec` passes 21/21 and `RegistryPlanSpec` passes 22/22 under `-Werror`. The former pins every
argument of the upload-session, upload-patch, upload-finish, and blob-head leaves. The source guard proves
Registry depends on lower Lift and that generic Lift imports no credential policy.

On 2026-11-28, `RegistryPlan.hs` gained `renderStorageStoreEndpoint`, which renders the storage driver's S3 store address from
the plan's own store endpoint, and `settleBlobRoute` on the `RedirectBlobs` path now requires a `300..399` status and
otherwise refuses with `BlobRouteMismatch` carrying `status <n>`. `RegistryPlanSpec` asserts the two rendered lines for
two different store authorities, settles status `307`, and refuses `404` and `200` with the planned `Location`.
`ForgeReadyBlobRoute.hs` and `RawRegistryPlan.hs` already existed and were already registered in `CompileFailSpec` with
"Illegal term-level use of the type constructor" for `ReadyBlobRoute` and `RegistryPlan`; a first attempt to rewrite
them and register them again was reverted, so they are unchanged (`RegistryPlanSpec` 29 of 29; the sealed-export pin
now lists `renderStorageStoreEndpoint`). On 2026-11-28 `cabal test all` passed 5,738 of 5,738 from `core/` and 5,738 of 5,738 in the `demo/` workspace under `-w ghc-9.12.4`.

#### Remaining Work

None.

### Sprint 21.3: The opaque role phase machine [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/RoleLifecycle.hs`,
`core/hostbootstrap-core/test/RoleLifecycleSpec.hs`,
`core/hostbootstrap-core/test/compile-fail/ForgeRoleCursor.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/composition_methodology.md`

#### Objective

Drive a long-running role through phases a caller cannot skip.

#### Deliverables

- `RolePlan` and `RoleCursor` are opaque; the machine is reached only through a verified activation, then a
  verified role-plan draft, then a one-use lifecycle admission. Project code contributes a per-resource
  `RoleEngine` callback record (prereq, acquire, probe, serve, release); the engine owns the sequencing, so
  no callback can reorder or omit a phase.
- The one-use lifecycle admission consumes Phase 13's verified activation under `roleAdmissionKey`, the
  fixed-width key `role-admission.<sha256>` over the framed domain `hostbootstrap/role-admission/v1`, the
  exact plan digest, frame, revision, and measured instance coordinates.
- The lease requirement is **derived** from the signed effect ceiling rather than declared, and an exclusive
  branch holds a real kernel lock across acquire-through-drain. An `EffectAuthorization` carries no lease
  requirement of its own.
- A caller holds only the one-use `RoleCursor … PrereqPhase`. `runRoleLifecycle` consumes it, sequences
  Prereq → Acquire → Ready → Serve → Drain → Exit internally, and returns one `RoleExitReport` naming the
  phase where the role turned. Drain attempts every release and aggregates the failures. An unknown
  acquisition whose release fails stays in the report's unknown set.
- A prerequisite refusal turns at its own phase and acquires nothing; a readiness failure, including a probe
  that throws, cannot reach serve.
- A catchable asynchronous exception during Serve is an orderly shutdown (`ServeShutdown`), not a serve
  failure. Callback results are forced to normal form inside the masked boundary, so no exception escapes
  the typed report.
- A resource name is one plain line: it carries no control character and no Unicode line or paragraph
  separator. The generation lease name is a domain-separated digest over framed service and frame fields, so
  two distinct `(service, frame)` pairs never share a lease and the name has a fixed length.

#### Validation

`RoleLifecycleSpec` covers the admission chain, the derived lease requirement, each phase transition including
failures, the aggregate drain, and a live exclusive holder refusing a peer before it acquires anything. Its
"one-use lifecycle admission" group covers the bounded admission key, its rehydration, and the protected-store
key-length limit.

On 2026-11-28 the phase-index types AcquirePhase through ExitPhase, authorizedLeaseRequirement, and the
`LeaseRequirement` field of `EffectAuthorization` were deleted; a `SomeAsyncException` in Serve reports
`ServeShutdown`; `guarded` forces each outcome's detail text; resource names refuse every control character and
U+0085, U+2028, U+2029; and the generation lease name is `role-lease.` plus a digest over the framed service
and frame. `RoleLifecycleSpec` passes 52/52 with new cases for each, including the lease boundaries (`a.b`/`c`
against `a`/`b.c`) and a 300-character service. `cabal test all` from `core/` passed 5,742 of 5,743; the one failure was `ForgeRoleCursor.hs` still naming the deleted ServePhase, retargeted to `RoleCursor … PrereqPhase` and rerun green with `AuthoritySpec` (403 of 403 in the focused run).

#### Completion Evidence

`RoleLifecycleSpec` passes 42/42 under `-Werror`. It covers the one-use cursor, a distinct measured peer
refused by the live exclusive kernel holder before acquisition, forced delayed failures, a callback-thrown
`ThreadKilled` reaching Drain, clean shutdown reporting, and Reserved/Consumed lost-acknowledgement
recovery. `CoerceRoleLifecycleAuthorityRoles.hs` pins every nominal axis of the plan, binding, placement,
effect authorization, and cursor. Unknown acquisition cleanup has the documented narrow total
reprobe-and-release contract. Adoption at `service run` is Phase 22's work.

#### Remaining Work

None.

#### Completion Evidence

`RoleLifecycleSpec` passes 42/42 under `-Werror`. It covers the one-use cursor, a distinct measured peer
refused by the live exclusive kernel holder before acquisition, forced delayed failures, a callback-thrown
`ThreadKilled` reaching Drain, clean shutdown reporting, and Reserved/Consumed lost-acknowledgement
recovery. `CoerceRoleLifecycleAuthorityRoles.hs` pins every nominal axis of the plan, binding, placement,
effect authorization, and cursor. Unknown acquisition cleanup has the documented narrow total
reprobe-and-release contract. Adoption at `service run` is Phase 22's work.

#### Earlier remaining-work list

- `RoleLifecycle.hs`: delete the exports and declarations of AcquirePhase, `ReadyPhase`, ServePhase,
  DrainPhase, and ExitPhase, which no signature uses. `ForgeRoleCursor.hs` forges
  `RoleCursor s p f i PrereqPhase` and keeps its `Illegal term-level use of the type constructor 'RoleCursor'`
  expectation.
- `RoleLifecycle.hs`: delete authorizedLeaseRequirement and the `LeaseRequirement` field of
  `EffectAuthorization`. The `authorizeServiceEffects` Haddock drops the sentence that a narrower row does
  not inherit its ceiling's lease, and states that the run's lease is the ceiling's
  (`placementLeaseRequirement`). The three `RoleLifecycleSpec` cases that read authorizedLeaseRequirement
  assert `authorizedEffects` and `placementLeaseRequirement` instead.
- `RoleLifecycle.hs`: in `servePhase`, a `SomeAsyncException` caught by `guarded` maps to `ServeShutdown`;
  a synchronous exception stays `ServeFailed`. Test: a `RoleLifecycleSpec` case whose `engineServe` blocks on
  an `MVar` while a second thread delivers `throwTo` with `UserInterrupt`. It asserts `exitTurnedAtPhase ==
  Serve`, an `exitReason` beginning `shutdown: `, every release in the trace, and `roleExitReportOk`.
- `RoleLifecycle.hs`: `guarded` forces each outcome to normal form before leaving `Exception.try`, so a
  lazy failure inside a detail `Text` is caught. Forcing the detail `Text` with `Text.length` inside the
  guarded action needs no new dependency; `deepseq` is not yet a dependency of the package.
  Test: `engineAcquire` returns `AcquireFailed (error "late detail")`. The case asserts that
  `renderRoleExitReport` and `roleExitReportOk` evaluate without throwing and that Drain ran.
- `RoleLifecycle.hs`: `mkRoleResourceRequest` refuses any `isControl` character and U+0085, U+2028, and
  U+2029. Test: `RoleLifecycleSpec` cases for `""`, `"a\0b"`, `"db\rrole exit"`, `"a\x2028b"`, and
  `"two\nlines"`, each asserting `RoleDraftInvalid` with its specific message.
- `RoleLifecycle.hs`: the generation lease name is `"role-lease." <> sha256Hex` over the `frameWire`-framed
  service and frame, as `roleAdmissionKey` builds its key. Test: two placements, service `a.b` in frame `c`
  and service `a` in frame `b.c`, run concurrently under `RequiresGenerationLease`, and neither is refused
  with the lease-held text. A second case uses a 300-character service name and asserts that the lease is
  taken rather than refused as unavailable.
- `RoleLifecycleSpec`: the length-prefix case compares `draftOf [request "xsharedy" False]` with
  `draftOf [request "x" False, request "y" False]`, which collide without framing. The signed-digest case
  is renamed to what it checks, or asserts `rolePlanDigestBindingPlanDigest binding == "plan-1"` (the
  manifest's plan digest).
- `RoleLifecycleSpec`: add a case where `engineProbe` throws, asserting that release runs for every acquired
  resource and the report is not ok. Add a case where `AcquireUnknown` on `worker` meets a `ReleaseFailed`
  release, asserting `exitUnknownResources == ["worker"]`, a drain failure naming `worker`, and
  `roleExitReportOk == False`. The asynchronous-acquisition case delivers
  `ThreadKilled` with `throwTo` from another thread while `engineAcquire` blocks on an `MVar`, and asserts
  that Drain ran and that `exitReason` names the unknown acquisition of `worker`. The other-store refusal
  case asserts that `protectedStoreRoot other </> "liveness"` does not exist after the run.

#### Completion Evidence

The lifecycle route validates its closed launch policy but derives every provider crossing through
`foldLeaf`/`lifecycleProcessLeaf`; Registry authentication likewise builds on lower Lift. Thus § LL has one
crossing renderer. On 2026-08-22 the exact gate `cabal test all --ghc-options=-Werror` passed all 2,375
tests in 147.50 seconds. The architecture and engineering documents named below record the resulting
network, admission, interruption, recovery, and authoring contracts.

That dated evidence covers blob delivery and the role machine. The final resolved-exposure evidence follows.

On 2026-08-22 the final exact gate `cabal test all --ghc-options=-Werror` passed all 2,437 tests in
225.41 seconds on Linux x86_64 with GHC 9.12.4 and Cabal 3.16.1.0. `RegistryPlanSpec` passed all 21
network, exposure, finalized-plan, and route-readiness cases. Its exposure fixtures project a real
second-process relay inspection into a host-local exposure, and a hand-built observation that mismatches the
service, port, relay identity, cluster generation, or ownership operation cannot settle readiness. Compile-fail
coverage rejects raw host endpoint/port construction and coercion across lifecycle-scope, plan, cluster, or
service roles. The source guard proves `Network` consumes `Cluster.Backend`, exposes no raw local constructor
or conventional host-port constant, and leaves `reachLeaf` in the lower generic Lift.

On 2026-09-05 the final Linux x86_64 gate passed all 2,492 tests in 141.73 seconds with GHC 9.12.4
and Cabal 3.16.1.0. Authenticated forwarding uses `foldLeaf` for both crossings; exact Incus, Lima, and
WSL argument checks, unsupported frame shapes, and the nonvacuous duplicate-renderer guard pass. The native
macOS registry and finalized-plan checks also passed 42/42 in 20.08 seconds.

### Sprint 21.4: A port is a value, and there is one of it [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/network-port/HostBootstrap/Network/Port.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Network.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Cluster/Backend.hs`,
`core/hostbootstrap-core/src/HostBootstrap/RegistryPlan.hs`,
`core/hostbootstrap-core/hostbootstrap-core.cabal`,
`core/hostbootstrap-core/test/RegistryPlanSpec.hs`
**Production modules**: `HostBootstrap.Network.Port` is the sprint's one new named contract; the changed
modules are `HostBootstrap.Network`, `HostBootstrap.Cluster.Backend`, and `HostBootstrap.RegistryPlan`
(3 changed; cap 3).
**Sprint budget**: one new named type and its two surfaces; at most 120 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/network_reachability.md`

#### Objective

This phase owns the reachability algebra, where an endpoint is deliberately not interchangeable text.
The port inside it is a bare integer, and the predicate that decides whether one is in range is
defined twice with identical bodies in two modules — so the range is agreed by coincidence rather than
by construction, and every consumer re-decides whether its integer was checked.

#### Deliverables

- A port is a value with a validating producer, in the module that owns the reachability vocabulary.
- The exposure and registry surfaces carry the value rather than a bare integer.
- A case pins the refusal of an out-of-range port at the producer rather than at each consumer.
- The copies of the range predicate in those modules are deleted.

#### Validation

The host static gate; the registry and network suites cover the exposure paths.

#### Remaining Work

None. `HostBootstrap.Network.Port` is a leaf private library owning `Port`, `mkPort`, and `portNumber`,
and `HostBootstrap.Network` re-exports all three so the reachability vocabulary stays where a reader
looks for what a port is. It is a leaf because the cluster backend sits *below* the reachability
vocabulary — `Network` imports `Cluster.Backend`, not the other way round — so a definition inside
`Network` could not have reached the backend at all. `Exposure` and `ResolvedExposure` carry `Port` for
their host and target ports, `BlobRouteObservation` carries it for the port a probe dialled, and
`clusterServiceExposure` mints through the producer so `InvalidEndpointPort` is raised in one place.
`RegistryPlanSpec` pins the closed range at the producer — `minBound`, `-1`, `0`, `1`, `8080`, `65535`,
`65536`, `maxBound` — and the exposure refusal at `0` and `65536`. On 2026-09-13 the warning-clean
`-Werror` build and the complete 2,536/2,536 core host-static gate passed, with the demo consumer's
150/150 beside it.

The two range predicates that survive in `HostBootstrap.Cluster.Shipped` and
`HostBootstrap.Cluster.Lifecycle`, and the one in the runtime dependency package, belong to
**Sprint 21.5**; this sprint's own two are gone.

### Sprint 21.5: The last three range decisions [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Cluster/Lifecycle.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Cluster/Shipped.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Dependency/Internal.hs`
**Production modules**: `HostBootstrap.Cluster.Lifecycle`, `HostBootstrap.Cluster.Shipped`,
`HostBootstrap.Lifecycle.Dependency.Internal` (3; cap 3)
**Sprint budget**: no new named type and three call-site adoptions; at most 80 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/network_reachability.md`

#### Objective

Sprint 21.4 left the producer as the only definition of the range in the two modules it touched. Three
byte-identical copies of the old predicate stand elsewhere: the plan's exposure intent, the shipped
exposure codec, and the runtime dependency package. Each still decides for itself what a port is.

#### Deliverables

- The three remaining copies are deleted; every range decision routes through the one producer.
- The plan's exposure intent and the runtime dependency exposure rows carry the value.
- The shipped exposure codec, which returns a number to a consumer outside this phase, asks the producer
  for its admission rather than restating the bound.

#### Validation

The host static gate, plus the cluster and dependency suites that cover those three surfaces.

#### Remaining Work

None. `ExposureIntent` carries `Port`, `mkPlanExposureIntent` mints through `mkPort`, and the runtime
dependency exposure rows are `(Text, Text, Port, Text, Port, Text, Word64, Text)` — so
`renderRuntimeDependencyExposureResponse` needs no port validity clause, and the resolved exposure the
cluster backend builds from those rows does not re-mint one. The shipped codec keeps its `Int` result for
its cross-frame consumer and admits it through `mkPort`. No `validPort` predicate stands under `core/`; the
worked consumer's own `Port` and port-range check belong to the worked-demo phase. On 2026-09-13 the
warning-clean `-Werror` build and the complete 2,536/2,536 core host-static gate passed, with the demo
consumer's 150/150 beside it.

Routing the runtime dependency package through the shared producer needed the
`lifecycle-dependency-internal` private library to depend on the new leaf, which is what keeps the
`Port` a test sees through that library identical to the one it sees through
`HostBootstrap.Network`.

### Sprint 21.6: One fenced admission path [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/RoleLifecycle.hs`,
`core/hostbootstrap-core/test/RoleLifecycleSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/composition_methodology.md`

#### Objective

The one-use lifecycle admission has one consume path and one reopen path, the ones the service runtime calls.
A Consumed row reopens a plan only while no run has started from it, so a lost acknowledgement is recoverable
and a duplicated activation is not a second run.

#### Deliverables

- `withRuntimeRolePlanForRequest` and `resumeRuntimeRolePlanOpenForRequest` are the only consume and
  reopen entries. One private consume core and one private reopen core hold the store-origin check, the
  `ProtectedVersionMismatch` → `RoleAdmissionAlreadyConsumed` mapping, and the consumed-row match.
- `RolePlan` privately carries its admission key and the version of the Consumed row it was opened from.
  Before Prereq, `runRoleLifecycle` compare-and-swaps that row from `consumed <digest>` at that version to
  `opened <digest>` inside `withProtectedEntry` on the store it is given. A version mismatch exits through
  `exitWithNoRoleResources` with `the lifecycle admission was already opened`, before any callback runs.
- The reopen entry hands out a cursor only for a row reading `consumed <digest>`; of two reopeners of one
  row, exactly one wins the `opened` transition. A row reading `opened <digest>` refuses with
  `RoleAdmissionAlreadyConsumed`.
- `withRoleLifecycleAdmission` classifies `opened <digest>` as `RoleAdmissionRefused` naming the admission
  key, never as `RoleAdmissionOpenUnknown`.

#### Validation

Every consume, reopen, origin, and fence case in `RoleLifecycleSpec` drives the request-indexed entries, and
each refusal the service runtime can receive from admission is produced by a test. The sprint closes when the
cases below and the progress above exist and pass under `cabal test all` from `core/`.

#### Progress

On 2026-11-28 the `opened` fence landed: `RolePlan` privately carries its admission key, the Consumed row's
version, and the role-plan digest; `runRoleLifecycle` compare-and-swaps the row to `opened <digest>` inside the
supplied store before Prereq and exits through `exitWithNoRoleResources` with `the lifecycle admission was
already opened` on a version mismatch. `withRoleLifecycleAdmission` classifies `opened <digest>` as
`RoleAdmissionRefused` naming the key. `RoleLifecycleSpec` gained "a completed run opens the admission" and "two
reopeners of one Consumed row: exactly one runs" (the consume's cursor discarded unused, the first reopener
runs to Exit, the second turns at Prereq with an empty trace). `ActivationSpec`'s installed-service case now
asserts that a second run of a completed activation is refused rather than re-run. The lifecycle opens its own
store entry, so the spec helpers run it after the admission entry closes. `RoleLifecycleSpec` 55/55 and
`ActivationSpec` pass; the sprint's closing gate has not been run.

On 2026-12-06 UTC, the staged role fixtures rendered the real narrowed wire and decoded it through
the finalized service registry. The tests use the existing package-private specification reindex and
stable registered service names. Punctuation outside the service grammar remains covered at the
protected lease-key boundary. The focused admission and activation suites are checking the single
request-indexed consume and reopen paths. The focused build passed all 146 role and activation cases,
including ten request mismatches that leave the exact admission row unchanged.

The landed fixture renders a genuine narrowed role wire, reindexes the finalized registry,
and decodes the selected program with the same entry the service runtime uses. The
focused run covers the five request coordinates against both entries, matching and
conflicting persisted rows, a read failure, reservation recovery, competing cursors,
and cross-store refusal. The two unindexed entries have been removed.

The complete core suite passed all 5,964 tests on 2026-12-06.

#### Remaining Work

None.

### Sprint 21.7: Retain the inspecting frame in the execution package [Done]

**Status**: Done
**Implementation**:
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Execution/Internal.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Reconcile.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Chain.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/network_reachability.md`

#### Objective

Give an executing node the context of the matching frame in its admitted configuration.

#### Deliverables

- Carry the frame context in the execution package. Use it only when the configuration and executing node
  name the same frame.
- Keep the reverse executor's descriptive node independent of forward inspection metadata.

#### Validation

The core library compiled with the execution-package frame projection, and the complete
core suite passed all 5,964 tests on 2026-12-06.

#### Remaining Work

None.

### Sprint 21.7a: Carry the frame through cluster admission and the dependency route [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Command/LifecycleEntry.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Cluster/Reconcile.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Dependency/Internal.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/network_reachability.md`

#### Objective

Carry the admitted inspection frame and the producer's exact runtime commitment into the exposure boundary.

#### Deliverables

- Make the root Up bridge preserve the project configuration dictionary needed by execution projection.
- Expose the inspecting frame context held by the settled cluster's exact plan or execution package.
- Give the cluster successor access to the committed backend origin after its dependency admission.

#### Validation

The focused core run exercised direct inspection and the authenticated routed successor.
The complete 5,964-case core suite passed on 2026-12-06.

#### Remaining Work

None.

### Sprint 21.7b: Index each resolved exposure by its inspection [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Cluster/Backend.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Network.hs`,
`core/hostbootstrap-core/src/HostBootstrap/RegistryPlan.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/network_reachability.md`

#### Objective

Give each loopback exposure the scope its relay inspection observed and carry runtime identity across the
network boundary as typed coordinates.

#### Deliverables

- Derive the local scope from the inspected frame's placement and ancestry.
- Retain one `ScopeName` for the inspected set. Commit that scope and the complete mapping set to the
  routed dependency, and verify both before opening a routed exposure.
- Project an inspected `ResolvedExposure network lifecycleScope planId clusterId service` through the
  sole local projection, `resolvedLocalExposure`. Keep the earlier leaf `HostBootstrap.Network.Scope`
  as the shared vocabulary.
- Keep the relay, cluster generation, and ownership operation in the typed `RuntimeIdentity` record.
  Blob-route observation checks that a fresh inspection comes from the plan's network scope.
- Document the authority-text check for `clusterOnlyEndpoint` and the scope retained by an inspected
  loopback endpoint.

#### Validation

The 232 focused cases passed on 2026-12-06, exercising scope recovery, typed runtime
identity, and local projection. Sprint 16.111 records both passing cluster gate legs.

#### Remaining Work

None.

### Sprint 21.7c: Consume the inspected network scope in the demo [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/test/ClusterBackendSpec.hs`, `core/hostbootstrap-core/test/ChainSpec.hs`, `core/hostbootstrap-core/test/ClusterReconcileSpec.hs`, `core/hostbootstrap-core/test/HandoffSpec.hs`, `core/hostbootstrap-core/test/ProjectPlanSpec.hs`, `core/hostbootstrap-core/test/ClusterWorkloadSpec.hs`, `core/hostbootstrap-core/test/SessionSpec.hs`, `core/hostbootstrap-core/test/RegistryPlanSpec.hs`, `core/hostbootstrap-core/test/CompileFailSpec.hs`, `core/hostbootstrap-core/test/SealedExportInventory.hs`, `core/hostbootstrap-core/test/compile-fail/CoerceResolvedExposureRoles.hs`, `core/hostbootstrap-core/test/compile-fail/RelabelVmExposureAsHost.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/network_reachability.md`

#### Objective

Use the inspecting frame's local projection in the worked registry, port exposure, and blob-route cases.

#### Deliverables

- Test a host-frame inspection and the independently inspected runtime identity. Reject both a
  relabelled VM endpoint and a transposed runtime coordinate at compile time.

#### Validation

On 2026-12-06 the 232-case focused core run passed in 671.07 seconds. It exercised direct
and routed relay inspection, registry-plan observations, role-coercion and VM-to-host
relabel refusals, and the documentation validator. Four fixture placements all retained
their expected host-local or VM-local scope. All 205 demo tests passed in 3.13 seconds in
`cabal test hostbootstrap-demo-test`. The full core and demo workspace runs each reported 14 failures among 5,964 core tests. Three
reported source contracts still pinned the previous chain constraint, the audited cluster
plan imports, and the selected test-only decoder import. Eleven adversarial fixtures
rebuilt execution packages without their new frame context. Those fixtures now retain
the frame context while changing only their chosen adversarial input. The revised
signature and narrow imports are pinned. A focused rerun passed all 14 corrected tests
in 118.88 seconds. The complete `cabal test all` reruns on x86_64 Ubuntu 24.04.5 with GHC 9.12.4 and
Cabal 3.16.1.0 passed all 5,964 core cases from `core/` in 1,797.10 seconds and
all 5,964 core cases from `demo/` in 1,802.29 seconds. All 205 demo cases passed
in 3.73 seconds in the demo workspace rerun.

#### Remaining Work

None.

### Sprint 21.8: The blob-route observation is minted from an inspection and an answer [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/RegistryPlan.hs`, `core/hostbootstrap-core/test/RegistryPlanSpec.hs`, `core/hostbootstrap-core/test/CompileFailSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/network_reachability.md`,
`documents/engineering/in_cluster_registry.md`

#### Objective

`settleBlobRoute` refuses an observation whose service, port, relay, generation, operation, or revision
differ from the plan. Those checks only mean something if the observation records what was dialled and who
answered. Today `BlobRouteObservation (..)` is a public record, and its one producer copies those fields from
the plan it is checked against. Only the status and the `Location` text are actually observed. This sprint
makes the observation a value only a probe result can produce.

#### Deliverables

- `BlobRouteObservation` is exported without its constructor. Its one producer takes the service, dialled
  port, relay, generation, and operation from a `ResolvedExposure`, which only the backend's relay inspection
  mints. It takes the status and the `Location` authority from the probe's
  `curl -w "%{http_code} %{redirect_url}"` answer.
- The inspection a route observation uses is run for that probe, after the blob HEAD's preconditions. It is
  never the inspection the plan was built from, so a different relay, generation, or operation answering on
  the dialled port refuses.
- The observation records the `Location` authority only. `settleBlobRoute` refuses every authority other
  than the planned store's, so the store's scope follows from that equality and the plan's `Reachability`
  witness rather than from a caller's claim.
- An unreadable answer refuses with a typed `RegistryPlanError`, not a caller-side string.

#### Validation

`RegistryPlanSpec` builds every observation through the producer from runtime-exposure fixtures and literal
answers, and a compile-fail fixture rejects a hand-built observation. The sprint closes when the cases below
exist and pass under `cabal test all` from `core/`.

#### Progress

On 2026-11-28 `BlobRouteObservation` became abstract: `blobRouteObservation` builds it from a `ResolvedExposure` and the
probe's `"<status> [<Location URL>]"` answer, `observedRedirect` is the authority only, the scope guard in
`settleBlobRoute` is gone, and an unreadable answer is `BlobRouteUnreadable`. An in-cluster plan has no relay to
inspect, so `clusterBlobRouteObservation` builds its observation from the plan's own service and port with no runtime
identity. The demo's parseBlobRouteAnswer is deleted and `awaitBlobRoute` runs a fresh `withDemoResolvedExposure`
inspection around the blob HEAD. `RegistryPlanSpec` builds every observation through the producers, including an
inspection of a second relay refused with `a different runtime exposure identity`, a different published port, and
unreadable answers; `ForgeBlobRouteObservation.hs` is registered. The focused run of `RegistryPlan`, the new fixture
and `AuthoritySpec` passed 434 of 434. The closing gate then passed: `cabal test all` from `core/` and from `demo/` (`-w ghc-9.12.4`) each
ran 5748 tests with none failing, after `RegistrySpec`'s source guard was updated for the renamed
`resolvedExposureRuntimeIdentity` accessor.

#### Remaining Work

None.

### Sprint 21.9: The forwarded Docker Hub credential is exact and scrubbed [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Registry.hs`,
`core/hostbootstrap-core/test/RegistrySpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/registry_credentials.md`

#### Objective

The forwarded payload holds Docker Hub entries and nothing else, and the in-container half removes every
trace of the credential when its action ends. Today `isDockerHubKey` keeps any key containing `docker.io`,
and the credential lifecycle that `withForwardedRegistryAuth` and `discoverHostRegistryAuth` implement is not
called by any test.

#### Deliverables

- A Docker Hub entry is selected by exact match after normalisation (drop an `https://` or `http://` prefix
  and a trailing `/`, lowercase) against `index.docker.io/v1`, `index.docker.io`, `docker.io`, and
  `registry-1.docker.io`. The module Haddock and the `isDockerHubKey` comment name exactly that set.
- A Hub entry without a non-empty inline `auth` or `identitytoken` is not a credential.
- `withForwardedRegistryAuth` writes the payload as UTF-8 bytes and removes its temporary directory even when
  the write fails. It unsets `HOSTBOOTSTRAP_REGISTRY_AUTH` for the action and restores the prior
  `DOCKER_CONFIG` whatever the action does.
- `discoverHostRegistryAuth` reads `$DOCKER_CONFIG/config.json` and yields `Nothing` for an absent or
  unreadable file.
- The module header and the `RegistryAuth` Haddock state what the type guarantees and no more: the
  constructor is hidden, `Show` is redacted, and there is no Dhall or JSON instance, so the library never
  writes the credential into Dhall, a `show`-based log, or a generated artifact. `registryConfigPayload`
  returns the raw bytes, and a caller holding them can log or persist them.

#### Acceptance cases

`RegistrySpec` covers each key spelling, each non-credential entry shape, and the full credential lifecycle,
including an action that throws. The sprint closes when the cases below exist and pass under
`cabal test all` from `core/`.

#### Progress

`isDockerHubKey` is the exact normalised match; `withEphemeralDockerConfig` writes UTF-8 bytes inside its own
`bracket` so a failed write still removes the directory and restores `DOCKER_CONFIG`; the module and
`RegistryAuth` Haddocks state the narrower guarantee; `registry_credentials.md` follows. `RegistrySpec` covers
each spelling, the non-credential and look-alike keys, a throwing action (auth variable unset, byte-exact
payload with `é`, `DOCKER_CONFIG` restored, directory gone), an unset `DOCKER_CONFIG`, and discovery from a
valid, absent, and directory config.

#### Validation

`RegistrySpec` passed 30 of 30 and `DocValidatorSpec` 22 of 22; `cabal test all` from `core/` and from `demo/` each
passed 5,780 of 5,780 on 2026-11-30, with `check_code` clean and `test_all` at 384 passed.

#### Remaining Work

None.

### Sprint 21.10: Credential forwarding without interpreter text [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Registry.hs`,
`core/hostbootstrap-core/internal/effect/HostBootstrap/Effect/Run.hs`,
`core/hostbootstrap-core/src/HostBootstrap/CLI.hs`,
`core/hostbootstrap-core/test/RegistrySpec.hs`, `core/hostbootstrap-core/test/EffectSpec.hs`,
`core/hostbootstrap-core/test/HandoffSpec.hs`, `core/hostbootstrap-core/test/SealedExportInventory.hs`,
`core/hostbootstrap-core/test/Spec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/registry_credentials.md`

#### Objective

Replace the two Registry shell wrappers with a typed Docker operation of the project's
installed binary. Keep the shared runner responsible for launching and capturing Docker.

#### Deliverables

- Fold the container argv and the installed provider binary through the ordinary `foldLeaf`
  boundary. The authenticated container invocation adds `-e HOSTBOOTSTRAP_REGISTRY_AUTH`.
- Read the credential on standard input. Give the Docker child a temporary configuration
  for builds and pulls or the forwarded variable for a container run.
- Preserve the anonymous lift, and decline an authenticated plan for config-delivering layers.
- Keep interpreter text out of `Registry.hs` with a source guard.

#### Validation

On 2026-12-06 the core library compiled and 227 focused Registry, Effect, and CLI cases
passed in 55.96 seconds. They include exact provider dispatches, a real Docker fixture subprocess
for the run and pull entries, and the child-only environment. The complete core and demo
workspace runs recorded in Sprint 21.11b passed.

#### Remaining Work

None.

### Sprint 21.10a: Build and pull through the installed provider binary [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Ensure.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/registry_credentials.md`

#### Objective

Use the typed Registry operation for the core build and pull contract.

#### Deliverables

- Call the installed provider binary for authenticated builds and pulls. These operations run
  after the guest bootstrap has established the binary.
- Supply the build directory and Dockerfile as explicit guest paths. Keep the pinned base
  identity, build arguments, and WSL2 retry policy.
- Describe any future forwarding before the binary is established with the guest bootstrap vocabulary.

#### Validation

On 2026-12-06 all 205 demo cases passed in 3.31 seconds. The VM build case pins the typed
Docker operation, the guest Dockerfile, and the transferred context. The complete demo workspace
run recorded in Sprint 21.11b passed with the core credential cases.

#### Remaining Work

None.

### Sprint 21.11: Admit the credential channel in the lifecycle route [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Registry.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Handoff/Process/Route.hs`,
`core/hostbootstrap-core/src/HostBootstrap/CLI.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/registry_credentials.md`

#### Objective

Carry the host's forwarded Docker Hub credential across the admitted forward route to
the project container.

#### Deliverables

- Select a bounded credential prelude on the private provider pipe or the child-only
  Docker environment on the immediate container launch.
- Add the registry variable name to Docker argv only when the launch carries a credential.
  Keep payload bytes out of argv, project configuration, and the lifecycle journal.
- Consume the provider prelude before the normal exchange. The container entry consumes
  its forwarded variable once through `withForwardedRegistryAuth`.

#### Validation

The integrated core library compiled with both credential channels. The focused run
on 2026-12-06 passed all 309 cases, including the exact authenticated and anonymous
route vectors. The complete core and demo workspace runs recorded in Sprint 21.11b passed.

#### Remaining Work

None.

### Sprint 21.11a: Forward the outer host login on each admitted edge [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Command/LifecycleEntry.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command/Child.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Handoff/Process.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/registry_credentials.md`

#### Objective

Discover the credential at the outer launch and pass that exact typed value through
the storeless provider frame to its next forward descent.

#### Deliverables

- Use the existing lifecycle process owner for both transports. A VM receives its
  credential over its private child pipe. A container receives it from its Docker child.
- Preserve anonymous launches and the existing reverse protocol.

#### Validation

The integrated 309-case run passed in 162.14 seconds on 2026-12-06. Its forward process
and recursive lifecycle cases verified admission, the child environment, and teardown.
The complete runs in Sprint 21.11b also passed the forward and reverse process suites.

#### Remaining Work

None.

### Sprint 21.11b: Verify both credential routes through the project container [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/test/RegistrySpec.hs`,
`core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`,
`core/hostbootstrap-core/test/HandoffSpec.hs`,
`core/hostbootstrap-core/test/ProjectPlanSpec.hs`,
`core/hostbootstrap-core/test/SealedExportInventory.hs`,
`core/hostbootstrap-core/test/Spec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/registry_credentials.md`

#### Objective

Exercise the installed root, provider, and project container binaries over the actual
private handoff pipes with a fixture login and without one.

#### Deliverables

- Compare exact argv at both crossings. Read the projected fixture credential from the
  container's launch environment and verify the anonymous launch has no credential.
- Use a private fixture Docker config for both cases. Keep existing process guards
  pinned to the admitted route and its one process owner.

#### Validation

On 2026-12-06 both end-to-end cases passed in 1.59 seconds with the installed fixture
binaries. A buffered prelude reader previously left offer bytes in the Handle's buffer
before the private receiver duplicated standard input. The provider now reads exactly
the prelude from the descriptor. The authenticated case proves that the fixture credential
crosses both edges, and the anonymous case pins the launch without a credential. The
first complete core run found one failure among 5,965 cases. The Registry Docker fixture
now uses the shared fixture environment helper. The focused Registry and portability
rerun passed all 61 tests in 14.73 seconds. On 2026-12-06 the corrected
`cabal test all` run from `core/` passed all 5,965 tests in 1,956.75 seconds.
`cabal test all` from `demo/` passed the same 5,965 core tests in 1,974.98 seconds,
all 205 demo tests, and the provider fixture driver. `poetry run python -m
hostbootstrap.check_code` passed, and `poetry run python -m hostbootstrap.test_all`
passed all 384 cases at 100% coverage.

#### Remaining Work

None.


### Sprint 21.12: A route witness names the plan it was settled for [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/RegistryPlan.hs`, `core/hostbootstrap-core/test/RegistryPlanSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/network_reachability.md`

#### Objective

A `ReadyBlobRoute` holds only the plan revision. Core refuses a zero revision and generates none, and the
worked consumer builds every registry plan at revision `1`, so a replacement plan that keeps the revision
but changes the store or the exposure's runtime identity is indistinguishable to the witness. The
`InvalidRegistryRevision` comment calls the revision "generative", which nothing enforces. This sprint
binds the witness to the plan it was settled for.

#### Deliverables

- `ReadyBlobRoute` carries the settled plan's identity: revision, store authority, delivery, and the
  exposure's relay identity, cluster generation, ownership operation, and host port.
- `readyBlobRouteFor :: RegistryPlan client store lifecycleScope planId clusterId service ->
  ReadyBlobRoute client store lifecycleScope planId clusterId service -> Either RegistryPlanError ()`
  accepts a witness only against the plan it was settled for, and refuses any other with
  `BlobRouteStalePlan` naming the first differing field.
- `InvalidRegistryRevision` documents the rule core enforces, a strictly positive revision; telling
  replacements apart is the witness identity's job, not a caller-generated revision.
- The worked consumer's `pushImageBlob` checks its witness against the plan it pushes through before it
  pushes.

#### Acceptance cases

`RegistryPlanSpec` settles a route against one plan and checks it against same-revision replacements. The
sprint closes when the cases below exist and pass under `cabal test all` from `core/`.

#### Progress

`ReadyBlobRoute` carries a `PlanIdentity` (revision, store authority, delivery, service, port, runtime
identity); `readyBlobRouteFor` and `BlobRouteStalePlan` are added; the `InvalidRegistryRevision` comment says
strictly positive; the demo's `pushImageBlob` takes the plan and checks before pushing. `RegistryPlanSpec`
passed 32 of 32 including a case that accepts the witness against its own plan and refuses a same-revision plan
over another store (naming `store`) and a different revision. The runtime-identity refusal from a second
relay's plan is not exercised: a second inspection carries different nominal scope indices, so the type
system already refuses to pair its plan with the first witness.

#### Validation

Focused `RegistryPlanSpec` and `DocValidatorSpec` passed and the demo builds; `cabal test all` from `core/` and
from `demo/` each passed 5,780 of 5,780 on 2026-11-30, with `check_code` clean and `test_all` at 384 passed.

#### Remaining Work

None.

### Sprint 21.13: The role phase machine hashes through Digest [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/RoleLifecycle.hs`
**Substrates**: none
**Contracts checked**: `DEVELOPMENT_PLAN/system-components.md`

#### Objective

`HostBootstrap.Digest` exports the lowercase-hex `sha256Hex`, and the role phase machine derives its role
plan-draft digest and role admission keys with that export rather than with a byte-identical local copy, so a
draft digest recomputed by the signing broker cannot drift from the one the role compares against.

#### Deliverables

- `RoleLifecycle` imports `sha256Hex` from `HostBootstrap.Digest` and defines no SHA-256 helper of its own.
- `rolePlanDraftDigest` and `roleAdmissionKey` keep the bytes `RoleLifecycleSpec` pins.

#### Validation

`RoleLifecycleSpec` passes unchanged inside `cabal test all --ghc-options=-Werror` from `core/`, and the host
static gate (§ JJ) passes.

Closing evidence, 2026-11-09, native Windows 11 Pro 10.0.26300 (GHC 9.12.4, Cabal 3.16.1.0): `RoleLifecycle.hs`
no longer defines `sha256Hex` and imports it from `HostBootstrap.Digest`; `RoleLifecycleSpec` passes unchanged
inside the warning-clean `cabal test all` from `core/`.

#### Remaining Work

None.

### Sprint 21.14: The registry and network Haddocks name the generic object store [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/RegistryPlan.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Network.hs`
**Substrates**: none
**Contracts checked**: `documents/architecture/network_reachability.md`

#### Objective

Phase 12 names the in-cluster S3 store by its role (`ObjectStoreResource`, family key
`project:deploy-object-store`). The `RegistryPlan` and `Network` module Haddocks illustrate a pod-reachable
store address with the product-named `minio.default.svc:9000`; their example address names the same role.

#### Deliverables

- The `RegistryPlan.hs` and `Network.hs` module Haddocks use the generic address
  `object-store.default.svc:9000`.
- No code, export, or durable byte changes.

#### Validation

`cabal test all` from `core/` passes, and no production source under `core/hostbootstrap-core/src/` contains
the text `minio`.

Closing evidence, 2026-11-09, native Windows 11 Pro 10.0.26300 (GHC 9.12.4, Cabal 3.16.1.0): the `Network.hs` and
`RegistryPlan.hs` module Haddocks use `object-store.default.svc:9000`, the `Network.hs` and `Lift.hs` mentions of the
product name are reworded to the generic object store, no production source under `core/hostbootstrap-core/src/`
contains the text `minio`, and the warning-clean `cabal test all` from `core/` passed.

#### Remaining Work

None.


### Sprint 21.15: Network reachability admission mutation proof [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/network-scope/HostBootstrap/Network/Reachability.hs`, `core/hostbootstrap-core/src/HostBootstrap/Network.hs`,
`core/hostbootstrap-core/test/EndpointScopeAdmissionSpec.hs`, `core/hostbootstrap-core/test/RegistryPlanSpec.hs`,
`quality/network-reachability/mutation.json`, `quality/network-reachability/test/Main.hs`, `quality/scopes/21.yaml`
**Substrates**: linux-cpu
**Contracts checked**: [mutation and gate evidence](../documents/engineering/gate_evidence.md), [plan standard](development_plan_standards.md).

#### Objective

Bind a reviewed, buildable source variant in which an endpoint for another reachability scope is admitted to one exact case in RegistryPlanSpec.

#### Deliverables

The core suite and isolated fixture register the same foreign-scope case. The closed reachability relation, its two
index projections, `decideReachability` and `reachableFrom` move unchanged out of `HostBootstrap.Network` into the leaf
module `HostBootstrap.Network.Reachability` beside `HostBootstrap.Network.Scope`, the way the port vocabulary already
sits below the cluster backend, so the isolated prefix compiles the production relation without the backend the
endpoint vocabulary imports. `HostBootstrap.Network` re-exports every moved name and its export list does not change.
The mutation catalog identifies the source line that decides whether a client scope reaches an endpoint scope, the exact
replacement that decides it from the client's own scope twice so that every endpoint scope is admitted, the case path
and the observed failure expected from the variant. The independent assertion states the four legal client and
endpoint pairs as literals and compares them with the pairs the relation admits across all nine scope pairs, so the
expected answers do not come from the decision they check.

#### Validation

On the unmodified candidate prove that the client cannot resolve the foreign endpoint for that frame. In isolated scratch run the same case and require its designated assertion to detect the variant. Record source, selector, build, assertion, result and cleanup. A build or setup failure supplies no kill.

On 2026-12-15, native x86_64 Ubuntu 24.04.5 LTS on matt-caledon-desktop ran
`cabal test --offline network-reachability-controls --test-show-details=direct` from `quality/network-reachability/`
with GHC 9.12.4 and Cabal 3.16.1.0. Both isolated candidates built under the core warning policy.
The healthy executable listed and passed exactly “hostbootstrap-core.RegistryPlanSpec.the reachability relation.every supported pair is reachable and every other pair is not”.
The rebuilt variant had a different executable digest. The same single case failed with the expected
“expected: [(HostLocal,HostLocal),(VmLocal,VmLocal),(VmLocal,ClusterOnly),(ClusterOnly,ClusterOnly)]” and the observed “but got: [(HostLocal,HostLocal),(HostLocal,VmLocal),(HostLocal,ClusterOnly),(VmLocal,HostLocal),(VmLocal,VmLocal),(VmLocal,ClusterOnly),(ClusterOnly,H …”. The qualification passed in
14.88 seconds and removed its temporary prefix.

The original network reachability source had SHA-256
d61362e8547ed1d580469c3d0f59c00493b3b3c3ec126e50a4cd7c7e3064a667.
The scratch variant had SHA-256
c8d573dd45ed0e478a2a59ef70cdbb97fc146eeaf75b359bc175199747a3ef8b.
The checkout's source digest still matched the healthy candidate after the run. The documentation
gate passed and the scope digests of Phase 3, Phase 4, Phase 5, Phase 6, Phase 7, Phase 8, Phase 9, Phase 10, Phase 11, Phase 12, Phase 13, Phase 14, Phase 17 and Phase 18 matched their recorded evidence.
The same fully qualified case also passed through the assembled core test component on this host. Each quoted failure fragment is the leading part of the one the manifest records.

On 2026-12-15, the unfiltered native core gate passed all 6,121 core cases in
3865.84 seconds, run once in a build copy of the checkout that held every isolated-proof file landed for Phases 7 to 18 and 21 and the same covered-scope digest for this phase.

On 2026-12-15 a layout repair of this phase's document expired the covers digest recorded above, and this sprint
refreshes it. Two legacy level-2 “Completion Evidence” headings inside Sprint 21.3 ended the sprint region of the
digest's projection, so closing this sprint had moved the digest from b6c883f5cea8c97448db127b6495e0e07efda3d86c494b14ba3460031510ae53
to 004bbc3334d8b13c30b44acefaf780688af30a9176c9ff9b13b5cbedf640a962; Phases 15 and 16 had the same defect and the
repair is the same. The two headings are now level-4 subsections of Sprint 21.3 and its second legacy list of remaining
work is retitled, which moves the covers digest to 56b857fddd817d15db04b27ab63c876712c599ced91739f0dd49034541ff7b68 and leaves closure edits inert. No covered source changed:
the final sources under the earlier layout measure 004bbc3334d8b13c30b44acefaf780688af30a9176c9ff9b13b5cbedf640a962, and
a comparison of every file shows the CPU guest ran the same covered sources.

The isolated qualification ran again on the final tree on matt-caledon-desktop and passed in 14.39 seconds with the same
source hashes. The same candidate then ran `cabal test all --test-show-details=direct` from `core/` in the dedicated
x86_64 Ubuntu 24.04.5 CPU guest (an Incus 6.0.0 virtual machine with 10 vCPU, 24 GiB of memory, Linux 6.8.0-151-generic,
nested KVM and GHC 9.12.4 with Cabal 3.16.1.0) and passed all 6,123 core cases in 5985.90 seconds, 6,149 seconds in all
with the live provider confirmation on. The guest's default soft open-file limit of 1,024 had failed 95 of 6,123 cases on
the first attempt, so this run raised it to 1,048,576 (Sprint 25.31 owns the repair of the suite's open-file appetite).
The focused case “governed documentation conforms to the standard” passed on the repaired tree on the desktop in 125.85
seconds and in the guest in 66.00 seconds, where the guest and the checkout measured the same digest, and passed on the
closed tree on the desktop in 52.28 seconds.

#### Remaining Work

None.

### Sprint 21.16: Re-run the declared gate under the one-machine standards [Done]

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

On 2026-12-18 the declared gate ran unchanged on this desktop and its dedicated guest. `cabal test all` from `core/` is the clean guest sweep of 2026-12-17 to 2026-12-18 over the same tree: 6,324 of 6,324 cases passed in 5,726.65 seconds in the dedicated x86_64 Ubuntu 24.04.5 CPU guest of this desktop (Linux 6.8.0-151, nested KVM, Incus 6.0.0, Docker 29.1.3, Kind 0.32.0) with the soft open-file limit at 1,048,576 and the live provider confirmation set, after the same command passed on the desktop itself (Sprint 2.15 and Sprint 13.73). From the isolated control directory, `cabal test --offline network-reachability-controls --test-show-details=direct` passed on the desktop (1 case in 12.38 seconds). No source covered by this phase was edited during these runs; the Phase 21 covers digest measured 91eaafa9c851a0d50e12f07c703fad25258ac9f0eaf0fa4b1c388965746bfc03 after them and again after the closure edits.

#### Remaining Work

None.

## Recorded runs

These dated rows cover the commands and inputs recorded at the time. The current gate additionally
requires the open qualifications above.

**Gate evidence**: 2026-12-15 ; x86_64 Ubuntu 24.04 desktop with Linux 7.0.0-44-generic, GHC 9.12.4 and Cabal 3.16.1.0, and a dedicated x86_64 Ubuntu 24.04.5 CPU guest with Linux 6.8.0-151, nested KVM, Incus 6.0.0 and QEMU 8.2.2 ; `cabal test all --test-show-details=direct` from `core/` in the CPU guest with the soft open-file limit at 1,048,576 (6123 of 6123 cases in 5,985.90 s) and `cabal test --offline network-reachability-controls --test-show-details=direct` from `quality/network-reachability/` ; pass ; covers 56b857fddd817d15db04b27ab63c876712c599ced91739f0dd49034541ff7b68
**Gate evidence**: 2026-12-15 ; matt-caledon-desktop, native x86_64 Ubuntu 24.04.5 LTS, Linux 7.0.0-44-generic, GHC 9.12.4, Cabal 3.16.1.0 ; `cabal test all -j1 --test-show-details=direct --test-option=--hide-successes --test-option=--hide-progress --test-option=--color=never` from `core/` and `cabal test --offline network-reachability-controls --test-show-details=direct` from `quality/network-reachability/` ; pass ; covers b6c883f5cea8c97448db127b6495e0e07efda3d86c494b14ba3460031510ae53

**Gate evidence**: 2026-12-06 ; x86_64 Ubuntu 24.04.5 LTS, Linux 7.0.0-44-generic, GHC 9.12.4,
Cabal 3.16.1.0 ; `cabal test all -j2 --test-show-details=direct --test-log=/dev/null
--test-machine-log=/dev/null --test-option=--hide-successes` from `core/` ; pass ; covers in-gate

## Remaining Work

None.

## Documentation Requirements

**Architecture contracts:**
- `documents/architecture/network_reachability.md` — scope-indexed endpoints and proof-gated delivery.
- `documents/architecture/composition_methodology.md` — the role phase machine.

**Engineering contracts:**
- `documents/engineering/composition_patterns.md` — using the role machine.

**Cross-references to verify:**
- `development_plan_standards.md` § GG and § AA name this phase as the owner of these algebras.
