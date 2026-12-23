# Phase 20 — `test` and `context` command semantics

**Status**: Done
**Depends on**: Phase 19 (test harness and exclusive run ownership)
**Substrates**: linux-cpu
**Gate**: `cabal test all` from `core/`, plus the focused `CLISpec` and `ContextSpec`
groups inside a realized linux-cpu host
Also check mandatory quality dispatch and phase-authorized full versus exact-case execution through the public entry.
**Gate kind**: deferred
**Gate evidence**: 2026-12-22 ; matt-caledon-desktop (native x86_64 Ubuntu 24.04.5 LTS, Linux 7.0.0-44-generic) and a dedicated x86_64 Ubuntu 24.04.5 CPU guest with Linux 6.8.0-151, nested KVM, Incus 6.0.0 and QEMU 8.2.2, GHC 9.12.4 and Cabal 3.16.1.0, Docker 29.1.3, Kind 0.32.0, Kubernetes and kubectl 1.36.1 and Helm 4.3.1 ; `cabal test all --test-show-details=direct` from guest `core/` with the soft open-file limit at its default 1,024 (6,344 of 6,344 cases in 3,991.91 s), then focused `CLISpec` (168 cases in 152.48 s) and `ContextSpec` (130 cases in 5.43 s) with `--test-options='--pattern <spec>'` ; pass ; covers 5a1a17feee9d4c76ecf360c3dd424322d41dcfc820dd58d920899e8a44c4bde7
**Evidence covers**: `quality/scopes/20.yaml`

> **Purpose**: Fix the exact grammar and side-effect boundary of `test init`, `test run <case-id>|all`,
> `context`, and `check-code`.

## Phase Objective

The engine exists; this phase is the surface an operator actually types. Two properties matter: each verb's
grammar names what it operates on in the project's own typed vocabulary, and each verb's side effects are
exactly what its name implies — `context` reads and never writes, `test init` writes only the test config, and
`test run` is the only verb that mutates infrastructure.

## Sprints

### Sprint 20.1: `test init` and its overwrite policy [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Config/Schema.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command.hs`, `core/hostbootstrap-core/test/CLISpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/hostbootstrap_core_library.md`

#### Objective

Write the test config, and be explicit about replacing one.

#### Deliverables

- `test init` writes `<project>.test.dhall` from the project's own typed test-config vocabulary.
- The writer request is opaque: a caller supplies the project's typed values, not a rendered file, so core cannot
  be asked to write arbitrary bytes.
- The request's destination is bound to the installed identity: `testConfigWriteFor` takes the
  `InstalledProjectIdentity projectId` that `testCommand` already holds, never a `Text` name, and resolves
  `siblingTestConfigPath (installedProjectName project)`. A name carrying a separator, `..`, or an absolute or
  drive-qualified form never reaches the path join, because `withInstalledProjectKernel` admits only
  alphanumerics, `-`, and `_`.
- `installTestConfig` forces the rendered bytes into a temporary file in the sibling directory before the
  destination is touched, then publishes in one kernel operation: `RefuseExistingTestConfig` publishes through
  `linkNoReplace`, so a name taken at any moment (a file created after the existence check, or a dangling
  symlink) yields `TestConfigExists` and the existing entry is left as it was; `ReplaceExistingTestConfig`
  renames the temporary over the target. A failed or interrupted write leaves the prior test config
  byte-identical and no temporary file behind.
- The overwrite policy is stated rather than implied: an existing config is refused unless replacement is
  requested explicitly, and the refusal names the file
  (`test init: <path> already exists; pass --replace to overwrite it`).
- `test init` writes only `<project>.test.dhall`; it neither reads nor creates the sibling `<project>.dhall`.
- On a host with no build directory, `test run` refuses by naming the missing test config
  (``test run: missing <path>; run `<progName> test init` first``) before any sweep, lease, or variant, which
  is the documented sequence rather than a defect.

#### Validation

`CLISpec` covers the grammar, the typed request, and both overwrite branches: a first `test init` writes, a
second refuses and leaves an operator's edit byte-identical, and `--replace` is the only route that
overwrites. `cabal test all --ghc-options=-Werror` from `core/` passed 998/998 on 2026-08-05 (aarch64-osx,
GHC 9.12.4), and the demo suite passed 112/112.

The sprint closes when these `CLISpec` cases exist and pass under `cabal test all` from `core/` and from
`demo/`:

- "test init refuses an existing test config unless replacement is requested" asserts, for each refused
  `init`, that the subprocess exit is `ExitFailure 1` and its stderr contains
  `<testPath> already exists; pass --replace to overwrite it`.
- "test init writes a test config without a pre-existing project config" asserts the sibling
  `<project>.dhall` is absent before the call and still absent after it, and that the test config exists.
- "test run fails fast without a test.dhall" runs with no sibling `<project>.dhall` and no test config,
  asserts the subprocess exit is `ExitFailure 1`, its stderr contains
  ``test run: missing <testPath>; run `<progName> test init` first``, and the protected store under the
  working directory is unchanged.
- "test config writer resolves only the installed project's sibling" asserts that a request built under
  `withInstalledProjectIdentity projectName` has `Schema.testConfigWritePath` equal to
  `Schema.siblingTestConfigPath projectName`, whose directory is the test executable's directory, and that
  `withInstalledProjectIdentity "../escape"` returns `Left (AuthorityInvalidIdentity _)`.
- "test config replace leaves the prior file intact when rendering fails" asserts that
  `installTestConfig ReplaceExistingTestConfig` with a value whose rendering throws rethrows, leaves the existing
  test config byte-identical, and leaves no `.hostbootstrap-config.tmp`-prefixed file in its directory.
- "test config refuse creates nothing when rendering fails" asserts that `installTestConfig
  RefuseExistingTestConfig` with the same throwing value and no existing test config rethrows, leaves the
  destination absent, and leaves no temporary file in its directory.

Closing evidence, 2026-11-10, native Windows 11 Pro 10.0.26300 (GHC 9.12.4, Cabal 3.16.1.0):
`Schema.testConfigWriteFor` takes the `InstalledProjectIdentity` that `testCommand` holds and resolves
`siblingTestConfigPath (installedProjectName project)`, and `runTestInit` passes `project`.
`Schema.installTestConfig` forces `renderProjectConfigBytes` into a same-directory `.hostbootstrap-config.tmp` file,
flushes and closes it before touching the destination, publishes `RefuseExistingTestConfig` through `linkNoReplace`
(a taken name or dangling symlink yields `TestConfigExists`) and `ReplaceExistingTestConfig` through `renameFile`, and
removes the temporary on every exit path. `CLISpec` asserts the exact `<testPath> already exists; pass --replace to
overwrite it` refusal for each refused `init`, that `test init` leaves the sibling `<project>.dhall` absent before and
after, that `test run` without a test config and without a sibling config exits `ExitFailure 1` naming
`test run: missing <testPath>` and ``test init` first`` with the protected-store tree unchanged, that the writer
resolves only the installed project's sibling and `withInstalledProjectIdentity "../escape"` returns
`Left (AuthorityInvalidIdentity _)`, and that a failing render leaves the prior file byte-identical under replace and
creates nothing under refuse, with no temporary behind. The cases run in-process with captured stderr rather than
through the plan's cliFixtureResult subprocess runner. The warning-clean `cabal test all` from `core/` and from
`demo/` passed (5336 tests, and the demo suite's 169).

#### Remaining Work

None.

### Sprint 20.2: `test run <case-id>|all` [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Command.hs`, `core/hostbootstrap-core/test/CLISpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Select compiled cases by their typed identity.

#### Deliverables

- The selector takes a validated `CaseId` or `all`; an unknown case is refused before any variant runs, by
  naming the compiled set (`unknown test case "<id>"; available: <ids>, all`) rather than running nothing and
  reporting success or widening to the whole matrix.
- Help text and metavariables name a case, not a suite, so the surface matches the typed vocabulary.
- `test run` is the only verb in this phase with infrastructure side effects, and it enters through the harness
  ownership bracket. At the command surface, an operator's existing sibling `<project>.dhall` refuses the run
  (`a production config already exists at <path>; refusing to overwrite it`) and survives it byte-identical.
- `check-code` is the project's canonical quality gate verb and is supplied by construction.

#### Validation

`CLISpec` covers selection and the rendered help: the metavariable is `CASE-ID` and no surface text says
"suite", asserted against the real `--help` output of a subprocess running the actual parser.

The sprint closes when these `CLISpec` cases exist and pass under `cabal test all` from `core/` and from
`demo/`:

- "test run refuses an unknown case by naming the compiled set" observes `ExitFailure 1`, stderr containing
  `unknown test case "no-such-case"; available: ok, all`, and no assertion environment opened.
- "test run names a compiled case, not a suite, in its surface text" asserts the help contains the exact
  phrases ``or `all` for every compiled case`` and ``or `all` for the whole matrix``.
- "test run refuses to overwrite an existing sibling project config" runs a spec whose Harness run would
  otherwise succeed, observes `ExitFailure 1` and the production-config refusal text naming the path, the
  config's bytes unchanged, and no assertion environment opened.
- "test init then test run exits non-zero when a case fails (config is generated then removed)" observes the
  generated config present while the case asserts, the failing case's assertion invoked, and the config absent
  afterwards.

Closing evidence, 2026-11-09, native Windows 11 Pro 10.0.26300 (GHC 9.12.4, Cabal 3.16.1.0): the four `CLISpec` cases
run in-process with captured output rather than through subprocess fixtures. "test run refuses an unknown case by
naming the compiled set" asserts `ExitFailure 1`, the exact `unknown test case "no-such-case"; available: ok, all`
line, and that the assertion environment never opened. "test run names a compiled case, not a suite, in its surface
text" pins the exact ``or `all` for every compiled case`` and ``or `all` for the whole matrix`` phrases. "test run
refuses to overwrite an existing sibling project config" runs a spec whose run would otherwise succeed and asserts
`ExitFailure 1`, the production-config refusal naming the path (captured from stdout and stderr by the new
`captureCLIExitOutput`), the config bytes unchanged, and no assertion environment opened. "test init then test run
exits non-zero when a case fails (config is generated then removed)" observes the generated config present each time
an assertion environment opens, the failing assertion invoked, and the config absent afterwards; the fixture plans
two variants (default and alternate), so the observations are `[True, True]` and two invocations, not the single
observation the plan text assumed. The warning-clean `cabal test all` from `core/` and from `demo/` passed.

#### Remaining Work

None.

### Sprint 20.3: Read-only `context` introspection [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Context.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command.hs`,
`core/hostbootstrap-core/test/ContextSpec.hs`, `core/hostbootstrap-core/test/CLISpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/binary_context_config.md`

#### Objective

Show the composition without touching anything.

#### Deliverables

- `context inspect` (the sibling `<project>.dhall`) and `context show FILE` decode the config and print
  `Context.renderComposition` of its explicit binary context: the `topologyFrames` chain, one line per frame
  with frame id, provider, kind, and parent, and the `currentFrame` marked. Every `<project>.dhall` renders
  uniformly, whatever roles it declares, without special-casing a frame.
- What `context` prints is the config's declared composition; it constructs no `ProjectPlan`, so it does not
  render the plan's step frames.
- A missing or undecodable config is a one-line refusal (`context: no config at <path>`, or
  `context: failed to decode <path>` and the decoder error's first line, whose exact form Sprint 20.8 sets),
  not a backtrace.
- It performs no write of any kind — no config, no state, no identity install, no provider call.

#### Validation

`ContextSpec` "renderComposition renders the lift chain with the current frame highlighted" pins the
rendering with the current frame at the project-container frame.

The sprint closes when these cases exist and pass under `cabal test all` from `core/` :

- `ContextSpec`: `renderComposition` with the current frame at `host-orchestrator-0` and at
  `vm-orchestrator-1` of the same three-frame `sampleContext` marks exactly that line with `  -> ` and every
  other line with `   . `.
- `CLISpec` "context inspect and context show render the sibling composition and write nothing": both verbs
  exit 0, print `Context.renderComposition` of the written config's context, and leave the executable's
  sibling directory and the working directory's `.hostbootstrap` tree byte-identical.
- `CLISpec` "context inspect refuses a missing sibling config and writes nothing": `ExitFailure 1`, stderr
  containing `context: no config at <cfgPath>`, and both trees byte-identical.

Closing evidence, 2026-11-10, native Windows 11 Pro 10.0.26300 (GHC 9.12.4, Cabal 3.16.1.0): `ContextSpec`
"renderComposition marks only the host frame when it is current" and "... only the VM frame when it is current" build
`sampleContext { currentFrame = ... }` and assert the full rendered string, marking exactly one line with `  -> ` and
every other with `   . `. `CLISpec` "context inspect and context show render the sibling composition and write
nothing" writes the sibling config, runs both verbs through the real parser, and asserts `Right ()`, the exact
`Context.renderComposition` of the config's context ending the captured stdout and printed once (in-process stdout also
carries the test runner's progress line, so this replaces the plan's exact-equality subprocess check), the executable's
sibling directory unchanged by file size (it holds the test binary), and the `.hostbootstrap` tree byte-identical.
"context inspect refuses a missing sibling config and writes nothing" asserts `ExitFailure 1`, stderr containing
`context: no config at <cfgPath>`, and the `.hostbootstrap` tree byte-identical. The warning-clean `cabal test all` from
`core/` and from `demo/` passed.

#### Remaining Work

None.

### Sprint 20.4: Realized-Linux verb-sequence acceptance [Done]

**Status**: Done
**Implementation**: none — this sprint changes no source
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Record the live sequence this phase's grammar owes, as a sprint rather than as a preamble nothing counts.

#### Deliverables

- Zero production lines. Sprints 20.1 through 20.3 close on the host static gate; what is left is running
  the verbs where their side effects are real.
- The phase-owned concrete command fixture invokes the real parser for `test init`, `test run`, and `context`
  inside a realized Linux substrate. Its focused `CLISpec` and `ContextSpec` groups carry the side-effect
  boundary cases Sprints 20.1 through 20.3 name — `context` reads and never writes, `test init` writes only
  the test config, and `test run` is the only verb that enters Harness mutation — so running them there
  observes each boundary on linux-cpu.
- The overwrite policy and the case-selector surface are exercised against their exact current shape,
  because a sequence run against an older grammar is evidence about that grammar.
- Dated evidence names the substrate realization and the outer host.

#### Validation

The focused real-parser groups. They assert nothing beyond this phase's static contract; running them inside
the realized substrate confirms that the exact current parser, typed fixture, filesystem effects, and process
exit behavior hold on linux-cpu without importing the worked demo's later provider and workload lifecycle.

Dated realized-host evidence: on 2026-08-22, inside a disposable Ubuntu 24.04 amd64 Incus VM on a Linux
outer host, `CLISpec` passed 57/57 with `--ghc-options=-Werror`, including the actual `test init` → exact
Harness `test run` paths, overwrite/refusal cases, selector/help grammar, and cleanup. `ContextSpec` plus the
matching `LiftContextSpec` selection passed 84/84 with `--ghc-options=-Werror`, including composition rendering,
missing/decode refusals, topology/current-frame validation, and the pure lift composition.

#### Remaining Work

None.

### Sprint 20.5: The realized-host CLI and context run [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Record the dated focused `CLISpec` and `ContextSpec` selection inside a realized linux-cpu host.

#### Deliverables

- one dated run of both groups with `--ghc-options=-Werror` inside a realized linux-cpu host.

#### Validation

On 2026-09-06, both focused groups passed inside a realized `linux-cpu` host — the published
`basecontainer-cpu-arm64` base at digest
`sha256:3634916e85b1fda411ae671a4bca2f72745e0bd106e2e9efebccc25415e0bc49`, reporting "Linux aarch64"
with the pinned GHC 9.12.4 and Cabal 3.16.1.0. `CLISpec` passed `58/58` and `ContextSpec` passed
`85/85`, both under `-Werror`.

The run is recorded against a writable copy of the working tree inside the realization. A first attempt
mounted the tree read-only and four `CLISpec` cases refused with
`could not take the run liveness lock: … Read-only file system`. That is the harness being observed
correctly rather than a defect: those cases take the protected store's run-liveness lock under the
project root, so a root that cannot be written is a refusal the ownership seam is supposed to produce.
It is recorded because it is the difference between this gate having run and having appeared to.

On 2026-09-09, the focused `CLISpec` group passes 64/64 in 2.12 seconds and the `ContextSpec`
selection passes 85/85 in 0.23 seconds on Ubuntu 24.04.4 LTS through WSL2, using GHC 9.12.4
and Cabal 3.16.1.0. The complete core gate passes 2,504/2,504 in 190.86 seconds on that realization
and 2,499/2,499 in 499.45 seconds on the Windows outer host. All 971 tracked working-tree files
match the validated Linux copy byte for byte. The focused command selection retains the exact Harness
mutation boundary cases; its covered digest matches the header evidence.

#### Remaining Work

None.

### Sprint 20.6: The initializer carries the role it parsed [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Command.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/binary_context_config.md`

#### Objective

§ Z fixes this surface's grammar and its side-effect boundary. The initializer takes its default role
as rendered text and hands that text to a decision about installed identity, so the surface is where a
parsed value is turned back into a string and compared. This sprint is the command-surface half of that
change: the parser's default and help text are rendered from the role value rather than carrying a
second literal spelling of it.

#### Deliverables

- The initializer's role parameter is the parsed role kind.
- The parser default and its help text render that value.
- No literal role spelling remains at this surface.
- The command suite covers an aliased and a normalised spelling reaching the same parsed value.

#### Validation

The host static gate, plus this phase's focused command and context suites. The gate-evidence row
records both the full suite and the focused legs its gate names.

`initParserInfo` takes `Context.ContextKind`, the `--role` default and its shown value are rendered from
that parsed role, the help text lists `configRoleNames`, and the identity decision compares
`roleKind == defaultRole`; no role spelling remains in the module outside prose. `ContextSpec` covers the
canonical, aliased, and case/separator-normalised spellings of the default role reaching one provisioning
decision, and refuses provisioning for another role at the same path. On 2026-09-13 the complete
2,536/2,536 `cabal test all` ran on the x86_64 Linux gate host, and the focused 64/64 `CLISpec` and
88/88 `ContextSpec` legs were built and run inside a realized `linux-cpu` container. One gate-evidence
row records both legs and the re-measured covers digest.

#### Remaining Work

None.

### Sprint 20.7: The `test` surface refuses an off-root invocation [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Command.hs`,
`core/hostbootstrap-core/test/CLISpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/harness_workflow.md`, `documents/engineering/testing.md`

#### Objective

§ Z makes the `test` surface root-only: an invocation from a non-root frame is refused before any lifecycle
read or mutation. `testCommand` states "root-only" in its `progDesc` and applies no binary-context root gate
to `test init` or `test run`; `test run`'s only refusal of a child frame is the harness's existing-config
precondition, which runs inside the protected transaction after the abandoned-run sweep, and `test init`
has no refusal at all. This sprint builds the one root gate both subcommands pass first.

#### Deliverables

- One root gate, evaluated by `test init` before it builds the test-config request and by `test run`
  before it reads `<project>.test.dhall` or enters `withCanonicalProjectRoot`.
- When the executable's sibling `<project>.dhall` exists, the gate decodes it and validates its topology,
  and refuses unless `Context.isRootFrame` holds for its context; the refusal names the current frame.
- A sibling config that is present but undecodable is refused by the gate with a one-line diagnostic, never
  treated as root.
- With no sibling config, the gate admits the invocation, so `test init` stays a bootstrap entrypoint and
  `test run` keeps its existing-config precondition inside the protected transaction.
- A refused invocation writes no test config, reads no test config, and creates no protected-store entry.

#### Validation

The sprint closes when these `CLISpec` cases exist and pass under `cabal test all` from `core/` and from
`demo/`:

- "test init refuses an off-root invocation and writes nothing": with a sibling config whose current frame
  is non-root, `test init` exits `ExitFailure 1`, stderr names the current frame, and the test config is
  absent afterwards.
- "test run refuses an off-root invocation before any lifecycle read": with the same sibling config and a
  test config present, `test run all` exits `ExitFailure 1`, stderr names the current frame, the protected
  store listing under the working directory is unchanged, and the suite's assertion opener is never called.
- "test init admits the root frame and the absent config": `test init` succeeds with no sibling config and
  with a sibling config whose current frame is the root frame.

Closing evidence, 2026-11-10, native Windows 11 Pro 10.0.26300 (GHC 9.12.4, Cabal 3.16.1.0): `Command.hs` carries one
`rootGate`, the first action of both `runTestInit` and `runTestRun`. With a sibling `<project>.dhall` present it decodes
the file with the binary's Production `ProjectCodec`, runs `Context.validateTopology`, and dies with
`test: refusing a non-root invocation: current frame <frame> is not the root frame` unless `Context.isRootFrame` holds;
an undecodable file dies with `test: failed to decode <path>: ...`; with no sibling config it admits the invocation.
The `test` command's help no longer claims "(root-only)". `CLISpec` pins "test init refuses an off-root invocation and
writes nothing" (a sibling config built with `Context.deriveVMContext`, so its current frame has a parent),
"test run refuses an off-root invocation before any lifecycle read" (the `.hostbootstrap` tree unchanged and the
assertion opener never called), "test init refuses an undecodable sibling config instead of treating it as root", and
"test init admits the root frame and the absent config". The cases run in-process with captured stderr rather than
through the plan's subprocess runner. The warning-clean `cabal test all` from `core/` and from `demo/` passed.

#### Remaining Work

None.

### Sprint 20.8: `context` refuses a role wire and names the codec it decodes with [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Command.hs`,
`core/hostbootstrap-core/test/CLISpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/binary_context_config.md`

#### Objective

The config-free `context inspect`/`context show` decode with what a command that holds no authority can
obtain. `coreCommands` hands `contextCommand` the binary's one Production `ProjectCodec`; a Harness
`ProjectCodec` exists only inside `withHarnessProjectCodec`, which takes a run's `HarnessConfigAuthority`, and
`context` holds no run. The full project wire carries no scope field and `BinaryContext` carries no scope, so
the rendered composition asserts no scope: a Harness-scoped config whose wire is also a valid Production wire
renders, and one that carries a Harness-only value (a `TestPlaintext` secret) fails the Production decode.
The decoded config reaches only `Context.renderComposition`; no lifecycle, handoff, or authority-bearing
surface receives it. This sprint makes the two refusals say what they are: a role wire is refused by the
first-stage envelope check the
[Dhall-configuration-and-generic-project-model phase](phase-7-dhall-configuration-and-project-model.md)
adds for project lifecycle and `check-code` (Sprint 7.15) before any second-stage decode, and a full-wire
decode failure names the Production codec it ran.

#### Deliverables

- `readContextConfig`, which `context inspect` and `context show FILE` both call, reads the file's text and
  runs Sprint 7.15's first-stage envelope check before `decodeProjectCodecWithSettings`; a `ServiceRoleWire`
  exits 1 with the one line `context: <path> holds a service role wire; context renders a full project
  config`, and no decoder runs.
- A full wire that the Production `ProjectCodec` cannot decode exits 1 with the one line
  `context: failed to decode <path> with the Production project codec: <first line of the decoder error>`.
- A file the Production codec decodes renders `Context.renderComposition` of its context and nothing else,
  whichever scope's codec wrote it; `context: no config at <path>` is unchanged.
- Every refusal and every rendering writes nothing.

#### Validation

The sprint closes when these cases exist and pass under `cabal test all` from `core/` :

- `CLISpec` "context refuses a service role wire before decoding it": the role wire built the way
  `withVerifiedServiceRuntime` builds its `roleWire` (`withProductionProjectCodec @Fixture.ProjectConfig
  @Fixture.FixtureProject`, `withFinalizedServiceRegistry ProductionScope`, `withSelectedServiceProgram`,
  `renderValidatedServiceRequest`), written once to a temporary file under `context-show-file` and once to
  the sibling `cfgPath` under `context-inspect`; each run is `ExitFailure 1`, stderr contains
  `holds a service role wire; context renders a full project config` and not `failed to decode`, and both
  snapshotted trees are byte-identical.
- `CLISpec` "context show renders a Harness-written fixture config and asserts no scope": a
  `Fixture.defaultProjectConfig projectName "." HostOrchestrator` written with
  `Schema.publishScopedProjectConfigFile OverwriteExistingOutput` through `withHarnessProjectCodec @Fixture.ProjectConfig
  (V.harnessConfigAuthority authority)` inside `withFixtureHarnessAuthority`; `context-show-file` is
  `ExitSuccess` with stdout exactly `Context.renderComposition (cfgContext cfg)`, and the trees are
  byte-identical.
- `CLISpec` "context show names the Production codec when a file does not decode": a `SecretProjectConfig`
  Harness wire carrying `V.testPlaintextSecret (V.harnessConfigAuthority authority) (V.TestSecret
  "fixture")`, rendered as `SchemaSpec` renders its injected Harness config; `context-show-file` is
  `ExitFailure 1`, stderr contains `context: failed to decode <file> with the Production project codec: `,
  and the trees are byte-identical.
- The cases of Sprint 20.3 pass unchanged.

Closing evidence, 2026-11-10, native Windows 11 Pro 10.0.26300 (GHC 9.12.4, Cabal 3.16.1.0): `readContextConfig`
(`Command.hs`) reads the file's bytes (a non-UTF-8 file is refused with the Production-codec line), runs the first-stage
`inspectConfigWireKind` with settings rooted at the file's own directory, refuses a `ServiceRoleWire` with
`context: <path> holds a service role wire; context renders a full project config` before any decoder runs, and
otherwise decodes through `decodeProjectCodecWithSettings` with the same file-rooted settings, mapping a failure to
`context: failed to decode <path> with the Production project codec: <first line>`. `CLISpec` pins "context refuses a
service role wire before decoding it" (both verbs, no "failed to decode", the `.hostbootstrap` tree unchanged),
"context show renders a Harness-written fixture config and asserts no scope" (a config written through
`withHarnessProjectCodec` renders its composition with the tree unchanged), and "context show names the Production
codec when a file does not decode". The cases run in-process with captured output rather than through the plan's
subprocess runner. The warning-clean `cabal test all` from `core/` and from `demo/` passed.

#### Remaining Work

None.


### Sprint 20.9: Re-run the phase gate on a realized linux-cpu host [Done]

**Status**: Done
**Implementation**: none; this sprint reruns the phase's declared gate
**Substrates**: linux-cpu
**Contracts checked**: `DEVELOPMENT_PLAN/README.md`

#### Objective

Restore the completion evidence that Sprints 20.1, 20.7, and 20.8 expired by editing `Command.hs`, `Config/Schema.hs`,
`CLISpec.hs`, and `ContextSpec.hs`, paths in this phase's `**Evidence covers**` set. This is evidence expiry under
§ C, not a design-error reopening.

#### Deliverables

- Run the declared gate: `cabal test all` from `core/`, then the focused `CLISpec` and `ContextSpec` groups, on a
  realized linux-cpu host.
- Re-record `**Gate evidence**` with the new `**Evidence covers**` digest and set the phase `Done`.

#### Validation

2026-11-10, x86_64 Ubuntu 24.04.5 LTS under WSL2 (the `hostbootstrap-linux-d` distribution; Linux
6.18.54.1-microsoft-standard-WSL2, GHC 9.12.4, Cabal 3.16.1.0). The first full run passed 5334 of 5336: the
`RecoveryInterruptionSpec` case "destroy-settled survives a real process death with terminal lease and mode" timed out
at its fixed five-second subprocess-sentinel wait, and `CoverageManifest` failed on that row's missing completion. With
the wait widened the case passes alone in 44.9 seconds, so the failure was the test's timing bound on a slow
virtualized host, not a regression; `awaitFile` now waits up to a minute. The rerun of `cabal test all` from `core/`
passed 5336 of 5336 in 6787 seconds with the `recovery-interruption` row completing (1,0), the focused `CLISpec` group
passed 103 of 103, and the focused `ContextSpec` group passed. The provider-live component reported its declared
no-request Unsupported outcome and exited successfully.

#### Remaining Work

None.

### Sprint 20.10: Re-run the phase gate after the contended-liveness case [Done]

**Status**: Done
**Implementation**: none; this sprint reruns the phase's declared gate
**Substrates**: linux-cpu
**Contracts checked**: `DEVELOPMENT_PLAN/README.md`

#### Objective

Restore the completion evidence that the contended-liveness case added to `CLISpec.hs` expired, a path in this
phase's `**Evidence covers**` set. This is evidence expiry under § C, not a design-error reopening.

#### Deliverables

- Run the declared gate: `cabal test all` from `core/`, then the focused `CLISpec` and `ContextSpec` groups, on a
  realized linux-cpu host.
- Re-record `**Gate evidence**` with the new `**Evidence covers**` digest and set the phase `Done`.

#### Validation

On 2026-11-27 on native x86_64 Ubuntu 24.04.5 LTS (Linux 7.0.0-42) with GHC 9.12.4 and Cabal 3.16.1.0, `cabal test all` from
`core/` passed all 5,733 tests (1,792 s) and the demo workspace passed the same 5,733 (1,817 s). The focused groups
then passed from the same build: `CLISpec` 137 of 137 and `ContextSpec` 129 of 129. The five covered files measured
`03c189c3c2468aa03985590bda1758de3d3e4f5b680adde9bf8b599c67852ea1`, which the `**Gate evidence**` row records.

#### Remaining Work

None.

### Sprint 20.11: Re-run the phase gate after the service command surface cases [Done]

**Status**: Done
**Implementation**: none; this sprint reruns the phase's declared gate
**Substrates**: linux-cpu
**Contracts checked**: `DEVELOPMENT_PLAN/README.md`

#### Objective

Restore the completion evidence that Sprint 22.1's edits to `Command.hs`, `CLISpec.hs`, and the service schema
golden expired, paths in this phase's `**Evidence covers**` set. This is evidence expiry under § C, not a
design-error reopening.

#### Deliverables

- Run the declared gate: `cabal test all` from `core/`, then the focused `CLISpec` and `ContextSpec` groups, on a
  realized linux-cpu host, once edits to the covered paths settle.
- Re-record `**Gate evidence**` with the new `**Evidence covers**` digest and set the phase `Done`.

#### Validation

On 2026-11-30 on native x86_64 Ubuntu 24.04.5 LTS (Linux 7.0.0-42) with GHC 9.12.4 and Cabal 3.16.1.0, `cabal test all`
from `core/` passed all 5,780 tests (1,903 s) and the demo workspace the same 5,780 (1,958 s). The focused groups
then passed from the same build: `CLISpec` 138 of 138 and `ContextSpec` 129 of 129. The covered files measured
`927ae71a1f99db0b5b09ac9c7aab6a006ae7e4a1dc216265a9291863eef6b63a`, which the `**Gate evidence**` row records.

#### Remaining Work

None.

### Sprint 20.12: Re-run the phase gate after the registry scope-kind change [Done]

**Status**: Done
**Implementation**: none; this sprint reruns the phase's declared gate
**Substrates**: linux-cpu
**Contracts checked**: `DEVELOPMENT_PLAN/README.md`

#### Objective

Restore the completion evidence that Sprint 22.9's edits to `CLISpec.hs` and the service schema golden expired, paths in this
phase's `**Evidence covers**` set. This is evidence expiry under § C, not a design-error reopening.

#### Deliverables

- Run the declared gate: `cabal test all` from `core/`, then the focused `CLISpec` and `ContextSpec` groups, on a
  realized linux-cpu host, once edits to the covered paths settle.
- Re-record `**Gate evidence**` with the new `**Evidence covers**` digest and set the phase `Done`.

#### Validation

Core and demo `cabal test all` each passed 5788 of 5788; focused `CLISpec` 138 and `ContextSpec` 129 passed; the new covers digest is recorded in the Gate evidence row.

#### Remaining Work

None.

### Sprint 20.13: Re-run the phase gate after the Harness ownership typing change [Done]

**Status**: Done
**Implementation**: none; this sprint reruns the phase's declared gate
**Substrates**: linux-cpu
**Contracts checked**: `DEVELOPMENT_PLAN/README.md`

#### Objective

Restore the completion evidence that Sprint 19.1's edits to `Command.hs` expired, paths in this
phase's `**Evidence covers**` set. This is evidence expiry under § C, not a design-error reopening.

#### Deliverables

- Run the declared gate: `cabal test all` from `core/`, then the focused `CLISpec` and `ContextSpec` groups, on a
  realized linux-cpu host, once edits to the covered paths settle.
- Re-record `**Gate evidence**` with the new `**Evidence covers**` digest and set the phase `Done`.

#### Validation

Core and demo `cabal test all` each passed 5798 of 5798; focused `CLISpec` 139 and `ContextSpec` 129 passed; the new covers digest is recorded in the Gate evidence row.

#### Remaining Work

None.

### Sprint 20.14: Re-run the phase gate after the Harness recovery-fixture and CLI edits [Done]

**Status**: Done
**Implementation**: none; this sprint reruns the phase's declared gate
**Substrates**: linux-cpu
**Contracts checked**: `DEVELOPMENT_PLAN/README.md`

#### Objective

Restore the completion evidence that the later edits to `Command.hs`, `CLISpec.hs`, and `ContextSpec.hs`
expired, paths in this phase's `**Evidence covers**` set. This is evidence expiry under § C, not a
design-error reopening.

#### Deliverables

- Run the declared gate: `cabal test all` from `core/`, then the focused `CLISpec` and `ContextSpec` groups, on a
  realized linux-cpu host, once edits to the covered paths settle.
- Re-record `**Gate evidence**` with the new `**Evidence covers**` digest and set the phase `Done`.

#### Validation

On 2026-12-04 on the native Ubuntu 24.04 x86_64 host: `cabal test all` from `core/` passed 5,880 tests (2,091 s); the same
suite through the demo workspace passed 5,880 tests (1,957 s); the focused `CLISpec` group passed 141 tests and
`ContextSpec` 129 tests. The `**Gate evidence**` row above carries the re-measured `**Evidence covers**` digest.

#### Remaining Work

None.

### Sprint 20.15: Refresh evidence for the recovered Harness entry [Done]

**Status**: Done
**Implementation**: none; this sprint reruns the phase's declared gate
**Substrates**: linux-cpu
**Contracts checked**: `DEVELOPMENT_PLAN/README.md`, `documents/architecture/harness_workflow.md`

#### Objective

Restore this phase's completion evidence after the recovered Harness and Production migration changes
to the covered command entry and CLI tests. Keep the documented root check aligned with the command.

#### Deliverables

- Validate the complete declared phase gate and record the covered-path digest.

#### Validation

On 2026-12-06 UTC, the phase resumed its evidence refresh. The Harness workflow now describes the
shared root check exercised by the public off-root, malformed-config, and bootstrap cases.
All 1,252 transferred files matched the dedicated realized linux-cpu guest. Its focused `CLISpec` group
passed all 144 cases in 16.45 seconds, and its `ContextSpec` group passed all 129 in 1.82 seconds.
The guest runs x86_64 Ubuntu 24.04.5 with Linux 6.8.0-151, GHC 9.12.4, and Cabal 3.16.1.0.
The desktop and guest measured `bb55ac900fe6931661dc877a3a42405ccaf953838b7ebd29f719d7826e708b2a`
over the five covered files, and the guest measured it again before shutdown. The guest's nested
instance inventory was empty.

The full native desktop core workspace passed all 5,945 cases in 2,035.17 seconds. All 1,117
core and demo paths matched the gate checkout. The separate working-tree documentation case
passed in 27.55 seconds. The covered-source digest remained the one measured in the guest.

#### Remaining Work

None.

### Sprint 20.16: Refresh evidence after the chart declaration role-type edits [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Re-run the declared gate against `core/hostbootstrap-core/test/CLISpec.hs`, which the worked-demo sprints edited when chart workload declarations gained role types.

#### Deliverables

- Record the re-run's host, command, and the new covered-source digest as a `**Gate evidence**` row.

#### Validation

Evidence expiry under § C, not a design-error reopening. On 2026-12-08 `DocValidatorSpec` reported that this phase's
`**Evidence covers**` digest changed after the worked-demo sprints edited `core/hostbootstrap-core/test/CLISpec.hs`. The
phase's own declared `**Gate**` re-runs once, after the last worked-demo core edit, so the digest is measured and recorded a single time.

On 2026-12-08, after the last worked-demo core edit, the covered-source digest measured `6ca125317ce74040109076fc71ff54280c0ed9b6bf1d07fbde29d1b84b28a51c` on the desktop and, over an exact copy of the tree, in the dedicated CPU guest. `cabal test all --test-show-details=direct` from guest `core/` (6046 of 6046 cases in 2,249 s), then focused `CLISpec` (144 cases) and `ContextSpec` (129 cases) in the guest with `cabal test hostbootstrap-core:test:hostbootstrap-core-test --test-options='--pattern CLISpec'` and `--test-options='--pattern ContextSpec'` passed in the guest. The desktop's full core run (6,046 cases) had 11 failures, all stale test fixtures that still minted the execution package without its new resource-envelope argument; those fixtures were corrected and re-passed, and the desktop's demo suite, `DocValidatorSpec`, `check_code` and the Python suite also passed.

#### Remaining Work

None.

### Sprint 20.17: Refresh evidence after the service backend builder edits [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Re-run the declared gate against the covered sources that the worked-demo sprints edited when a service definition began building its backends from the decoded role (the covered `core/hostbootstrap-core/test/CLISpec.hs` and the config schema and context modules).

#### Deliverables

- Record the re-run's host, command, and the new covered-source digest as a `**Gate evidence**` row.

#### Validation

Evidence expiry under § C, not a design-error reopening. On 2026-12-08 `DocValidatorSpec` reported this phase's `**Evidence covers**` digest changed after the worked-demo sprints edited covered sources. The phase's own declared `**Gate**` re-runs once, after the last worked-demo core edit, so the digest is measured and recorded a single time.

On 2026-12-08, after the last worked-demo core edit, the covered-source digest measured `221c45411693dcb603ce0bfb4aa576358def7ddc882c0e362aaf6955c21b59b2` on the desktop and, over an exact copy of the tree, in the dedicated CPU guest. The declared gate ran: `cabal test all --test-show-details=direct` from `core/` on the desktop (6055 of 6055 cases in 2,320 s) and in the CPU guest (6055 of 6055 cases in 2,074 s, `provider-live: PASS`), then focused `CLISpec` (144 cases) and `ContextSpec` (129 cases) in the guest with `cabal test hostbootstrap-core:test:hostbootstrap-core-test --test-options='--pattern CLISpec'` and `--test-options='--pattern ContextSpec'`. The desktop's demo suite (344 of 344), `check_code` and the Python suite (387) also passed.

#### Remaining Work

None.

### Sprint 20.18: Refresh evidence after the Harness close generation repair [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Re-run the declared gate against the covered sources that changed when the Harness close began following the broker generation the reverse had moved to (`core/hostbootstrap-core/src/HostBootstrap/Command.hs` and `core/hostbootstrap-core/test/CLISpec.hs`).

#### Deliverables

- Record the re-run's host, command, and the new covered-source digest as a `**Gate evidence**` row.

#### Validation

Evidence expiry under § C, not a design-error reopening. On 2026-12-10 `DocValidatorSpec` reported this phase's `**Evidence covers**` digest changed.

On 2026-12-10 the covered-source digest measured `fdd1b5f1c8a5eadbc6d4e9057308bd98eab51b98696c7a191831d60b6b80bfa3` on the desktop, and a hash over the covered files matched in the guest copy. The declared gate ran: `cabal test all --test-show-details=direct` from `core/` in the CPU guest (6069 of 6069 cases in 2,329 s, the `provider-live` component passing with its live provider run not requested), then focused `CLISpec` (145 cases) and `ContextSpec` (129 cases) in the guest with `cabal test hostbootstrap-core:test:hostbootstrap-core-test --test-options='--pattern CLISpec --hide-successes'` and the same command for `ContextSpec`. On the desktop the demo suite (345 of 345), `check_code` and the Python suite (387) passed on the same sources.

#### Remaining Work

None.

### Sprint 20.19: Refresh evidence after the formatter conformance pass [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Re-run the declared gate against the covered sources that changed when the core sources were brought back to the
committed style contract of § R: `core/hostbootstrap-core/src/HostBootstrap/Command.hs` and `core/hostbootstrap-core/test/CLISpec.hs`.

#### Deliverables

- Record the re-run's host, command, and the new covered-source digest as a `**Gate evidence**` row.

#### Validation

On 2026-12-11 the core sources were brought back to the committed style contract with `fourmolu` 0.19.0.1 (layout and import order only, no behaviour change); `hlint` 3.10 is clean. The gate ran in the aarch64 Ubuntu 24.04 Lima guest on the Apple M1 Max host: `cabal test all --test-show-details=direct` from guest `core/` (6071 of 6071 cases in 1,238 s, the `provider-live` component passing with its live provider run not requested), then focused `CLISpec` (145 cases) and `ContextSpec` (129 cases) with `--test-options='--pattern <spec>'`. The covered files measured `aec99d0a110cca3eccd64be5e54b94252dd65aaefae77a4545ad8f12cf55d215`, identically on the host and in the guest. The same pass found and fixed macOS portability defects in uncovered test and effect sources, recorded under Sprint 23.12; the host's full `cabal test all` also passed.

#### Remaining Work

None.

### Sprint 20.20: Refresh evidence after the installed root config change [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/dhall_generation.md`

#### Objective

Re-run the declared gate against the covered source that changed when the root `project init` began recording the
installed config's project root ([rationale](rationale.md#the-installed-root-config-records-its-project-root)):
`core/hostbootstrap-core/src/HostBootstrap/Command.hs` and `core/hostbootstrap-core/test/CLISpec.hs`.

#### Deliverables

- Record the re-run's host, command, and the new covered-source digest as a `**Gate evidence**` row.

#### Validation

On 2026-12-16 the declared gate was re-run over the covered source the sprint names, `core/hostbootstrap-core/src/HostBootstrap/Command.hs` and `core/hostbootstrap-core/test/CLISpec.hs`, in the state they now hold: the root `project init` recording the installed config's project root, and, in the same two files, the admission change of Sprint 24.110 that lets a fresh `project up` start when a durable reverse-root refusal stands, so that Production root admission accepts only the lease a settled `down` retained, with the `CLISpec` cases that pin it. In the dedicated x86_64 Ubuntu 24.04.5 CPU guest the unfiltered `cabal test all` from `core/` passed all 6323 cases in 5,021.94 seconds of test time with the soft open-file limit at 1,048,576. The focused groups then ran with `--test-options='--pattern <spec>'` and the progress display and the colour switched off: `CLISpec` passed 168 cases in 100.98 seconds, among them the check-code route group (7 cases), which checks mandatory quality dispatch, and the phase-scoped dispatch group (13 cases), which checks phase-authorized full versus exact-case execution through the public entry, and `ContextSpec` passed 130 cases in 3.87 seconds. The documentation gate passed at both roots and the recorded covers digest of every Done phase was re-measured and matched.

#### Remaining Work

None.

### Sprint 20.21: Phase-scoped test dispatch [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Config/Class.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command/Selection.hs`, `core/hostbootstrap-core/src/HostBootstrap/Command.hs`,
`core/hostbootstrap-core/hostbootstrap-core.cabal`, `core/hostbootstrap-core/test/HostBootstrap/Command/Selection.hs`,
`core/hostbootstrap-core/test/CLISpec.hs`, `core/hostbootstrap-core/test/Fixture.hs`,
`core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`, `core/hostbootstrap-core/test/HarnessSpec.hs`,
`core/hostbootstrap-core/test/CompileFailSpec.hs`, `core/hostbootstrap-core/test/SealedExportInventory.hs`,
`core/hostbootstrap-core/test/SpecIndexSpec.hs`, `core/hostbootstrap-core/test/compile-fail/ForgeFullSelectionRecord.hs`,
`core/hostbootstrap-core/test/compile-fail/ImportRunPlanKernel.hs`, `quality/scopes/20.yaml`
**Production modules**: `HostBootstrap.Config.Class`, `HostBootstrap.Command.Selection`, `HostBootstrap.Command` (3; cap 3)
**Sprint budget**: one RunPlan contract (declaration and resolver vocabulary) and one command call-site adoption; at most 360 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: [mutation and gate evidence](../documents/engineering/gate_evidence.md), [code checks](../documents/engineering/code_check_doctrine.md).

#### Objective

Route the inherited selector to exact registered cases. Resolve the phase, expected roster and allowed full selection before acquiring resources.

The resolver imports no harness evidence type: the printed whole-run verdict is the command's own report check, and the supervised whole-attempt confirmation of the [harness phase](phase-19-test-harness-and-run-ownership.md) consumes the same reviewed roster. The demo declares no gate in this sprint, so its aggregate stays refused until the [worked-demo phase](phase-24-worked-demo.md) declares one; its exact case selectors run unchanged.

#### Deliverables

- `test run` gains `--gate GATE-ID` and `--variant VARIANT-ID`; a registered case id still selects exactly that case, so the admitted phase gate and the exact case selectors are both in the public test interpreter.
- `TestCfg` gains the defaulted `projectFullSelections` declaration (`GateId`, `FullSelection`, `mkFullSelection`): per phase gate an independently written roster, prerequisites and cost, default none.
- `HostBootstrap.Command.Selection` resolves a request into an immutable `RunPlan` or a named refusal before any resource is acquired, and prints the expected roster, prerequisites and cost first.
- The whole matrix runs only under a declared gate whose roster equals the compiled registry; stale, narrow, reordered, undeclared and ambient authorizations are refused before a run is allocated.
- A full-run verdict is issued only for a gate plan whose report rows equal the plan, exact selections print a diagnostic line instead, and one exhaustive predicate over the verdicts decides the exit status.
- The fixture project declares gates, its 17 aggregate call sites use them, and thirteen `CLISpec` cases, two compile-fail oracles and the recorded mutants pin the above.

#### Validation

On 2026-12-16 on the linux-cpu development host (x86_64 Ubuntu 24.04, GHC 9.12.4, Cabal 3.16.1.0, `--offline`, `-Werror` with no warning), after the review repairs, from `core/hostbootstrap-core` with the built test executable. The `CLISpec` group "phase-scoped-dispatch" passed 13 of 13 and each case passed alone:

- A diagnostic case dispatches only that case ("a diagnostic case dispatches only that case through the normal harness") and one row only one variant of it ("an exact row dispatches one variant of one case").
- An unauthorized aggregate is denied before any config is read or resource acquired, also through an ambient setting or a wrapper ("an aggregate without a gate is refused before any config is read or resource acquired", "no ambient setting, wrapper or earlier run authorizes an aggregate", "contradictory and undeclared requests are refused with nothing acquired"), and a stale or narrow roster is refused by name ("a stale or narrow roster is refused naming the missing and the unlisted cases").
- An admitted gate prints its roster before acquiring resources and runs every row ("an admitted gate reports its roster before acquiring resources and runs every row").
- A repair sweep cannot issue a full-run verdict ("a repair sweep of exact selections never issues a full-run verdict", "a failing row withholds the full-run verdict and an exact rerun isolates it", "an exact selection of the only case runs the same rows but issues no full-run verdict"). "the verdict never lets a diagnostic plan pass as a full run" also pins the exit decision: the process fails for exactly the verdicts that withhold a pass, including a report whose rows differ from the plan, and "the test command routes through admission and the plan in order" pins that the verdict alone decides it.
- "the resolver admits exactly what the refusal table says" pins the pure resolver, including the reordered roster that no fixture gate declares.

The whole `CLISpec` group passed (164 of 164), as did `ContextSpec` (130 of 130), `CheckCodeSpec` (40 of 40) and, in one process, every case whose path contains `HarnessSpec`, `HandoffSpec`, `AuthoritySpec` (so the build authority group too), `SchemaSpec`, `LifecycleSpec` (so the role and recursive lifecycle groups too), `PortabilitySpec`, `ChainSpec` or `CordonSpec`, together with the specification index and the indexed project-plan foundation, passed 1786 of 1786 cases. The compile-fail group "public compile-fail boundaries" passed 930 of 930, including the oracles that forge a full selection record and import the run-plan kernel. The demo builds against the repaired core without change (`cd demo && cabal build --offline all`, exit 0, no warning).

Recorded mutants, each one exact edit in a scratch copy, rebuilt, the group run and each case run alone, restored byte-identical and rebuilt healthy: test-run-authorizes-aggregate-unconditionally, test-run-ignores-exact-selection, roster-comparison-ignores-missing-cases, selection-verdict-rendered-as-full-run, test-run-reports-roster-after-allocation, test-run-ignores-variant-selection, roster-comparison-ignores-unlisted-cases, gate-with-exact-case-accepted, unknown-variant-selects-nothing, roster-order-ignored and verdict-ignores-row-set were each killed by at least one case, and so was an extra edit that ignores stray report rows. The review repair added two mutants and re-ran one, each in a scratch copy as above. A report whose rows differ exiting successfully (verdict-rows-differ-exits-success) was killed by "the verdict never lets a diagnostic plan pass as a full run" alone. The exit status ignoring the verdict was killed by "an admitted gate reports its roster before acquiring resources and runs every row", "a failing row withholds the full-run verdict and an exact rerun isolates it" and "the test command routes through admission and the plan in order". test-run-reports-roster-after-allocation, re-run because the repair edited the lines beside its guard, was killed by "an admitted gate reports its roster before acquiring resources and runs every row" and "the test command routes through admission and the plan in order".

Not run here: the unfiltered `cabal test all`, whose whole-suite `CoverageManifest` case needs every test family selected, and the focused groups inside a realized host belong to the sprint that refreshes this phase's evidence. No Python source changed.

#### Remaining Work

None.

### Sprint 20.22: Inherited check-code action [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/CLI/CodeCheck.hs`,
`core/hostbootstrap-core/src/HostBootstrap/CLI.hs`, `core/hostbootstrap-core/src/HostBootstrap/Command.hs`,
`core/hostbootstrap-core/test/Fixture.hs`, `core/hostbootstrap-core/test/CLISpec.hs`,
`core/hostbootstrap-core/test/ContextSpec.hs`, `core/hostbootstrap-core/test/CompileFailSpec.hs`,
`core/hostbootstrap-core/test/compile-fail/ImportCheckRouteProducer.hs`, `quality/scopes/20.yaml`
**Production modules**: `HostBootstrap.CLI.CodeCheck`, `HostBootstrap.CLI`, `HostBootstrap.Command` (3; cap 3)
**Sprint budget**: one CheckRoute contract and one command call-site adoption; at most 90 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: [mutation and gate evidence](../documents/engineering/gate_evidence.md), [code checks](../documents/engineering/code_check_doctrine.md).

#### Objective

After normal context and build-secret admission, run common checks before project extensions. Preserve the bare binary scope.

#### Deliverables

- `check-code` interprets a closed `CheckRoute` after context and build-secret admission: a project route runs the common check first at the admitted root, then the project's extension.
- A common violation fails with status 2 and the extension is not run; an extension failure fails with status 3.
- The bare binary keeps its own no-project route and message.
- The route interpreter is the only place the project's checks are dispatched.
- Seven `CLISpec` cases and one `ContextSpec` case, one compile-fail oracle and the recorded mutants pin the route.

#### Validation

On 2026-12-16 on the linux-cpu development host (x86_64 Ubuntu 24.04, GHC 9.12.4, Cabal 3.16.1.0, `--offline`, `-Werror` with no warning), from `core/hostbootstrap-core` with the built test executable. The `CLISpec` group "check-code-route" passed 7 of 7 and each case passed alone, on an owned project fixture whose extension is weakened to succeed and whose common rule is made to fail:

- "check-code runs the project extension after the common check passes" shows the extension running once, after a passing common check, and "a failing common rule fails check-code although the extension passes" shows public check-code failing with status 2 for the failing rule although the extension returns success.
- "valid common checks reach a failing extension" shows valid common checks reaching a failing extension, which fails check-code with status 3, and "a violated common result is final and the extension never runs" shows that when both would fail the status is 2 and the extension is not run.
- "the bare binary keeps its no-project scope" and "check-code dispatches only through the route interpreter" pin the bare route and the single dispatch point.
- "check-code in an image-build container refuses before any check without the build secrets" pins admission before the first check, and the `ContextSpec` case "check-code refuses before any check when the sibling config is absent" pins it for the sibling config.

`CheckCodeSpec` (40 of 40) and `ContextSpec` (130 of 130) passed, as did the same union of related groups as for the previous sprint (1786 of 1786 cases) and the compile-fail group "public compile-fail boundaries" (930 of 930), which includes the oracle that imports the route producer.

Recorded mutants, rebuilt, the group run and each case run alone, restored and rebuilt healthy: check-code-dispatches-extension-only, check-code-checks-cwd-not-admitted-root, check-code-runs-extension-before-common and check-code-swallows-extension-failure were each killed. Four extra edits were killed too: never running the extension, a silent bare route, skipping admission, and running the common check before the container admission.

The in-image success path, the common check at the signed source root and then the extension, has no static case; only its pre-admission refusal does. The next live demo image build observes it. The unfiltered `cabal test all` and the focused groups inside a realized host belong to the sprint that refreshes this phase's evidence. No Python source changed.

#### Remaining Work

None.

### Sprint 20.23: One validated sibling admission seam [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Config/Schema.hs`,
`core/hostbootstrap-core/test/SealedExportInventory.hs`
**Production modules**: `HostBootstrap.Config.Schema` (1; cap 3)
**Sprint budget**: one deletion, no new type; at most 30 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: [code checks](../documents/engineering/code_check_doctrine.md), [core library](../documents/architecture/hostbootstrap_core_library.md).

#### Objective

The lifecycle verbs and `check-code` admit the sibling config through one root-bearing combinator, `withSiblingValidatedProjectConfigRoot`, which binds the command to one verified snapshot and to the canonical root it admitted. The context-only variant of that combinator lost its last consumer when `check-code` began running its common check at the admitted root. An authority-bearing export that nothing calls is a second admission seam that a later change could take without the root, so it leaves the facade and the sealed export pin follows.

#### Deliverables

- `HostBootstrap.Config.Schema` exports one validated sibling admission seam, the root-bearing combinator; the context-only variant is deleted, its definition and its export.
- The sealed export pin for the facade lists the surviving exports, and the core library document and the configuration phase describe the one seam.

#### Validation

On 2026-12-16 on the linux-cpu development host (x86_64 Ubuntu 24.04, GHC 9.12.4, Cabal 3.16.1.0, `--offline`, `-Werror` with no warning), the core library and its test suite rebuilt with the deletion, and `AuthoritySpec` passed in the same process as the groups above, including "every exposed sealed importer and local sealed surface has one exact export pin" with the facade's export list and its pin both without the removed name, "withSiblingValidatedProjectConfigContext". A search of `core/`, `demo/`, `quality/` and `documents/` for that name finds nothing.

#### Remaining Work

None.

### Sprint 20.24: Re-run the declared gate under the one-machine standards [Done]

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

On 2026-12-18 the declared gate ran unchanged on this desktop and its dedicated guest. `cabal test all` from `core/` is the clean guest sweep over the same tree: 6,324 of 6,324 cases passed in 5,726.65 seconds (109 minutes of wall time with the build) in the dedicated x86_64 Ubuntu 24.04.5 CPU guest of this desktop (Linux 6.8.0-151, nested KVM, Incus 6.0.0, Docker 29.1.3, Kind 0.32.0, kubectl 1.36.1, Helm 4.3.1) with the soft open-file limit at 1,048,576 and `HOSTBOOTSTRAP_PROVIDER_LIVE_CONFIRM=incus-direct-host` set, after the same command passed on the desktop itself (Sprint 2.15 and Sprint 13.73). In the guest, the focused `CLISpec` group passed all 168 cases in 156.03 seconds and `ContextSpec` all 130 cases in 5.32 seconds; the public entry's mandatory quality dispatch and its full versus exact-case execution cases are among them. No source covered by this phase was edited during these runs; the Phase 20 covers digest measured 7b4a7be93b1cded15aafe2b34ff242e402024a1ebf500649f6eab540847c3644 after them and again after the closure edits.

#### Remaining Work

None.

### Sprint 20.25: Re-run the declared gate after the strict test reads and the interpreter guard [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: linux-cpu
**Contracts checked**: [development plan standards](development_plan_standards.md), [platform testing](../documents/engineering/testing.md)

#### Objective

The documentation reconciliation phase edits the core test sources it covers: it adds the
interpreter-token guard and replaces every lazy file read in the core and demo test sources with a strict
read. An edit to a covered path expires this phase's recorded gate evidence under § C, and the digest over its
`**Evidence covers**` paths no longer matches. Nothing in this phase's behavior changes. Re-run the phase's declared
gate unchanged on the one machine that closes it, then record the covers digest it measures.

#### Deliverables

- The declared `**Gate**` of this phase, run unchanged, with every command passing on one machine.
- A `**Gate evidence**` row naming that machine and the digest `hostbootstrap-quality digest` measures for this
  phase.

#### Validation

On 2026-12-22 the declared gate ran unchanged in the Linux CPU guest, whose soft open-file limit is the Ubuntu default of 1,024 and was not raised. `cabal test all` from the guest's `core/` passed all 6,344 cases in 3,991.91 seconds, then the focused CLISpec selection passed 168 cases in 152.48 seconds and the focused ContextSpec selection passed 130 cases in 5.43 seconds. Mandatory quality dispatch and phase-authorized full versus exact-case execution through the public entry ran inside those suites. On the desktop the same suite passed 6,343 of 6,344 in 4,148.69 seconds, the one failure being a documentation citation corrected and re-run alone. The covers digest measured before and after the runs was unchanged.

#### Remaining Work

None.


## Recorded runs

These dated rows cover the commands and inputs recorded at the time. The current gate additionally
requires the open qualifications above.

**Gate evidence**: 2026-12-16 ; matt-caledon-desktop (native x86_64 Ubuntu 24.04.5 LTS, Linux 7.0.0-44-generic) and a dedicated x86_64 Ubuntu 24.04.5 CPU guest with Linux 6.8.0-151, nested KVM, Incus 6.0.0 and QEMU 8.2.2, GHC 9.12.4 and Cabal 3.16.1.0, Docker 29.1.3, Kind 0.32.0, Kubernetes and kubectl 1.36.1 and Helm 4.3.1 ; `cabal test all --test-show-details=direct` from guest `core/` with the soft open-file limit at 1,048,576 (6323 of 6323 cases in 5,021.94 s), then focused `CLISpec` (168 cases) and `ContextSpec` (130 cases) with `--test-options='--pattern <spec>'` ; pass ; covers 89f7f6fc5df39afe34e54756a09c90bd5897e0b484d8baeed15f1972e152910f
**Gate evidence**: 2026-12-11 ; Apple M1 Max macOS host (Darwin 27.2) running a dedicated aarch64 Ubuntu 24.04 Lima VZ guest with Linux 6.8.0-117-generic, GHC 9.12.4 and Cabal 3.16.1.0, Docker 29.1.3 and Kind 0.33.0 ; `cabal test all --test-show-details=direct` from guest `core/` (6071 of 6071 cases in 1,238 s, the `provider-live` component passing with its live provider run not requested), then focused `CLISpec` (145 cases) and `ContextSpec` (129 cases) with `--test-options='--pattern <spec>'` ; pass ; covers aec99d0a110cca3eccd64be5e54b94252dd65aaefae77a4545ad8f12cf55d215

## Remaining Work

None.

## Documentation Requirements

**Architecture contracts:**
- `documents/architecture/hostbootstrap_core_library.md` — the surfaced `test` and `context` grammar.
- `documents/architecture/binary_context_config.md` — read-only introspection, the Production codec it
  decodes with, and its role-wire refusal.
- `documents/architecture/harness_workflow.md` — the `test` surface's root gate.

**Engineering contracts:**
- `documents/engineering/testing.md` — the operator-facing test surface.
- `documents/engineering/code_check_doctrine.md` — the mandatory common check before the project extension.

**Cross-references to verify:**
- `development_plan_standards.md` § Z names this phase as the owner of the test/context grammar.
