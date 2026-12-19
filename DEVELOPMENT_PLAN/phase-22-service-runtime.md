# Phase 22 — Service runtime

**Status**: Done
**Depends on**: Phase 20 (`test` and `context` command semantics), Phase 21 (composition and network algebra)
**Substrates**: linux-cpu
**Gate**: `cabal test all` from `core/`, plus a live `service run` from `core/` on linux-cpu
and `cabal test --offline routed-service-controls --test-show-details=direct` from `quality/routed-service/` to qualify the
uncovered-route and dropped-engine assertions on the isolated prefix.
Also qualify the service-owned routed Playwright fixture and exact expected/collected/completed inventory on a deployed route with
`HOSTBOOTSTRAP_ROUTED_SERVICE_LIVE=1 cabal test --offline routed-service-live --test-show-details=direct` from `quality/routed-service/`.
**Gate kind**: deferred
**Gate evidence**: 2026-12-18 ; matt-caledon-desktop (native x86_64 Ubuntu 24.04.5 LTS, Linux 7.0.0-44-generic, Docker 29.10.1) and a dedicated x86_64 Ubuntu 24.04.5 CPU guest with Linux 6.8.0-151, nested KVM, Incus 6.0.0 and QEMU 8.2.2, GHC 9.12.4 and Cabal 3.16.1.0, Docker 29.1.3, Kind 0.32.0, Kubernetes and kubectl 1.36.1 and Helm 4.3.1 ; `cabal test all --test-show-details=direct` from guest `core/` with the soft open-file limit at 1,048,576 (6324 of 6324 cases in 5,726.65 s) and the live `service run` through the guest's `cabal test hostbootstrap-core:test:hostbootstrap-core-test --test-options='--pattern CLISpec'` from guest `core/` (168 cases in 156.03 s) and `cabal test --offline routed-service-controls --test-show-details=direct` (1 of 1 in 32.96 s) and `HOSTBOOTSTRAP_ROUTED_SERVICE_LIVE=1 cabal test --offline routed-service-live --test-show-details=direct` (2 of 2 in 181.52 s over the published cpu base image pulled to the desktop's Docker for this run) from `quality/routed-service/` ; pass ; covers a17775d1d94a3ed9fa1107ba2aac595271ae97f8b8d8c7d703c5eda0d8715625
**Evidence covers**: `quality/scopes/22.yaml` `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service.hs` `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service` `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Activation.hs` `core/hostbootstrap-core/src/HostBootstrap/Command.hs` `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/RoleLifecycle.hs`

> **Purpose**: Make a project's long-running workload a service variant, selected by a signed activation and
> reached through one fixed command, driven by the role phase machine.

## Phase Objective

`project up` *deploys* a service; `service run` *is* the service. A project therefore defines no long-running
verb of its own — a web server is `service run` on its `Web` variant. This phase fixes the command surface, the
typed selection, and the immutable payload a handler receives, and adopts the role machine at the real call
site.

It also owns the crash-safety layer `development_plan_standards.md` § AA lists as target: the runtime holds
role receipts in process memory and journals nothing per service effect, so Sprints 22.10 through 22.13 add a
durable per-call service-effect journal, durable role receipts, predecessor-instance recovery, and an
exclusive-lease transfer barrier.

## Sprints

### Sprint 22.1: The `service` command surface [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command.hs`, `core/hostbootstrap-core/test/CLISpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/hostbootstrap_core_library.md`

#### Objective

Three verbs, closed at this layer. With `service` in place the core command surface is complete, so this
sprint also pins the whole top-level verb list against the parser both entrypoints build.

#### Deliverables

- `service init`, `service schema`, and `service run` are the whole surface; a project contributes variants, not
  verbs. There is no `service down`.
- `service init` writes a service-configured `<project>.dhall` whose context kind is `ClusterService`
  (`initParserInfo … Context.ClusterService`).
- `service schema` emits the registered variants, the full project schema, and the role-wire schema families as
  one exact snapshot, pinned whole by a golden test.
- The variant `service run` executes is the one the signed activation names (`activationService`). `service run`
  reads no project config: it takes three absolute platform-installed coordinates —
  `HOSTBOOTSTRAP_SERVICE_ACTIVATION` (the immutable revision directory), `HOSTBOOTSTRAP_ACTIVATION_KEY`, and
  `HOSTBOOTSTRAP_AUTHORITY_STORE` — plus exactly one measured instance identity, and there is no variant
  argument or flag. A missing or relative coordinate, a revision directory whose name is not a canonical
  SHA-256 digest, and an activation naming a service the finalized registry does not hold each refuse before
  Prereq.
- The top-level parser both entrypoints build from `HostBootstrap.Command.coreCommands` offers exactly the
  five verbs `context`, `project`, `test`, `service`, and `check-code`, in that order, and no `ensure` verb.
  The exported `coreCommandNames` names that same list, and the suite holds it against the parser's own
  rendered command list rather than against a copy of the constant.

#### Acceptance cases

`CLISpec` covers a positional variant argument refused by the parser and `service run verifies activation and
dispatches exactly its signed program variant`, which runs the actual command under `withArgs` against a signed,
installed revision and shows the `accelerator` handler runs while `web` does not. `service schema lists variants
without a config` checks only that the command exits successfully, `the fixed service surface has no down command`
checks only `ExitFailure 1`, and the `service_schema_consumer.txt` golden holds only the header lines
serviceSchemaOutline keeps. Closure needs the `service init` case, the whole-output `service schema` golden, the
parser-level `down` assertion, and the activation-level refusal cases listed under Remaining Work, each asserting
its specific output or diagnostic rather than only the exit code, passing under `cabal test all` from `core/`.
Closure also requires the `CLISpec` case "core command surface has five user-facing verbs and no ensure
command" to read the parser rather than the constant: it runs `schemaFixtureOutput "top-level-help"` and
`schemaFixtureOutput "bare-top-level-help"`, takes from each output the command names listed under the
`Available commands:` heading (the first word of each indented line up to the next blank line), and asserts
each list equals `["context", "project", "test", "service", "check-code"]` and equals `coreCommandNames`, so
adding an `ensure` (or any sixth) verb to `coreCommands`, or dropping one, fails the case while the constant
stays unchanged.

#### Progress

`CLISpec` now: asserts `service init` writes a `ClusterService` config; pins the whole `service schema` output
in `test/golden/service_schema_consumer.txt` (169 lines, byte-stable across runs, no digest or path to
normalise); reads the `Available commands:` block of `top-level-help` and `bare-top-level-help` and compares each
with the five-verb list and `coreCommandNames`; asserts `service down` is rejected by the parser
(``Invalid argument `down'``) and `service --help` lists exactly `init`, `schema`, `run`; and refuses on a signed,
installed revision for each missing and each relative platform coordinate, an activation naming a service the
registry does not hold (`activation selects unknown service ghost`), and a registry whose finalized spec differs
(`does not match finalized registry`). The empty-registry case asserts the digest refusal too: a signed
activation cannot carry the digest of an empty registry, so `this binary registers no services` is unreachable
through `service run`. The two config-gate cases and withMultiRoleHostServiceConfig are deleted, and the
`serviceCommandGroup` Haddock and the `run` description now describe the signed-activation contract.

#### Validation

`CLISpec` passed 138 of 138, and `cabal test all` from `core/` and from `demo/` each passed 5,780 of 5,780 on 2026-11-30, with `check_code` clean and `test_all` at 384 passed.

#### Remaining Work

None.

### Sprint 22.2: Typed service selection and the immutable handler payload [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service/Program.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/composition_methodology.md`

#### Objective

Give a handler exactly one immutable, config-derived input.

This sprint owns core's program, selection, and interpreter. The demo's payload family and backend — its
`ListenApp` is `IO ()`, its web application binds its ports from config and writes its durable root directly,
and no demo handler uses `writeDurable`, `call`, or `work` — are the
[worked-demo phase](phase-24-worked-demo.md)'s to narrow onto the acquired listener and `writeDurable`.

#### Deliverables

- A selected service is a definition drawn from the project's finalized registry. At deploy time
  `withSelectedServiceProgram` selects the one definition whose projection of the effective project config
  answers `Just`; at run time `withDecodedServiceProgram` selects the definition the signed activation names and
  decodes the narrowed role wire through that definition's own codec. An activation naming a service the
  registry does not hold is refused at that registry lookup, before Prereq.
- One immutable config-derived payload is handed to the handler; a handler reads no ambient state and cannot
  mutate its input.
- Role parameters are least-authority: a handler receives only what its declared role needs. A
  `ProgramServiceHandler payload effects fields` takes the opaque `RoleParams specDigest configId secretDigest fields service` bundle the
  role's own projection produced, and nothing else. It carries no `LocalContextView`, so a handler that
  needs a framework datum declares it as a role field and the projection supplies it; the demo's
  accelerator takes its source root that way. The indices are universally quantified, so a handler cannot
  pair a bundle from one finalization with another's.
- **What** a handler may do is bounded by the same discipline: it returns the effect-indexed
  `ServiceProgram` of Sprint 22.2, where an undeclared effect is a compile error, so the program can request
  only the effect families its row declares and only on handles the engine supplies. The *contents* of a
  `ListenApp`, `CallRequest`, or `WorkRequest` payload are the project's own types, run by the project's own
  `ServiceBackend`: core does not inspect them. A project that instantiates `ListenApp` to `IO ()` therefore
  keeps arbitrary IO inside its listener application, and the effect row bounds that IO only as far as the
  project's payload types and backend do. Sprint 22.3 installs the signed activation the interpreter demands,
  which is why the two land together.
- The handler runs on the same bundle the validated request carries, not on a second projection of the config
  beside it. `withSelectedServiceProgram` and `withDecodedServiceProgram` retain the request, declared row,
  resource backend, payload backend, and program in one existential package.
- Selection refusals are typed and name what was registered: a config that selects no definition is refused with
  `effective project config selects no registered service` followed by the registered variants (or `this binary
  registers no services`); a config two definitions both select is refused naming each; a definition whose
  projection fails is refused with the service identity prefixed; at run time an unknown activation service, a
  role wire that is not UTF-8, and a duplicated identity are each refused by name.
- The registry-selected action enters the role machine as its serve step, narrowed to an effect-indexed program.

#### Acceptance cases

`ActivationSpec`'s signed narrowed-role execution and `CLISpec`'s `service run` dispatch case cover the
single-match selection and the immutable payload; the selection refusals listed in Deliverables need the cases
named under Remaining Work. `CommandsSpec` covers the least-authority split on the demo's own registry twice
over: the accelerator's source root is a field of its own role-wire schema family and the web family does not
carry it, and
each role's **declared effect row** is its own — the web role declares listen plus durable store, the
accelerator declares listen plus process spawn, and neither is the union, so a widening of either shows up as a
diff rather than passing silently.

`ServiceProgramSpec` covers the program against a real signed placement: an authorized program reaches the
backend once per effect with the acquired names in the handler's order, a handler receives Ready handles only
inside the closed program, `lookupAcquiredResource` misses a name outside the Ready set, a `serve` backend
failure is `EffectFailure "network-listen" …`, a durable write is read back through the interpreter, and `..`,
an embedded `/`, an absolute `/` segment, and a bare dot are each refused a durable path. Closure needs the
cases under Remaining Work: the `call` and `work` families, the durable file asserted at its exact on-disk path,
the exact `ProjectRootSegmentUnsafe` refusal for each escape including a backslash and a drive-letter segment,
every case run through `interpretServiceProgramWithReady`, and `CompileFailSpec` fixtures pinning that a project
cannot mint an `AcquiredResource`.

`RoleLifecycleSpec` covers the row against a real signed ceiling in both directions: a narrower row is admitted
at its own row and drops the ceiling's lease requirement, the exact ceiling is admitted and keeps it, an empty
row is admitted under any ceiling, and a row naming an effect outside the ceiling is refused by service and
effect name. `CompileFailSpec`'s `UndeclaredServiceEffect.hs` is the load-bearing one: it pins that demanding
`DurableStore` under a listen-only row does not compile, and that the diagnostic names the effect.

- The effect row a role may use is a **type-level list** with a term-level twin that agrees by construction:
  `RoleEffect` promotes, `EffectName` is its per-effect tag (the shape `Network.ScopeName` uses), and
  `DeclaredEffects effects` is the row a definition declares. `declaredEffectList` reads back exactly the
  effects the type names — there is no reification class and no `Proxy`, the same way `reachableFrom` cannot
  disagree with `Reachability`.
- `HasEffect e es` is the membership constraint, and it has **no empty-row equation**: demanding an effect a row
  does not carry is an unsolved constraint naming the effect, not a runtime refusal.
- `authorizeServiceEffects` is the sole producer of `EffectAuthorization … effects`, and it admits a declared
  row only when the signed `VerifiedServicePlacement … permittedEffects` ceiling permits every member. The
  authorization carries the **declared** row rather than the ceiling — the registry fixes what a handler may do
  and the signature validates that choice — and its lease requirement is recomputed from the declaration.
  Sprint 22.7 makes that authorization precede the lifecycle and govern its lease.

- `ServiceProgram payload service effects a` is the closed program a handler returns. Its constructors are
  private and there is no `IO`, `MonadIO`, or file/socket constructor: a project builds one only through the
  smart constructors and the `Monad` instance, so it can neither inject an effect nor write a second
  interpreter that skips the gate. `interpretServiceProgramWithReady` is the sole eliminator: it demands the
  `EffectAuthorization` and the engine's `ReadyServiceHandles`, so a program cannot run without the ceiling
  comparison having happened and every `withReadyServiceHandles` callback sees the set Ready probed.
- The payload types are gathered under **one** `payload` index with associated types rather than four
  independent parameters, so a program and the backend that runs it agree by one type equality instead of four
  coincidences — and a caller cannot collapse two families by instantiating them to the same type.
- Every listener, peer, and worker argument is an `AcquiredResource service` whose sole producer is the Ready
  phase: `readyServiceHandles` is exported only from a package-private module, not from the exposed
  `HostBootstrap.Service.Program`, so a handler can name only a resource the engine acquired and probed. That is
  § AA's "Serve has no handler-visible open/bind/spawn escape hatch" at the program level; what a project's own
  payload does inside an acquired listener is bounded as the effect-row bullet above states.
- **`hostbootstrap-core` has no `wai`, `warp`, or `network` dependency and must not acquire one**, so the split
  is by what core can actually hold. `DurableStore` is **core-executed** against a `DurablePath` whose every
  segment passes `canonicalHostSubPath`, so no segment spells `..`, a separator, or an absolute path. Sprint 22.6
  ties the path to the role's own engine-minted durable root. The other three families reach a
  `ServiceBackend`, the same injected effect handle `ClusterExec` and GuestExec already are: core decides
  *whether* an effect may run, the backend is *how*.
- There is deliberately **no "unauthorized effect" failure**. The row a program is indexed by and the row its
  authorization admits agree by construction — `DeclaredEffects` is the term-level twin of the same type-level
  list, and `authorizeServiceEffects` mints the authorization from that one value — so a program demanding an
  unadmitted effect is not a state the interpreter can observe. Carrying a branch for it would claim the two can
  disagree. The authorization is a capability, not a lookup table.

#### Progress

`AcquiredResource`, `ReadyServiceHandles`, and `readyServiceHandles` now live in the private sublibrary
`service-handle-internal` (module `HostBootstrap.Service.Handle.Internal`); `HostBootstrap.Service.Program`
re-exports the types abstractly and not the producer, and `ForgeAcquiredResource.hs` pins that the producer is not
exported. interpretServiceProgram is deleted and every `ServiceProgramSpec` case runs through
`interpretServiceProgramWithReady`. New cases: lookup misses outside the Ready set; `call` and `work` reach the
backend by handle name and return the reply, and fail naming their families (`network-connect` and `process`;
the plan's `process-spawn` was the wrong spelling); the durable file is asserted at its exact path and bytes;
each of `..`, `a/b`, `/etc/passwd`, `.`, `a\b`, and `C:` is refused with `ProjectRootSegmentUnsafe`; and
`ActivationSpec` covers a registry selecting no service, two services, a projection `Left`, an unknown service,
and a non-UTF-8 wire. The module Haddock names the one eliminator and the payload boundary.

#### Validation

Focused `ServiceProgramSpec`, the new `ActivationSpec` group, the compile-fail group, and the sealed export pins
passed, and `cabal test all` from `core/` and from `demo/` each passed 5,780 of 5,780 on 2026-11-30, with `check_code` clean and `test_all` at 384 passed.

#### Remaining Work

None.

#### Implementation Record

The core program has `withReadyServiceHandles` and
`interpretServiceProgramWithReady`: the former keeps the exact Ready-phase set inside the closed DSL, so a
handler can remain a function of only `RoleParams`; the latter is the sole service-runtime eliminator that
supplies that engine-owned set. `ServiceProgramSpec` pins this path against a real signed placement. Registry
definitions have `serviceProgramDefinition`: its immutable role draft, resource backend, payload-specific
`ServiceBackend`, typed declared row, handler, and role codec survive finalization in one existential package.
`withDecodedServiceProgram` selects the service named by the signed activation from the narrowed installed wire,
not from the full sibling project config. `withRuntimeRolePlanForRequest` retains that decoded request's exact
config/secret/service indices through placement authorization, so the interpreter cannot cross-pair a
same-shaped program. Every definition uses this program boundary; no unbounded handler constructor or
IO-returning selection API is exposed. `IOServiceHandler.hs` rejects an IO action at the handler boundary,
and the registry ownership guard prevents the removed aliases and constructors from returning.

### Sprint 22.3: Role-machine adoption at `service run` [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/RoleLifecycle.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command.hs`,
`core/hostbootstrap-core/test/ActivationSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/composition_methodology.md`

#### Objective

Enter the service through the activation package rather than beside it.

#### Deliverables

- The activation installer signs one manifest per pod-template revision and installs the immutable
  digest-addressed config, secret, and manifest objects the role reads.
- `service run` measures its own binary, its mounted role wire, and its private bundle digests plus its instance
  identity, verifies the activation against the independently installed Activation key, and enters the phase machine.
- A verification failure refuses to start rather than starting unverified.
- Admission reserves or reopens the exact role plan inside one protected-store transaction, then closes that
  transaction before the long-running role lifecycle begins. The lifecycle holds only its service/frame-specific
  generation lease, so independently admitted services sharing one authority store can serve concurrently.
- This sprint changes only the three declared production core modules. It does not edit `HostBootstrapDemo.Commands` or own
  Helm/chart mutation; the worked-demo phase joins these activation semantics to exact cluster readiness.

#### Acceptance cases

`ActivationSpec` and `RoleLifecycleSpec` cover the signing, the measurement comparison, and the refusal. The
aggregate gate and live concurrent-role confirmation pass: web and accelerator independently enter Serve from
signed immutable revisions while sharing one authority store, and each retains only its own service/frame
generation lease after admission releases the global transaction lock. Closure needs the `ActivationSpec` cases
under Remaining Work — the installed-revision opener's key, directory-identity, unparseable-manifest,
and truncated-signature refusals, the revision-path shape refusals, an exact-constructor secret-safe diagnostic, and a read-back of the
consumed admission record — passing under `cabal test all` from `core/`.

For the installed-signature refusal, first install a genuine signed immutable revision and successfully
open it with `withInstalledServiceActivation`. Change only that revision's actual `activation.sig` file to
a 63-byte prefix of its original 64-byte signature. Keep the independently installed key, manifests,
role wire, secret bundle, store, runtime instance, and all other measurements unchanged. Reopen through
that same public installed-revision consumer and assert exact
`ServiceActivationVerification (ActivationSignatureInvalid <parse-failure detail>)`, with the parser's
actual detail pinned and callback count zero. A direct package verifier or local test-file reader does
not prove the installed opener's behavior.

The [authenticated-handoff phase](phase-13-authenticated-handoff-and-child-admission.md) pins the
activation-signing tag pair, exact field shape, bounded codec, and keyless relay behavior at the private wire
boundary. The [recursive-lifecycle-command phase](phase-17-recursive-lifecycle-command.md) proves that route
through the sealed process/Command adopter. This phase's gate then covers the activation consumer: the root's
relayed signature is byte-identical to local signing, a manifest without a rollout revision is refused, a
truncated or trailing wire is refused, and a multi-entry effect row remains distinct. No public test channel,
signing hook, or private-module exposure is part of that evidence.

#### Objective boundary

This sprint owns activation installation and service execution. The closed readiness-gated chart/workload
call is the [worked-demo phase](phase-24-worked-demo.md)'s, and it can only exist once the exact cluster
consumer can supply a `ClusterReadiness`.

#### Implementation Record

The activation consumer uses the root-coordinated route without lending signing or durable authority to a
child:

- The [authenticated-handoff phase](phase-13-authenticated-handoff-and-child-admission.md) owns authenticated
  root scope, scope-first receipt of the exact child edge, the activation-signing tags, and the structurally
  keyless relay. A frame that has not completed admission cannot submit a signing request.
- The [recursive-lifecycle-command phase](phase-17-recursive-lifecycle-command.md) owns the installed root
  runtime, recursive catalog, process route, and sealed root relay service. A storeless `FrameExecutor` receives
  no project signing key, `ProtectedStore`, journal, cursor, or generic root callback.
- `activationManifestFromWire` is the decoder that makes the root a signer rather than a blind oracle. It
  rebuilds the manifest from the bytes that arrived and puts it back through the *same*
  `signActivationManifest` validation a local caller faces, so a relayed manifest gets no weaker check than a
  local one. A wire that does not decode is refused before the broker is reached at all.
- Cabal-private `linkSignActivation` signs locally only at the root; every other frame forwards canonical bytes
  through its already-admitted session and adopts the answer. The derived link is structurally keyless and stays
  inside a fixed branch-specific callback.
- `adoptRelayedActivationGrant` lets the relayed half hold its own answer. It is safe because an
  `ActivationGrant` is not authority: the only consumer is `verifyRuntimeRoleActivation`, which checks it
  against the independently installed Activation key, so adopting arbitrary bytes yields a grant that fails
  verification rather than one that authorizes anything.

The immutable activation installer and opener are now implemented in `HostBootstrap.Service`.
`installServiceActivationRevision` validates the role-wire and private-bundle digests before signing, publishes
the canonical manifest twice beside its signature and independently provisioned public key, writes every member
through a flushed temporary, and atomically renames the complete digest-addressed revision. Exact retry and exact
partial-staging completion are admitted; a contradictory member is never overwritten.
`withInstalledServiceActivation` re-reads those installed bytes, recomputes the revision identity and both
payload measurements, and yields the role wire and private bundle only inside the callback of
`verifyRuntimeRoleActivation`. `ActivationSpec` now pins successful reopen, exact retry, digest refusal,
partial-staging resume, immutable conflict, missing-member refusal, measured-binary refusal, and secret-safe
diagnostics (34 focused tests under `-Werror`).

The production adopter is implemented. `service run` accepts only absolute platform-installed coordinates for
the immutable revision, independently installed Activation public key, and protected authority store. It hashes
its own executable, derives either the pod-UID/restart-count or host-invocation instance, verifies and decodes the
narrowed installed role wire, reserves or exactly reopens its one-use plan, authorizes the definition's declared
effect row against the signed ceiling, and runs the selected program only in Serve with Ready's exact handles.
It never loads the sibling full project config. Activation, registry, decode, plan-draft, and admission
refusals exit before Prereq; the effect-row authorization runs inside `engineServe`, after Acquire and Ready,
until Sprint 22.7 moves it ahead of the lifecycle.

The protected entry covers only admission and exact plan opening. Its rank-2 continuation returns the sealed
lifecycle action without running it; `runInstalledServiceProgram` releases the global transaction lock and only
then executes Prereq through Exit under the plan's distinct service/frame liveness lease. `ActivationSpec` enters
the protected store again from Serve, which would refuse or deadlock if the global transaction leaked across the
callback.

`ActivationSpec` has 35 focused cases, including a genuinely signed narrowed-role execution through
Prereq → Acquire → Ready → Serve → Drain → Exit and exact consumed-plan reopen. `CLISpec` runs the actual
`service run` command on linux-cpu against a measured test executable and proves that the signed accelerator
variant runs while the unselected web variant does not. The exact phase gate passed on 2026-08-22.

There is still one lane that never needed the relay: the host-resident accelerator daemon is launched by a
post-handoff step in the metal frame, where the root authority is already in scope. Adopting the engine there
first remains possible but is the Apple/Windows placement only, so it stays a deliberate choice rather than an
obvious one.

#### Progress

`ActivationSpec` now covers a foreign `activation.pub` (`ServiceActivationInvalid` naming the independently
installed key); a revision copied to another 64-hex directory (`ServiceActivationConflict <that directory>`); a
corrupt `expected.manifest` (`ServiceActivationVerification`); a relative root to
`installRelayedServiceActivationRevision` (`the activation root is not absolute`); the installed `activation.sig`
cut to 63 bytes after a genuine open (the wrapped parser refusal `activation: CryptoError_SecretKeyStructureInvalid`,
callback zero); the pure `serviceActivationRevision` shape cases; the exact
`ActivationMeasurementMismatch "binary" "binary-1" "wrong-binary"`; a tampered `secret.bundle`
(`ActivationMeasurementMismatch "secret"`); and neither mismatch's diagnostic carries `hunter2`, the bundle, or its
`show`-escaped form. After the first signed run the protected store holds exactly one `role-admission.` row whose
value starts `opened `, and the refused second run leaves it byte-identical (the plan said `consumed`; the fence of
Sprint 21.6 writes `opened`).

#### Validation

`ActivationSpec` passed 62 of 62, and `cabal test all` from `core/` and from `demo/` each passed 5,780 of 5,780 on 2026-11-30, with `check_code` clean and `test_all` at 384 passed.

#### Remaining Work

None.

### Sprint 22.4: The live service run [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Record the dated live `service run` on linux-cpu.

#### Deliverables

- one dated live `service run` naming its host and the activation-selected leaf service it ran.

#### Validation

On 2026-09-06, the live `service run` case passed inside a realized `linux-cpu` host — the published
`basecontainer-cpu-arm64` base reporting "Linux aarch64" with GHC 9.12.4 and Cabal 3.16.1.0. The case
`service run verifies activation and dispatches exactly its signed program variant` reported
`role exit: turned at Serve`: activation was verified and exactly the signed `accelerator` variant was
dispatched, while the unselected `web` handler did not run. The surrounding `CLISpec` group passed `58/58`
under `-Werror`.

This lane's evidence is an in-process `CLISpec` execution: the test runs the real `service run` command under
`withArgs` against a test executable it measures and a revision it signs and installs, on a realized host. It
exercises no separately installed binary, pod, or platform-provisioned coordinates.

#### Remaining Work

None.

### Sprint 22.5: The service-runtime gate records both its legs [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

This phase's gate is a composition: the static suite *and* a live service run on a realized
`linux-cpu` host. Its evidence records a focused pattern from the first half. A row that names the
cheaper leg claims something narrower than the gate, and the check that would catch that does not exist
yet — § G now states the rule, so the row is brought up to it.

#### Deliverables

- The declared gate is re-run in full, both legs.
- The evidence row names each leg, the gate host, and the command as run, rather than a focused subset of one.
- The covers digest is re-measured over this phase's own paths and recorded.
- Where the gate genuinely closes in two sittings, the row says so with two entries.

#### Validation

The phase's own gate, both legs. On 2026-09-13 both legs ran and one row records both. The static leg is
the complete 2,536/2,536 `cabal test all` from `core/` on the x86_64 Linux gate host. The live leg is
the `CLISpec` group, 64/64, built and run inside a realized `linux-cpu` container from the published
`basecontainer-cpu-amd64` base; `service run verifies activation and dispatches exactly its signed
program variant` reported `role exit: turned at Serve` there, so activation was verified and exactly the
signed `accelerator` variant was dispatched before the role turned. The row's covers digest
`c14b0371…` is measured over `Service.hs`, `Service/`, and `Activation.hs` at the tree that run used, which
includes the
`Activation.hs` and `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service/Program.hs` sources committed with it. The live leg is the same in-process
`CLISpec` execution Sprint 22.4 describes.

#### Remaining Work

None. The dead service-entry-point names in this phase's governed pages are owned by the documentation
reconciliation phase.

### Sprint 22.6: The durable store is confined to an engine-minted role root and writes atomically [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service/Program.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/composition_methodology.md`

#### Objective

`DurableStore` is the one family core executes itself, so core alone decides where it lands. This sprint makes
the durable root an engine-minted value for the selected service rather than caller-chosen segments, makes a
write atomic so a killed generation never leaves a torn record that reads back as valid, and makes a durable
or backend IO failure a typed `ServiceProgramError` rather than an escaping exception.

#### Deliverables

- `ServiceDurableRoot service` has a private constructor; it and its only producer live in the private
  `HostBootstrap.Service.Handle.Internal` sublibrary module Sprint 22.2 adds, and the producer is called by
  `runInstalledServiceProgram`, which mints it from a fourth
  absolute platform coordinate `HOSTBOOTSTRAP_SERVICE_DURABLE_ROOT` (read by `service run` beside the other
  three) joined with the activation's service identity.
- The program reaches that root only inside the closed DSL, the way it reaches Ready handles
  (`withServiceDurableRoot`), and `serviceDurablePath` takes the `ServiceDurableRoot service` plus the inner
  segments only; it takes no `CanonicalProjectRoot` and no caller-supplied root segments, and its
  `service` index is the root's.
- `WriteDurable` writes a sibling temporary in the same directory, flushes it, and renames it over the
  destination, removing the temporary on exception; `ReadDurable` therefore sees either the previous record or
  the new one.
- An `IOException` from either durable branch is
  `Left (ServiceEffectFailed (EffectFailure "durable-store" <detail>))`, and an exception thrown by a backend
  member is `Left (ServiceEffectFailed (EffectFailure <that family> <detail>))`, so `ServiceProgramError` is the
  only way a program fails, as its Haddock states.

#### Acceptance cases

`ServiceProgramSpec`: a program for service `web` writes through `writeDurable` and the bytes are at exactly
`<durable root>/web/<segments>` on disk; a stale temporary left beside an existing record does not change what
`readDurable` returns and is replaced by the next write, and no temporary remains after a successful write;
a durable path whose parent is a regular file yields `EffectFailure "durable-store" …` rather than an exception;
a backend whose `backendServe` throws yields `EffectFailure "network-listen" …`. `CompileFailSpec`: a fixture that
constructs or mints a `ServiceDurableRoot` from consumer code fails naming it. `CLISpec`: `service run` without
`HOSTBOOTSTRAP_SERVICE_DURABLE_ROOT` refuses with `missing platform runtime coordinate`. All pass under
`cabal test all` from `core/`.

#### Progress

`ServiceDurableRoot` (private constructor) and `mintServiceDurableRoot` live in the private
`HostBootstrap.Service.Handle.Internal`; `runInstalledServiceProgram` mints it from the fourth coordinate
`HOSTBOOTSTRAP_SERVICE_DURABLE_ROOT` joined with the activation's service identity, and `service run` refuses it
by name when missing or relative. A program reaches it through `withServiceDurableRoot`; `serviceDurablePath` takes
the root plus segments only (checked by the new `checkHostSegments`, the rule `canonicalHostSubPath` applies).
`WriteDurable` writes `<file>.tmp`, flushes, and renames it over the destination, removing the temporary on
exception; an `IOException` from either durable branch is `EffectFailure "durable-store"` and a throwing backend
member is that family's `EffectFailure`. The demo chart and its generated twin set the coordinate to
`/var/lib/hostbootstrap-demo-data`, so the engine-minted root is the volume already mounted at `.../web`.
`ServiceProgramSpec` covers the exact `<root>/web/marker` bytes with no temporary left, a stale temporary that
neither changes a read nor survives the next write, a regular-file parent, a throwing `backendServe`, and the six
segment escapes; `ForgeServiceDurableRoot.hs` is registered; `CLISpec` now sets the coordinate for the signed
runtime fixture and checks each of the four coordinates missing and relative.

#### Validation

Focused `ServiceProgramSpec`, `ActivationSpec`, the `service run` cases, the compile-fail group, and the sealed
export pins passed (996 of 996), and `cabal test all` from `core/` and from `demo/` each passed 5,780 of 5,780 on 2026-11-30, with `check_code` clean and `test_all` at 384 passed.

#### Remaining Work

None.

### Sprint 22.7: Effect authorization precedes the lifecycle and governs its lease [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/RoleLifecycle.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/composition_methodology.md`

#### Objective

The declared effect row decides both whether a role may run and which lease it holds. A row outside the signed
ceiling is refused before Prereq, and a role whose declared row names no exclusive effect runs without the
exclusive generation lease even when its ceiling would permit one.

#### Deliverables

- `runInstalledServiceProgram` calls `authorizeServiceEffects placement declared` once, after plan opening and
  before `runRoleLifecycle`; a refusal returns `ServiceRuntimeRole` naming the service and the effect, and Prereq
  never runs.
- `runRoleLifecycle` brackets the generation lease by `placementLeaseRequirement placement`, the ceiling's
  requirement (an `EffectAuthorization` carries none); `engineServe` receives the same authorization rather
  than minting its own.

#### Acceptance cases

`ActivationSpec`: a signed narrowed-role execution whose declared row is outside the signed ceiling refuses
with `ServiceRuntimeRole` and records no `prereq` event; a role declaring only `NetworkListen` under a ceiling
that also permits an exclusive effect runs while another live instance holds that service/frame's generation
lease. `RoleLifecycleSpec`: `runRoleLifecycle` driven with a `NoExclusiveEffects` authorization takes no lease,
and with `RequiresGenerationLease` refuses when the lease is held. All pass under `cabal test all` from `core/`.

#### Progress

`EffectAuthorization` now carries the lease requirement recomputed from its declared row
(`authorizationLeaseRequirement`), `runRoleLifecycle` takes a `LeaseRequirement` argument, and
`runInstalledServiceProgram` calls `authorizeServiceEffects` once, after plan opening and before the lifecycle: a
refusal is `ServiceRuntimeRole` naming the service and effect with no `prereq` event, and the same authorization
serves the program and fixes the lease. `roleLivenessName` is exported for the lease-holder test. `ActivationSpec`
adds a signed run whose declared `network-listen` row is outside a `durable-store` ceiling (refused, no event) and
a listen-only role under a ceiling permitting `durable-store` that runs while another holder owns the service/frame
lease; `RoleLifecycleSpec` adds a peer driven with `NoExclusiveEffects` that takes no lease and runs beside the
live holder, beside the existing case where `RequiresGenerationLease` refuses. The existing `runRoleLifecycle`
call sites pass `placementLeaseRequirement placement`.

#### Validation

Focused `ActivationSpec`, `RoleLifecycleSpec`, and the sealed export pins passed (217 of 217). The full gate runs
once with the next closing run.

#### Remaining Work

None.

### Sprint 22.8: Activation revision installation survives interrupted and repeated installs [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/composition_methodology.md`

#### Objective

A revision's directory name is fixed by its manifest bytes, so anything the installer leaves behind or publishes
wrongly poisons that name for every later attempt. The installer publishes only a grant that verifies, recovers
from a partial write, leaves no staging copy of the private bundle, and checks a revision's identity before
reading its members.

#### Deliverables

- `installRelayedServiceActivationRevision` verifies the grant's signature over the rendered manifest with the
  supplied verification key, reusing the `HostBootstrap.Activation` verifier, before creating anything, and
  refuses with `ServiceActivationVerification`.
- An already-installed target is detected before the staging directory is created and verified in place; when a
  rename fails and the target verifies, the staging directory is removed. No retry leaves `installing-<digest>/`.
- A `<member>.installing` temporary is scratch, never evidence: it is truncated and rewritten (or deleted and
  recreated) on every attempt and removed when its write fails. The exact-bytes conflict check applies only to
  published member names.
- `withInstalledServiceActivation` reads `expected.manifest`, checks the directory name against its SHA-256, and
  only then reads the other members, as the `ServiceActivationRevision` Haddock states.

#### Acceptance cases

`ActivationSpec`: a relayed install with a grant from another key refuses and leaves `root` absent; both digest
mismatch refusals leave `root` absent (`doesDirectoryExist root` is `False`), not only return the named reason;
a retry of an installed revision returns the same path and leaves no `installing-<rev>` entry; a staging
directory holding a foreign `role.dhall` refuses with `ServiceActivationConflict <staging>`, leaves `foreign` in
place, and publishes no `root </> rev`; a staging directory holding a truncated `secret.bundle.installing`
completes the install; a relabelled revision directory refuses before `secret.bundle` is read (shown by
replacing the relabelled copy's `secret.bundle` with a directory, which fails any read on every host, and
observing `ServiceActivationConflict`, not `ServiceActivationIO`). All
pass under `cabal test all` from `core/`.

#### Progress

`HostBootstrap.Activation` exports one `verifyActivationGrant`, now shared by runtime verification and the installer;
`installRelayedServiceActivationRevision` refuses a grant that does not authenticate with
`ServiceActivationVerification` before creating anything, checks an installed target before any staging directory
exists, and removes staging after a verified failed rename; `.installing` files are rewritten from scratch and
removed when their write fails; and `withInstalledServiceActivation` reads `expected.manifest` first and refuses
with `ServiceActivationConflict` on a directory name that is not its digest before reading any other member.
`ActivationSpec` covers a non-authenticating grant leaving the root absent, both digest refusals leaving it
absent, a retry leaving no `installing-` entry, a foreign staged `role.dhall` (`ServiceActivationConflict <staging>`,
`foreign` untouched, nothing published), a truncated `secret.bundle.installing` completing the install, and a
relabelled copy with a directory in place of `secret.bundle` refusing as a conflict, not an IO failure. The existing
manifest-admission case now tampers inside a copy named for its own bytes, and a corrupt `expected.manifest` is an
identity conflict. The Phase 22 sealed pin lists `verifyActivationGrant`.

#### Validation

`ActivationSpec` passed 70 of 70 and the sealed export pins 98 of 98. The full gate then passed: core and demo each 5788 of 5788, `check_code` clean, `test_all` 384.

#### Remaining Work

None.

### Sprint 22.9: Registry finalization derives its scope kind from the codec [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Config/Class.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Config/Class/Internal.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/hostbootstrap_core_library.md`

#### Objective

The scope kind stamped into every role codec and written into every role-wire envelope has one source: the
`ProjectCodec`'s own `scope` index. `withFinalizedServiceRegistry` takes no free `ScopeKind` term, so a
Production codec cannot be finalized as Harness or the reverse, and `service schema` renders only the family
the registry actually belongs to.

#### Deliverables

- `ProjectCodec` carries the `ScopeKind` its producer fixed: `withProductionProjectCodec` sets
  `ProductionScope` and `withHarnessProjectCodec` sets `HarnessScope`; the field has no public setter.
- `withFinalizedServiceRegistry` drops its `ScopeKind` parameter and stamps `internalRoleScopeKind` from the
  codec; its callers in `HostBootstrap.ProjectPlan.Construct.Internal`, the tests, and the demo drop the argument.
- `serviceRoleSchemaFamilies` renders one family, named for the registry's scope kind, and its Haddock says so.

#### Acceptance cases

`CLISpec`: `service registries compose additively across layers` and the `service schema` golden show exactly one
family heading for a Production registry. A harness-scoped finalization yields role wires whose envelope carries
`HarnessScope` and decodes only under a Harness codec. `CompileFailSpec`: a fixture passing a `ScopeKind` to
`withFinalizedServiceRegistry` fails to compile. All pass under `cabal test all` from `core/`, and the demo suite
under `cabal test all` from `demo/`.

#### Progress

`withFinalizedServiceRegistry` takes no `ScopeKind`: it requires `KnownScopeKind scope` and stamps
`scopeKindOf` of the codec's own scope index into every role codec and into the new scope-kind field of
`FinalizedServiceRegistry`, so the codec-field the plan sketched is not needed (the existing scope index is the one
source and the codec producers are project-implemented class methods). `serviceRoleSchemaFamilies` renders only the
registry's own family; the `service schema` golden shows one family heading and the empty-registry case asserts the
exact one-family text. Every caller in core, tests, and the demo dropped the argument. `SchemaSpec` adds a
Harness-scoped finalization whose only family is Harness; `FinalizeWithScopeKind.hs` is a registered compile-fail
fixture; `CommandsSpec` asserts the Harness family is absent.

#### Validation

Focused `CLISpec`, `SchemaSpec`, the compile-fail fixture, and the demo `CommandsSpec` passed (92 of 92). The full
gate runs at the close of this batch.

#### Remaining Work

None.

### Sprint 22.10: Every mutating service effect is sealed in a durable per-call journal [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service/Program.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/composition_methodology.md`,
`documents/architecture/lifecycle_state_model.md`

#### Objective

An effect row is family permission, never retry authority. The interpreter journals each mutating call
(`writeDurable`, `call`, `work`) in the protected store before it runs, so a crash between the call and its
acknowledgment leaves a durable record a later run resolves by same-key reprobe or retry rather than an
unknown mutation.

#### Deliverables

- Each mutating call is sealed in the protected store before the backend or durable write runs, under a key
  derived from the journal scope (the role plan digest and the instance) and the call's ordinal in the program,
  with its exact target (the durable path or the acquired handle name) and, for a durable write, the digest of
  its bytes. `call` and `work` seal their target only: the payload families carry no serialization to digest.
- After the call returns, the record moves to `done` (or `failed` with the typed `EffectFailure`) by
  compare-and-swap against the version the prepare observed.
- A run that finds its own call key in the unknown phase reprobes a durable write (the on-disk bytes against the
  sealed digest) or retries a `call` or `work` under the same key; it never issues a second call under a fresh
  key. A `done` record refuses a reissue, because a call's reply is not retained.
- `serve` and `readDurable` are not journaled: they mutate nothing the journal fences.

#### Validation

`ServiceProgramSpec`: a `writeDurable` whose backend is killed after the prepare and before the write leaves an
unknown-phase journal record read back from the protected store, and the next run under the same plan and
instance completes the write once and moves the record to `done`; a kill after the write and before the
acknowledgment is resolved by reprobe without a second write (asserted by a recording backend's call count for
`call` and `work`); a call whose arguments differ from the sealed digest under the same key refuses. All pass
under `cabal test all` from `core/`.

#### Remaining Work

None.

2026-12-02: `ServiceCallJournal` and `serviceCallJournal` are exported from `HostBootstrap.Service.Program`;
`interpretServiceProgramWithReady` takes the journal first and `runInstalledServiceProgram` supplies it from the
activation's role plan digest and the plan's instance. `ServiceProgramSpec` passes 16 cases, four of them new: a
durable write whose record was left unknown before the write is completed once and moves to `done`; one whose file
was already written is resolved by reprobe without a second write (modification time unchanged); a write whose
bytes differ from the sealed digest refuses and writes nothing; a `call` killed in flight (an asynchronous
exception) leaves an unknown record, and the next run retries it under the same key once and moves it to `done`.
The records are written through plain protected-store compare-and-swap, not yet under the run's fence; Sprint
22.15 owns publishing them through the checked effect journal under that fence.

The full host static gate passed: `core/` 5,853 tests in 2,447 s, `demo/` 178 plus the 5,853-test core suite in 2,478 s,
`check_code` clean, `test_all` at 100% coverage.

### Sprint 22.11: Role receipts are durable, so an uncatchably killed instance's resources are recovered [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/RoleLifecycle.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/composition_methodology.md`,
`documents/architecture/lifecycle_state_model.md`

#### Objective

`runRoleLifecycle` holds its `RoleReceipt` list in process memory, so Drain releases only what the running
process holds and a `SIGKILL`ed instance leaves its acquisitions behind. This sprint writes each receipt to the
protected store before and after `engineAcquire`, so the acquisitions of an instance that never reached Drain
are a durable set a successor can enumerate.

#### Deliverables

- `RolePlan` carries the activation's plan digest and the service name besides its frame, revision, instance,
  requests, and store origin; `withRuntimeRolePlanForRequest` and `resumeRuntimeRolePlanOpenForRequest` fill
  them from `activationPlanDigest activation` and the service text both already receive.
- A receipt record's key is `role-receipt.<group>.<member>`: `<group>` is `sha256Hex` over the `frameWire`-framed
  fields `hostbootstrap/role-receipt/v1`, plan digest, frame, and service; `<member>` is `sha256Hex` over the
  framed instance text and resource name. The key is 142 characters, inside the store's 200-character limit,
  and `listProtectedRecords` filtered on the `role-receipt.<group>.` prefix enumerates every instance's receipts
  for one plan digest, frame, and service.
- A receipt record's bytes are the `frameWire`-framed fields `hostbootstrap/role-receipt/v1`, state (`unknown` or
  `owned`), plan digest, frame, service, instance text, resource name, exclusivity (`exclusive` or `shared`),
  and failure text (empty until a release fails).
- Each receipt transition opens its own `withProtectedEntry store` (the store `runRoleLifecycle` already
  receives), so the store-exclusive entry is never held across a project callback: before `engineAcquire` the
  lifecycle publishes the record in state `unknown` with `ExpectAbsent`; `Acquired` moves it to `owned` by
  `compareAndSwapProtectedRecord`; a `Released` drain deletes it by `compareAndDeleteProtectedRecord`; a
  `ReleaseFailed` drain rewrites it by compare-and-swap with its state unchanged and the failure text set.
- The receipt set of one plan digest, frame, and service is readable from the protected store without the
  process that wrote it.

#### Validation

`RoleLifecycleSpec`, kill point: the parent spawns the test binary with the `--hostbootstrap-role-receipt-kill-probe`
flag. The child runs `runRoleLifecycle` over a two-resource plan, acquires both, and blocks at its readiness probe
after announcing its store root. The parent terminates it, so Drain never runs, opens the store, and reads back
exactly two receipt records through `roleReceiptSet`, both `owned`, with the plan's instance and resource names.
Further cases: a lifecycle that reaches Exit cleanly leaves no receipt; a failed release leaves exactly that
resource's receipt with the failure text; a failed acquisition withdraws its receipt. The full host static gate
passed on 2026-12-02: `core/` 5,857 tests in 2,183 s, `demo/` 178 tests plus the core suite (5,857 in 2,045 s),
`check_code` clean, `test_all` at 100% coverage.

#### Remaining Work

None.

2026-12-02: `runRoleLifecycle` publishes each receipt in state `unknown` before `engineAcquire`, moves it to `owned`
on `Acquired`, withdraws it on `AcquireFailed`, deletes it on a `Released` drain, and rewrites it with the failure
text on `ReleaseFailed`, each transition in its own `withProtectedEntry`. `roleReceiptSet` and `RoleReceiptRecord`
are exported from `HostBootstrap.RoleLifecycle`. Two choices differ from the text above. The receipt group digests the
role-plan digest the admission fence already carries, not the activation's plan digest, and the service comes from
the placement, so `RolePlan` gained no field. The kill probe is `--hostbootstrap-role-receipt-kill-probe <readyPath>`:
the child builds its own store through `withRole`, writes that store's root into `readyPath` at its readiness probe,
and the parent reads the root back before terminating it. `RoleLifecycleSpec` passes four new cases: a clean run
leaves no receipt; a failed release leaves exactly that resource's `owned` receipt with the failure text; a failed
acquisition withdraws its receipt; and a hard-killed child leaves two `owned` receipts, one per acquisition, that
the parent reads from the store without the child.

### Sprint 22.12: A recovery-required admission settles its predecessor instances instead of refusing [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service/Program.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/RoleLifecycle.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/composition_methodology.md`,
`documents/architecture/lifecycle_state_model.md`

#### Objective

`withRoleLifecycleAdmission` returns `RoleAdmissionRecoveryRequired` for a contradictory predecessor row and
`runInstalledServiceProgram` turned it into `ServiceRuntimeRole "predecessor recovery is required at …"`, with no
core path that settles the old instance. This sprint adds that path inside `service run`, with no new verb.

#### Deliverables

- `settleRoleReceipts` (new export of `RoleLifecycle`) lists the durable receipts of the plan digest, frame, and
  service, releases each through the definition's resource backend, and deletes each acknowledged receipt by
  compare-and-delete; the first failed release stops it and names the resource.
- On `RoleAdmissionRecoveryRequired`, `runInstalledServiceProgram` runs that settlement once; only when every
  receipt settles is the contradictory admission row replaced by compare-and-swap with the matching reservation,
  after which admission is retried once. A second recovery-required answer is a refusal.
- A predecessor that does not settle refuses the run with a `ServiceRuntimeRole` naming the unsettled resource,
  and Prereq never runs. Reprobing unknown-phase journal calls is owned by Sprint 22.16.

#### Validation

`ActivationSpec`, "a contradictory predecessor admission is settled through its durable receipts, and an unsettled
one refuses": a first run whose release fails leaves its owned receipt; the admission row is overwritten with a
contradictory value; the next run, whose release still fails, refuses with a `ServiceRuntimeRole` naming
`listener` and records no `prereq` event; with release succeeding, the following run releases the receipt once,
replaces the row, and reaches Serve and a clean Exit. The full host static gate passed on 2026-12-02: `core/` 5,858
tests in 1,924 s, `demo/` 178 tests plus the core suite (5,858 in 1,982 s), `check_code` clean, `test_all` at 100%
coverage.

#### Remaining Work

None.

### Sprint 22.13: Taking the exclusive lease advances a durable fence generation [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service/Program.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/RoleLifecycle.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/composition_methodology.md`,
`documents/architecture/lifecycle_state_model.md`

#### Objective

`withRunLiveness` is a kernel lock the OS releases on process death, so it excludes only a live predecessor.
This sprint makes taking the exclusive lease a recorded transfer: a durable per-service, per-frame generation
that names exactly one successor. Settling the predecessor's open journal entries against that generation is
owned by Sprints 22.15 and 22.16, which publish and reprobe the journal.

#### Deliverables

- `roleFenceGeneration` (new export of `RoleLifecycle`) reads the generation of a service and frame.
- Under `RequiresGenerationLease`, after `withRunLiveness` admits the run, `runRoleLifecycle` advances the
  generation by compare-and-swap before Prereq; a store failure refuses the run before Prereq. A
  non-exclusive row neither advances nor creates it.

#### Validation

`RoleLifecycleSpec`: "an exclusive run advances the durable fence generation before Prereq" shows no generation
before the run and generation 1 observed by the Prereq callback and afterwards; "a non-exclusive run neither
advances nor creates the fence" shows no generation after a `NoExclusiveEffects` run. The full host static gate
passed on 2026-12-02: `core/` 5,860 tests in 2,055 s, `demo/` 178 tests plus the core suite (5,860 in 2,284 s),
`check_code` clean, `test_all` at 100% coverage.

#### Remaining Work

None.

### Sprint 22.14: The service runtime hashes through Digest [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service.hs`
**Substrates**: none
**Contracts checked**: `DEVELOPMENT_PLAN/system-components.md`

#### Objective

`HostBootstrap.Digest` exports the lowercase-hex `sha256Hex`. The service runtime spells its manifest config
digest, revision directory and measured role-wire digest through `Show (Digest SHA256)`, which renders the
same lowercase hex; importing the export makes that agreement a single definition rather than a coincidence of
two, so a digest the activation installer recorded cannot drift from the one `service run` measures.

#### Deliverables

- `Service` imports `sha256Hex` from `HostBootstrap.Digest` and defines no SHA-256 helper of its own.
- Every manifest config digest, revision directory name and measured config digest keeps the bytes
  `ActivationSpec` and `CLISpec` pin.

#### Validation

The cases that hold those bytes pass unchanged: the `ActivationSpec` case "an incomplete staging revision
resumes only from exact members", which writes `installing-<digestBytes manifest>`; the `ActivationSpec` case "a
signed narrowed role enters Acquire, Ready, Serve, Drain, and Exit", which runs `runInstalledServiceProgram`
against `manifestConfigDigest = digestBytes roleWire`; and the `CLISpec` case "service run verifies activation
and dispatches exactly its signed program variant", which reaches `service run` through
`withVerifiedServiceRuntime`. All run under `cabal test all --ghc-options=-Werror` from `core/`, and the host
static gate (§ JJ) passes.

Closing evidence, 2026-11-09, native Windows 11 Pro 10.0.26300 (GHC 9.12.4, Cabal 3.16.1.0): `Service.hs` no longer
defines `sha256Hex` or imports `Crypto.Hash`, and imports `sha256Hex` from `HostBootstrap.Digest`; the
`ActivationSpec` and `CLISpec` cases named above pass unchanged inside the warning-clean `cabal test all` from
`core/`.

#### Remaining Work

None.


### Sprint 22.15: A superseded run's per-call journal prepare is refused [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service/Program.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/RoleLifecycle.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Sprint 22.10 seals each mutating service call with plain protected-store compare-and-swap, and Sprint 22.13 records a
durable fence generation. This sprint binds the two: a run's journal holds the generation it began serving under,
and a prepare that finds the durable generation has moved on is refused before the backend runs. Digesting call
and work arguments is owned by Sprint 22.17.

#### Deliverables

- `serviceCallJournalFenced` (new export of `Service.Program`) takes a generation reader and the held generation;
  `sealCall` refuses a call whose durable generation differs from the held one, with a message naming the
  supersession, and publishes nothing.
- `runInstalledServiceProgram` reads the generation when Serve begins and builds its journal with it.

#### Validation

`ServiceProgramSpec`, "a call whose fence generation was superseded is refused before the backend runs": a call
under generation 1 reaches the backend once; after the generation moves to 2 the next call is refused with a
supersession message, the backend count stays 1, and no journal record is written for it. The full host static
gate passed on 2026-12-02: `core/` 5,861 tests in 2,020 s, `demo/` 178 tests plus the core suite (5,861 in 2,361 s),
`check_code` clean, `test_all` at 100% coverage.

#### Remaining Work

None.

### Sprint 22.16: A predecessor's unknown journal calls are reprobed during recovery [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service/Program.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/RoleLifecycle.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Sprint 22.12 settles a predecessor's durable role receipts but not its unknown-phase per-call journal records
(Sprint 22.10). This sprint settles them in the same recovery, before the successor's admission is reserved.

#### Deliverables

- `settleServiceCallJournal` (new export of `Service.Program`) settles every `unknown` record of one journal scope:
  a durable write whose file digests to the sealed digest becomes `done`, any other state becomes `failed` because
  the write never landed, and an `unknown` call or work record, which has no reprobe, refuses naming its target.
- `settleRoleReceipts` now returns the instances whose receipts it settled, and recovery settles the journal of
  each predecessor instance other than the successor's own before clearing the admission row. A journal that does
  not settle refuses the run before Prereq.

#### Validation

`ServiceProgramSpec`, "a predecessor's unknown journal is settled by reprobe, and an unknown call refuses by
name": an unknown write whose file landed becomes `done`, one whose file is absent becomes `failed` and writes
nothing, and an unknown call refuses naming `peer` and stays `unknown`. The recovery wiring is exercised by the
`ActivationSpec` predecessor case of Sprint 22.12. The full host static gate passed on 2026-12-02: `core/` 5,862
tests in 2,428 s, `demo/` 178 tests plus the core suite (5,862 in 2,278 s), `check_code` clean, `test_all` at 100%
coverage.

#### Remaining Work

None.

### Sprint 22.17: Call and work records seal their request digests [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service/Program.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/RoleLifecycle.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Sprint 22.15 refuses a superseded run's prepare by comparing fence generations read from the store. This sprint
gives `call` and `work` an argument digest so their per-call records seal their requests, as durable writes already
do. Publishing the per-call record through the rooted effect journal is not pursued: that journal is the frame
teardown's operation journal and does not fit a per-call record, and Sprint 22.15's generation check already
refuses a superseded run's prepare.

#### Deliverables

- `ServiceBackend` gains `backendCallDigest` and `backendWorkDigest`, each returning the request's digest or
  `Nothing` where the payload family has no serialization; the interpreter seals the digest (or `-`) in the record.
- `settleServiceCallJournal` distinguishes durable writes from call and work records by their target (an absolute
  path versus a handle name), since digests no longer mark the difference.
- Every test and demo backend is retyped with the two fields.

#### Validation

`ServiceProgramSpec`, "a call whose request differs under the same key refuses, and a matching request is
resumed": a record sealed for request `ping` refuses a call carrying `other` without reaching the backend, and the
same key with `ping` runs once and moves to `done`. The full host static gate ran on 2026-12-02: `core/` 5,862 of
5,863 tests in 2,297 s and `demo/` 178 plus the core suite (5,862 of 5,863 in 2,211 s), `check_code` clean, `test_all`
at 100% coverage. The one failure in each was `DocValidatorSpec`, which refused this plan's own misplaced Sprint
22.18 block; with the block corrected, that case was rerun alone and passed, and no source changed in between.

#### Remaining Work

None.

### Sprint 22.18: Re-run the phase gate after the recovery, fence, and journal edits [Done]

**Status**: Done
**Implementation**: none; this sprint reruns the phase's declared gate
**Substrates**: linux-cpu
**Contracts checked**: `DEVELOPMENT_PLAN/README.md`

#### Objective

Restore the completion evidence that Sprints 22.10 to 22.17 expired by editing `Service.hs`, the `Service`
directory, and `RoleLifecycle.hs`, paths in this phase's `**Evidence covers**` set. This is evidence expiry under
§ C, not a design-error reopening.

#### Deliverables

- Run the declared gate: `cabal test all` from `core/`, plus a live `service run` on linux-cpu in a container from
  the published base with the toolchain mounted in.
- Re-record `**Gate evidence**` with the new `**Evidence covers**` digest and set the phase `Done`.

#### Validation

The live leg ran on 2026-12-03 in a container from the published `basecontainer-cpu-amd64` base with the repository
mounted read-only and its build directory on a container volume: the `CLISpec` group passed 141 of 141, including
"service run verifies activation and dispatches exactly its signed program variant" and the `service run` refusal
cases. The static leg, the full host static gate, passed on 2026-12-03: `core/` 5,863 tests in 1,885 s, `demo/` 178
tests plus the core suite (5,863 in 1,884 s), `check_code` clean, `test_all` at 100% coverage. The `**Gate evidence**`
row carries the new `**Evidence covers**` digest.

#### Remaining Work

None.

### Sprint 22.19: Refresh evidence after the repository-wide formatter pass [Done]

**Status**: Done
**Implementation**: none; this sprint reruns the phase's declared gate
**Substrates**: linux-cpu
**Contracts checked**: `DEVELOPMENT_PLAN/README.md`

#### Objective

Restore the completion evidence that the repository-wide `fourmolu` pass of 2026-12-03 expired: it rewrote
whitespace in files this phase's `**Evidence covers**` set names. This is evidence expiry under § C, not a design-error
reopening.

#### Deliverables

- Rerun this phase's declared gate (the static gate plus the live `service run` leg in a container from the published
  base) on the reformatted tree and re-record `**Gate evidence**` with the new `**Evidence covers**` digest.

#### Validation

On 2026-12-03, after the repository-wide `fourmolu` pass and the test-pin updates it required, the live leg passed in a
container from the published base: `CLISpec` 141 of 141. The static leg passed: `core/` 5,863 tests in 2,157 s, `demo/`
178 tests plus the core suite (5,863 in 2,157 s), `check_code` clean, `test_all` at 100% coverage. The
`**Gate evidence**` row carries the new `**Evidence covers**` digest.

#### Remaining Work

None.

### Sprint 22.20: Refresh evidence after the activation placement lift [Done]

**Status**: Done
**Implementation**: none; this sprint reruns the phase's declared gate
**Substrates**: linux-cpu
**Contracts checked**: `DEVELOPMENT_PLAN/README.md`

#### Objective

Moving `selectActivationPlacementKernel` into `HostBootstrap.Activation` edits a path this phase's `**Evidence covers**` set
contains, so the recorded digest no longer measures the tree. Re-run the declared gate and re-record the row.

#### Deliverables

- Re-run `cabal test all` from `core/` and the live `service run` container leg, and re-record the `**Gate evidence**` row.

#### Validation

On 2026-12-03, after `selectActivationPlacementKernel` moved into `HostBootstrap.Activation`, the static leg passed:
`cabal test all` from `core/` and from `demo/` (the demo's own 178 tests plus the core suite), `check_code` clean, and
`test_all` at 100% coverage. The live leg passed in a container from the published cpu base: `CLISpec` 141 of 141.
The `**Gate evidence**` row carries the new `**Evidence covers**` digest.

#### Remaining Work

None.

### Sprint 22.21: Refresh service evidence for the migrated command path [Done]

**Status**: Done
**Implementation**: none; this sprint reruns the phase's declared gate
**Substrates**: linux-cpu
**Contracts checked**: `DEVELOPMENT_PLAN/README.md`

#### Objective

Refresh this phase's declared gate evidence after Sprint 18.20b migrated the covered command entry
and Sprint 21.6 changed the covered role admission path.

#### Deliverables

- Run the complete declared gate and measure the covered paths.

#### Validation

On 2026-12-06 the live `service run` leg passed on the dedicated x86_64 Ubuntu 24.04.5 LTS
linux-cpu guest with Linux 6.8.0-151-generic, GHC 9.12.4, and Cabal 3.16.1.0. All 1,253
repository files in the validation copy matched the desktop checkout byte for byte. The guest had no NVIDIA driver marker,
device, or `nvidia-smi` device report. `cabal test hostbootstrap-core:test:hostbootstrap-core-test
--test-options="--pattern CLISpec --hide-successes"` from `core/` passed all 144 cases in 17.85
seconds. The service command verified the installed signed activation, dispatched its `accelerator`
handler, and reported `role exit: turned at Serve`. The desktop `cabal test all` run from `core/`
passed all 5,965 tests in 2,337.04 seconds. The six covered files have the digest in the gate row.

#### Remaining Work

None.

### Sprint 22.22: Refresh evidence after the service backend builder edits [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Re-run the declared gate against the covered sources that the worked-demo sprints edited when a service definition began building its backends from the decoded role (`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service.hs` and its `Service` directory).

#### Deliverables

- Record the re-run's host, command, and the new covered-source digest as a `**Gate evidence**` row.

#### Validation

Evidence expiry under § C, not a design-error reopening. On 2026-12-08 `DocValidatorSpec` reported this phase's `**Evidence covers**` digest changed after the worked-demo sprints edited covered sources. The phase's own declared `**Gate**` re-runs once, after the last worked-demo core edit, so the digest is measured and recorded a single time.

On 2026-12-08, after the last worked-demo core edit, the covered-source digest measured `e717636b153fbe2d1bed669ff1abd254ac5804cc363d4bdc62b714890516a331` on the desktop and, over an exact copy of the tree, in the dedicated CPU guest. The declared gate ran: `cabal test all --test-show-details=direct` from `core/` on the desktop (6055 of 6055 cases in 2,320 s) and in the CPU guest (6055 of 6055 cases in 2,074 s, `provider-live: PASS`) and the live `service run` through the guest's `cabal test hostbootstrap-core:test:hostbootstrap-core-test --test-options="--pattern CLISpec --hide-successes"` from guest `core/` (144 cases). The desktop's demo suite (344 of 344), `check_code` and the Python suite (387) also passed.

#### Remaining Work

None.

### Sprint 22.23: Refresh evidence after the Harness close generation repair [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Re-run the declared gate against the covered sources that changed when the Harness close began following the broker generation the reverse had moved to (`core/hostbootstrap-core/src/HostBootstrap/Command.hs`).

#### Deliverables

- Record the re-run's host, command, and the new covered-source digest as a `**Gate evidence**` row.

#### Validation

Evidence expiry under § C, not a design-error reopening. On 2026-12-10 `DocValidatorSpec` reported this phase's `**Evidence covers**` digest changed.

On 2026-12-10 the covered-source digest measured `2c81e05a9ff203876ede5c242d817312846ced52ea1412a71f49bffac330119a` on the desktop, and a hash over the covered files matched in the guest copy. The declared gate ran: `cabal test all --test-show-details=direct` from `core/` in the CPU guest (6069 of 6069 cases in 2,329 s, the `provider-live` component passing with its live provider run not requested) and the live `service run` through the guest's `cabal test hostbootstrap-core:test:hostbootstrap-core-test --test-options='--pattern CLISpec --hide-successes'` from guest `core/` (145 cases). On the desktop the demo suite (345 of 345), `check_code` and the Python suite (387) passed on the same sources.

#### Remaining Work

None.

### Sprint 22.24: Refresh evidence after the formatter conformance pass [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Re-run the declared gate against the covered sources that changed when the core sources were brought back to the
committed style contract of § R: `core/hostbootstrap-core/src/HostBootstrap/Command.hs`.

#### Deliverables

- Record the re-run's host, command, and the new covered-source digest as a `**Gate evidence**` row.

#### Validation

On 2026-12-11 the core sources were brought back to the committed style contract with `fourmolu` 0.19.0.1 (layout and import order only, no behaviour change); `hlint` 3.10 is clean. The gate ran in the aarch64 Ubuntu 24.04 Lima guest on the Apple M1 Max host: `cabal test all --test-show-details=direct` from guest `core/` (6071 of 6071 cases in 1,238 s, the `provider-live` component passing with its live provider run not requested) and the guest's focused `CLISpec` pattern (145 cases). The covered files measured `f3645c4849cf60f825b18802c92d0b42295e2dc8af0cd003b47c3142464147e6`, identically on the host and in the guest. The same pass found and fixed macOS portability defects in uncovered test and effect sources, recorded under Sprint 23.12; the host's full `cabal test all` also passed.

#### Remaining Work

None.

### Sprint 22.25: Refresh evidence after the installed root config change [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/dhall_generation.md`

#### Objective

Re-run the declared gate against the covered source that changed when the root `project init` began recording the
installed config's project root ([rationale](rationale.md#the-installed-root-config-records-its-project-root)):
`core/hostbootstrap-core/src/HostBootstrap/Command.hs`. The declared gate also names the routed service proof under
`quality/routed-service`, its compiled controls and its opt-in live lane, so the same run records those legs.

#### Deliverables

- Record the re-run's host, command, and the new covered-source digest as a `**Gate evidence**` row.

#### Validation

On 2026-12-16 the declared gate was re-run over the covered source the sprint names, `core/hostbootstrap-core/src/HostBootstrap/Command.hs`, in the state it now holds: the root `project init` recording the installed config's project root, and the admission change of Sprint 24.110 that lets a fresh `project up` start when a durable reverse-root refusal stands, so that Production root admission accepts only the lease a settled `down` retained.

In the dedicated x86_64 Ubuntu 24.04.5 CPU guest the unfiltered `cabal test all` from `core/` passed all 6323 cases in 5,021.94 seconds of test time with the soft open-file limit at 1,048,576. The live `service run` leg ran as the focused `CLISpec` group with `--test-options='--pattern <spec>'` and the progress display and the colour switched off, and passed 168 cases in 100.98 seconds, among them “service run verifies activation and dispatches exactly its signed program variant” and “service run refuses an empty Kubernetes UID before revision files”.

On the native desktop, `cabal test --offline routed-service-controls --test-show-details=direct` from `quality/routed-service/` passed 1 of 1 in 23.55 seconds over the covered source, qualifying the uncovered-route and dropped-engine assertions on the isolated prefix. The opt-in lane, `HOSTBOOTSTRAP_ROUTED_SERVICE_LIVE=1 cabal test --offline routed-service-live --test-show-details=direct` from the same directory, then passed 2 of 2 cases in 45.26 seconds (deploy 17.21, observe 11.38, missing-result control 6.09, mock control 9.92, cleanup 0.65) over the base image as Sprint 23.14 republished it: the cpu flavor's rolling tag, which the publisher pushed, pulled back and validated as docker.io/tuee22/hostbootstrap@sha256:7d324a5188a8b25dbd538321019243f02d3db3e1e90d331ae45958392e55c9c3, and in which the lane read Playwright 1.66.0 where the base of the earlier run carried 1.65.2. The service image was sha256:6a5b23d788540992e0421e33b5123cc0156f985736ac1256f2a80f90a7e82456, the run id r1797442523 and the deployment 2322008a56cf. Chromium, Firefox and WebKit each issued 2 receipts and the request client 3, nine receipt files in all (481 to 1,618 bytes). The missing-result control refused with exactly the two uncollected Firefox cases, and the mock control refused with the declared effects not observed, the first being the Chromium ascii case's GET / answered 200. Before teardown the four labelled listings held the service container, network, volume and image; after it all four were empty. The decoders therefore read this Playwright reporter's output over 1.66.0 as they had over 1.65.2, and the five goldens under `core/hostbootstrap-core/test/golden/routed-service` remain those recorded from 1.65.2.

Earlier on the same day the lane had run on the build host over the source of Sprints 22.26 and 22.27 and the published base image tuee22/hostbootstrap@sha256:a70297895c59d479cb9cdd74450bbdc499217d4e1b2e545cef45c2c315e5b18f (rolling tag basecontainer-cpu-amd64, Playwright 1.65.2), passing 2 of 2 cases in 44.01 seconds with the run id r1797404172, the deployment eefc4183e34e and no port published by the service. Over the source before the review repairs it had passed 2 of 2 in 254.88 seconds, which included the 15 GB base pull and the first image build, and the five goldens were recorded from that topology (run cap1, deployment 3a9be6a8a17f).

The documentation gate passed at both roots and the recorded covers digest of every Done phase was re-measured and matched.

#### Remaining Work

None.

### Sprint 22.26: Routed service coverage contract [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Service/Routed.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Service/Routed`, `core/hostbootstrap-core/test/RoutedServiceContractSpec.hs`,
`core/hostbootstrap-core/test/RoutedServiceSpec.hs`, `core/hostbootstrap-core/test/golden/routed-service`,
`core/hostbootstrap-core/test/compile-fail/ForgeRoutedPlanAndReceipt.hs`,
`core/hostbootstrap-core/test/compile-fail/UpdateRoutedReceipt.hs`, `quality/routed-service/cabal.project`,
`quality/routed-service/inventory.json`, `quality/routed-service/playwright`, `quality/routed-service/service`,
`quality/routed-service/fixture`,
`quality/routed-service/test`, `quality/routed-service/mutations.json`,
`quality/routed-service/hostbootstrap-routed-service-proof.cabal`, `quality/scopes/22.yaml`
**Substrates**: linux-cpu
**Contracts checked**: [web service testing](../documents/engineering/web_service_testing.md), [mutation and gate evidence](../documents/engineering/gate_evidence.md).

#### Objective

Register service routes, actors, journeys, variants and required engines. Bind a Playwright terminal observation to every selected row.

#### Deliverables

- `HostBootstrap.Service.Routed` and `HostBootstrap.Service.Routed.Wire`, two exposed modules of the main library
  that make up one contract. A service-owned map of public surfaces, actors, journeys, variants and required
  assertions; the engines a journey needs follow from its kind, and every covered surface needs a journey of its own
  kind that declares a request on its route. `admitPlan` checks that map against discovery and the routes the service
  reports serving before any browser starts, and `closeRun` reconciles the plan, the runner's report and the
  service's own journal into one `Receipt` per case or refuses with every reason at once. `Plan` and `Receipt` are
  abstract, and the wire module decodes the stock JSON reporter output, the journal, the stored notes and the
  inventory file.
- The service-owned inventory and a minimal fixture service with its Dockerfile, independent of the worked demo. The
  service writes its own request journal and stored notes, so no claim a client makes is evidence.
- The client project: a pinned configuration (one worker, no retries, forbid-only, the JSON reporter, a project per
  browser engine and a request-client project), the one helper through which a spec declares a case and records its
  terminal observation, and the specs for the fixture.
- Goldens: the stock reporter's list and run output and the fixture service's journal, stored notes and route list.
  All five files are the real tools' own output, recorded from the deployed topology on 2026-12-16 (Playwright 1.65.2
  over Chromium, Firefox and WebKit, and the request client).
- `RoutedServiceSpec` with its admission, closure, wire and fixture groups, `RoutedServiceContractSpec`, and two
  compile-fail fixtures that refuse forging a `Plan` or a `Receipt`, one by constructor and one by record update.
- The compiled controls `routed-service-controls`, which rebuild the isolated contract under one-line source changes
  and require the uncovered-route and dropped-engine cases to fail.
- The phase manifest, the Gate leg for the controls and the governed documents.

#### Validation

On 2026-12-16 on linux-cpu (native x86_64 Ubuntu 24.04.5, GHC 9.12.4), over the landed tree in a scratch copy, the 48
`RoutedServiceSpec` cases (15 admission, 21 closure, 9 wire, 3 fixture, including the two `RoutedServiceContractSpec`
cases) passed in 0.14 seconds over the recorded goldens, with the 616 cases of the compile-fail, export-pin,
portability, effect, specification-index and coverage-declaration groups (148.32 seconds) and the governed
documentation case (46.41 seconds). Both compile-fail fixtures (`ForgeRoutedPlanAndReceipt.hs` by constructor and
`UpdateRoutedReceipt.hs` by record update) are refused. `cabal test --offline routed-service-controls
--test-show-details=direct` from `quality/routed-service/` passed in 22.24 seconds with both registered mutations,
`admit-route-without-journey` and `admit-missing-engine-result`, exposed by the same assertions. The review's sweep of
88 one-line mutants of the contract and its decoders killed 83; the survivors are one no-op control and two order
and marker nits. The five goldens are recordings of the deployed topology (run cap1, deployment 3a9be6a8a17f;
Playwright 1.65.2 over Chromium, Firefox, WebKit and the request client): the fixture service image was built from the
published base image, ran on a private labelled network publishing no port, the stock reporter's list and run commands
ran from a client container, and the service's journal, stored notes and route list were read back; every
container, network, volume and image labelled for the recording was removed afterwards. The literals that pin them (35
journal hits, the per-engine counts and the identity) were rechecked against them by the passing cases. Size is
classified as the standards allow: the cap applies to what ships, `Routed.hs` and `Wire.hs` measure 282 and 131
significant lines (413 in two modules), the fixture service (93) is a proof fixture counted separately, the 21 types
are one contract's vocabulary and the specs are outside the cap.

#### Remaining Work

None.

### Sprint 22.27: Routed service proof [Done]

**Status**: Done
**Implementation**: `quality/routed-service/live`, `quality/routed-service/playwright/controls`,
`quality/routed-service/playwright/playwright.controls.config.ts`,
`quality/routed-service/hostbootstrap-routed-service-proof.cabal`, `quality/scopes/22.yaml`
**Substrates**: linux-cpu
**Contracts checked**: [web service testing](../documents/engineering/web_service_testing.md), [mutation and gate evidence](../documents/engineering/gate_evidence.md).

#### Objective

Exercise the owned service through its deployed public route and collect independent browser and request-client results.

#### Deliverables

- The live supervisor, the test suite `routed-service-live` of the isolated proof package. Asked for with
  `HOSTBOOTSTRAP_ROUTED_SERVICE_LIVE=1` on a Linux host with a Docker daemon, it builds the fixture service image from
  the published base image, runs the service on a private labelled network that publishes no port, and reaches it only
  as `routed-service:8080` from client containers started from the same image. Unset it reports that it was not
  requested and passes; any other value fails. It imports the contract from the core source tree and edits no core
  source. The fixture stays independent of the worked demo.
- Admission before any browser starts: the runner's own listing and the routes the service reports serving are checked
  against the service-owned inventory. Chromium, Firefox, WebKit and the request client then run all nine cases once,
  and the service's own journal and stored notes, read back through a separate read-only container, close the run into
  one receipt per required case, each written as a JSON file the supervisor builds from the receipt's fields into its
  own temporary directory.
- The missing-result control: a run whose Firefox projects are not executed is refused with exactly the two uncollected
  Firefox cases and issues no receipt.
- The mock control: the controls configuration and the spec under `quality/routed-service/playwright/controls` answer
  every browser request locally, forge the deployment header and pass all three interface assertions; closure refuses
  exactly the declared requests and stored notes of the six browser cases and leaves the three request cases untouched.
- The cleanup observation: before teardown the containers, network, volume and image labelled for the run are listed,
  and after it all four listings are empty; a run that fails part way tears down by label too.
- The `routed-service-live` stanza of the proof package, the manifest's inputs, commands and cases, the Gate leg and
  the governed documents.

#### Validation

On 2026-12-16 on linux-cpu, over the landed tree in a scratch copy, the live suite built under the proof package's
warning policy; with the variable unset it printed that the lane was not requested and both cases passed in 0.01
seconds, and with the value 0 and with an empty value both cases failed with “HOSTBOOTSTRAP_ROUTED_SERVICE_LIVE must
be unset or 1” naming the value. The controls configuration and its spec are present under
`quality/routed-service/playwright/controls`, and the routed controls pass as Sprint 22.26 records. The lane's own
observation on the deployed topology is Sprint 22.25's record, never this sprint's.

#### Remaining Work

None. The lane's live observation is recorded by Sprint 22.25.

### Sprint 22.28: Re-run the declared gate under the one-machine standards [Done]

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

On 2026-12-18 the declared gate ran unchanged on this desktop and its dedicated guest. `cabal test all` from `core/` is the clean guest sweep over the same tree: 6,324 of 6,324 cases passed in 5,726.65 seconds (109 minutes of wall time with the build) in the dedicated x86_64 Ubuntu 24.04.5 CPU guest of this desktop (Linux 6.8.0-151, nested KVM, Incus 6.0.0, Docker 29.1.3, Kind 0.32.0, kubectl 1.36.1, Helm 4.3.1) with the soft open-file limit at 1,048,576 and `HOSTBOOTSTRAP_PROVIDER_LIVE_CONFIRM=incus-direct-host` set, after the same command passed on the desktop itself (Sprint 2.15 and Sprint 13.73). The live `service run` ran through the guest's focused `CLISpec` group (168 cases in 156.03 seconds). On the desktop, `cabal test --offline routed-service-controls --test-show-details=direct` passed (1 case in 32.96 seconds) and `HOSTBOOTSTRAP_ROUTED_SERVICE_LIVE=1 cabal test --offline routed-service-live --test-show-details=direct` passed both cases in 181.52 seconds on the desktop's Docker, whose first step pulled the published base image. No source covered by this phase was edited during these runs; the Phase 22 covers digest measured a17775d1d94a3ed9fa1107ba2aac595271ae97f8b8d8c7d703c5eda0d8715625 after them and again after the closure edits.

#### Remaining Work

None.

## Recorded runs

These dated rows cover the commands and inputs recorded at the time. The current gate additionally
requires the open qualifications above.

**Gate evidence**: 2026-12-16 ; matt-caledon-desktop (native x86_64 Ubuntu 24.04.5 LTS, Linux 7.0.0-44-generic, Docker 29.10.1) and a dedicated x86_64 Ubuntu 24.04.5 CPU guest with Linux 6.8.0-151, nested KVM, Incus 6.0.0 and QEMU 8.2.2, GHC 9.12.4 and Cabal 3.16.1.0, Docker 29.1.3, Kind 0.32.0, Kubernetes and kubectl 1.36.1 and Helm 4.3.1 ; `cabal test all --test-show-details=direct` from guest `core/` with the soft open-file limit at 1,048,576 (6323 of 6323 cases in 5,021.94 s) and the live `service run` through the guest's `cabal test hostbootstrap-core:test:hostbootstrap-core-test --test-options='--pattern CLISpec'` from guest `core/` (168 cases in 100.98 s) and `cabal test --offline routed-service-controls --test-show-details=direct` (1 of 1 in 23.55 s) and `HOSTBOOTSTRAP_ROUTED_SERVICE_LIVE=1 cabal test --offline routed-service-live --test-show-details=direct` (2 of 2 in 45.26 s over the republished cpu base image with Playwright 1.66.0) from `quality/routed-service/` ; pass ; covers fdcf6d31453897d804123af6ee30190ddf1f66d86510a07cdadb541c4798dcdb
**Gate evidence**: 2026-12-11 ; Apple M1 Max macOS host (Darwin 27.2) running a dedicated aarch64 Ubuntu 24.04 Lima VZ guest with Linux 6.8.0-117-generic, GHC 9.12.4 and Cabal 3.16.1.0, Docker 29.1.3 and Kind 0.33.0 ; `cabal test all --test-show-details=direct` from guest `core/` (6071 of 6071 cases in 1,238 s, the `provider-live` component passing with its live provider run not requested) and the live `service run` through the guest's `cabal test hostbootstrap-core:test:hostbootstrap-core-test --test-options='--pattern CLISpec --hide-successes'` from guest `core/` (145 cases) ; pass ; covers f3645c4849cf60f825b18802c92d0b42295e2dc8af0cd003b47c3142464147e6

## Remaining Work

None.

## Documentation Requirements

**Architecture contracts:**
- `documents/architecture/hostbootstrap_core_library.md` — the fixed `service` surface.
- `documents/architecture/composition_methodology.md` — role adoption at `service run`.

**Engineering contracts:**
- `documents/engineering/testing.md` — the gate kinds this phase closes on and the run it records.
- `documents/engineering/accelerator_daemon.md` — daemon startup ordering and teardown expectations.
- `documents/engineering/web_service_testing.md` — the routed coverage contract and the reusable proof's status.
- `documents/languages/playwright.md` — the fixture's client invocation and the case-declaring helper.

**Cross-references to verify:**
- `development_plan_standards.md` § AA names this phase as the owner of the service runtime.
