# Phase 2 — Haskell core scaffolding

**Status**: Done
**Depends on**: Phase 1 (Python pre-binary floor)
**Substrates**: none (static)
**Gate**: `cabal build all` and `cabal test all` from `core/`, on the gate host
that runs it — § C forbids a baseline phase owing evidence from a family it does not declare, and
cross-family confirmation belongs to the
[host-portability acceptance phase](phase-29-host-portability-acceptance.md)
**Gate kind**: self-verifying
**Gate evidence**: 2026-10-26 ; `DESKTOP-R6BTBVS`, native x86_64 Windows 11 10.0.26300.9457, GHC 9.12.4, Cabal 3.16.1.0 ; `cabal build all && cabal test all --test-options=--hide-successes` from `core/` ; pass ; covers in-gate
**Gate evidence**: 2026-12-07 ; dedicated x86_64 Ubuntu 24.04.5 CPU guest, Linux 6.8.0-151, nested KVM, GHC 9.12.4, Cabal 3.16.1.0 ; `cabal build all && cabal test all --test-options=--hide-successes` from `core/` (5,972 of 5,972 cases, 2,273 s) ; pass ; covers in-gate

> **Purpose**: Establish the `hostbootstrap-core` package, its pinned compiler, and the generic CLI
> entrypoint every consuming project binary is built from.

## Phase Objective

Extend the governance workspace into the project library: one Cabal package, one pinned GHC, one
warm-store-compatible optimisation level, and one entrypoint a project binary calls to inherit the fixed
command tree. Nothing here knows about hosts, providers, or lifecycles — it is the shell the rest is built
inside.

The suite that gates that shell is part of it. § N builds the binary host-native on every substrate, so
this phase also owns the harness foundation that lets the host static gate run host-native on every
supported outer host realization (§ JJ): the fixture-path constructor, the separator-neutral
repo-relative path helper, the suite driver's locale, the coverage manifest that makes an unrun case say
so, and the absence guards that keep a host-specific shape out of a host-portable suite.

The first project Haskell sources establish the committed source style (§ R). Each phase applies that
contract to the declarations and fixtures it contributes. The style tools can check those files directly
on the gate host with the repository configuration. The image publisher and consumers later apply the
same contract to their own inputs.

It owns § NN's evidence contract in the same way it owns § JJ's rules — as the shared foundation, plus
the guards for the shapes that are the harness's own. A guard against a shape in *production* is shipped
by the phase whose work removes that shape (§ I), because a guard is an assertion that something a phase
built is gone, and only that phase can make it gone.

## Sprints

### Sprint 2.1: The Cabal package and compiler pin [Done]

**Status**: Done
**Implementation**: `core/cabal.project`, `core/hostbootstrap-core/hostbootstrap-core.cabal`,
`core/hie.yaml`
**Substrates**: none
**Docs to update**: `documents/engineering/cabal_layout.md`

#### Objective

One self-contained Haskell workspace with a pinned toolchain.

#### Deliverables

- `core/cabal.project` names the single package and pins `with-compiler: ghc-9.12.4`.
- `optimization: 2` establishes the core workspace's optimization policy. A future warm store can
  reuse compatible artifacts under Cabal's normal matching rules.
- The package declares the main library, executable (`hostbootstrap`), and `hostbootstrap-core-test`
  runner. Later phases add modules, private components, and opt-in live suites when they introduce
  their subjects. `documents/engineering/cabal_layout.md` inventories the complete checkout.
- Every component that imports `crypton` carries the shared `crypton <1.1` compatibility ceiling. The
  project currently targets the 1.0 API; an unconstrained current-index solve otherwise selects the
  source-incompatible 1.1 series and makes a clean host build depend on stale store contents.
- The warning policy lives in the package's own `common warnings` stanza (Sprint 2.6), so every
  component of the package inherits it and no component opts out.
- The same `cabal.project` is used host-native and inside the derived container; there is no
  container-only project file and no base-owned freeze import.

#### Validation

`cabal build all` and `cabal test all` from `core/`; the package's `common warnings` stanza carries
`-Werror`, so the plain commands hold the warning policy (Sprint 2.6).

#### Remaining Work

None. Revalidated 2026-08-23 against the current Hackage index from an empty build tree: Cabal selected
`crypton-1.0.6` through the explicit shared ceiling and compiled the core library and demo executable.

### Sprint 2.2: The generic CLI entrypoint [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/CLI.hs`,
`core/hostbootstrap-core/app/Main.hs`, `core/hostbootstrap-core/test/CLISpec.hs`
**Substrates**: none
**Docs to update**: `documents/architecture/hostbootstrap_core_library.md`

#### Objective

Give a project binary one function to call, and give the bare library binary its own. How the bare init
builder reports an assembly refusal belongs to the configuration-initialization contract of the
[Dhall configuration and project-model phase](phase-7-dhall-configuration-and-project-model.md), and the
case that pins the five-verb command surface to the [service-runtime phase](phase-22-service-runtime.md),
where the last verb exists.

#### Deliverables

- `runHostBootstrapCLI` is the entrypoint a consuming project binary calls; it supplies the fixed command
  tree and dispatches into the project's own extension streams.
- `runBareHostBootstrapCLI` is the separate entrypoint for `hostbootstrap-core`'s own executable, which
  carries no installed project config family.
- The two are distinct functions rather than one function with a mode flag, so a bare invocation cannot
  present itself as a project.
- Argument parsing is `optparse`-based and the command tree is closed at this layer.

#### Validation

`CLISpec` covers dispatch for each verb and the bare-versus-project entrypoint distinction.

#### Remaining Work

None.

### Sprint 2.3: Host-portable test harness foundation [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/test/Spec.hs`,
`core/hostbootstrap-core/test/SourceGuard.hs`, `core/hostbootstrap-core/test/PlatformPath.hs`,
`core/hostbootstrap-core/test/PortabilitySpec.hs`,
`core/hostbootstrap-core/hostbootstrap-core.cabal` (test `other-modules` only)
**Substrates**: none
**Docs to update**: `documents/engineering/testing.md`, `documents/languages/haskell.md`

#### Objective

Give every suite one way to say "absolute on this host", "this repo-relative module", and "these source
bytes", so the host static gate proves the same contracts on every supported outer host realization.
The work is test-harness only: no production module, no named production type, and no command call site.

#### Deliverables

- The suite driver fixes the locale encoding before the runner starts, so a spec that reads a source
  file or captured command output decodes the same text regardless of the host's active code page.
- It fixes the process's file-creation mask in the same place and for the same reason. A fixture that
  writes a file inherits the launching shell's umask, so on a host whose umask is `0002` every fixture
  file is group-writable and a subject that refuses a group-writable input fails there while passing on a
  host whose umask is `0022`. Normalizing the mask to `0022` before any fixture runs makes what a fixture
  writes the same on every gate host, so the assertion stays a property of the code under test rather
  than of the shell that launched the gate (§ JJ). The definition is total on Windows, which has no mask
  to normalize.
- A frozen source digest is computed from the file's own bytes rather than from a locale-decoded read, so
  it is a property of the file and not of the gate host's code page or newline translation (§ JJ), and a
  governed golden containing non-ASCII text compares equal on every host.
- `SourceGuard` exposes one separator-neutral repo-relative path helper, so an import allow-list,
  importer set, or module-ownership list compares canonical forward-slash paths.
- `PlatformPath` exposes one total constructor for an absolute **host** fixture path: no argument,
  including one whose first segment names a drive (`D:/x`), yields a path the host calls relative. A guest
  path is a path on a different machine and stays POSIX, matching the invocation split § K already draws.
- The suite driver refuses a re-entrant probe argument vector it does not recognize: an argv whose head
  begins with `--hostbootstrap-` and matches no probe branch exits with a distinctive status rather than
  falling through to the full-suite branch, so a renamed or wrong-arity probe flag cannot satisfy a parent
  that judges the probe only by the absence of an effect.
- A compile-fail fixture over a hidden module carries one host-independent expectation rather than one per
  host, because the module it names is built on every gate host and is unreachable from a public importer
  for the same reason everywhere. The matcher that requires each expected phrase to match inside a single
  diagnostic block is Sprint 5.10's, in the
  [installed-identity and authority-kernels phase](phase-5-installed-identity-and-authority-kernels.md).
- `PortabilitySpec` carries the absence guards that keep each shape from returning: no spec derives a
  frozen digest from a locale-decoded read, in any spelling (application, `.` composition, or `$`); the
  driver applies the locale fix as the first statement of `main`, before any file read or `defaultMain`;
  a separator rewrite lives only in the two harness modules that own one — `SourceGuard` for
  repo-relative names and `PlatformPath` for the host-path-to-POSIX-descriptor rendering; `SourceGuard` is
  the only module that turns a source path into a comparable name; and no host tool-path fixture reaches
  the total `AbsExe` constructor as a POSIX-absolute literal. Each case's failure message names its
  [rationale.md](rationale.md) § Gates and validation entry by heading.

#### Validation

`core/hostbootstrap-core/test/PortabilitySpec.hs` contains these cases:

- "the suite driver fixes the locale encoding before the runner starts" checks token order before
  argument reads, source reads, and `defaultMain` in `Spec.hs`.
- "no frozen digest is derived from a locale-decoded read" checks the test-source corpus;
  "digest detection covers application, composition, and dollar application" and
  "digest detection leaves byte digests and unrelated encodings alone" exercise positive and negative
  scanner inputs. The frozen `HandoffSpec` measurements read bytes directly.
- "a separator rewrite lives only in SourceGuard and PlatformPath",
  "separator detection covers literals, splitDirectories, and POSIX imports", and
  "a quoted separator helper name is not an identifier" cover the separator guard and its lexical scope.
  "only the harness helper turns a source path into a comparable name" checks source-path ownership.
- "no host tool fixture bypasses the fixture-path constructor" checks host fixture admission;
  "hostFixturePath is absolute for a drive-letter segment" covers drive-qualified, drive-relative,
  rooted, and backslash spellings.
- "an unrecognized probe flag is refused" re-invokes the suite and checks exit status 97, empty stdout,
  and the distinctive stderr diagnostic.
- "each portability guard names an existing rationale heading" resolves every guard's explanation.

`core/hostbootstrap-core/test/AuthoritySpec.hs`'s "run liveness is close-on-exec and cannot be retained
by a provider child" checks that the child still has no exit status while the parent reacquires.
On 2026-10-26, the focused `PortabilitySpec` selection passes 25/25 on native Windows with GHC 9.12.4
and Cabal 3.16.1.0. This is focused static evidence, not a completed host static gate or another
gate host's acceptance.

On 2026-10-26, `DESKTOP-R6BTBVS`, native x86_64 Windows 11 10.0.26300.9457, GHC 9.12.4,
Cabal 3.16.1.0, passed the complete declared phase gate: plain `cabal build all`, then
`cabal test all --test-options=--hide-successes` from `core/`, with all 2,570 cases passing in
406.22 seconds. The display option hides successful case lines and retains the full suite.
The complete host static gate also passes: the `demo/` build and test commands pass, including
164 consumer cases (5.90 seconds) and the included 2,570 core cases (402.11 seconds);
`poetry run python -m hostbootstrap.check_code` passes; and
`poetry run python -m hostbootstrap.test_all` passes 376 cases at 100% line and branch coverage.
The Cabal command consoles use `chcp 65001` and restore their original code page.

The final manifest observes all 61 conditional callbacks: 31 row completions and 30 refusal
completions across its 17 declared families. Every family matches its own expected pair. The
provider-live component is compiled and reports its declared unrequested-lane `Unsupported`;
this static gate establishes no live provider acceptance.

#### Remaining Work

None.

### Sprint 2.4: The fifth rule and the coverage manifest [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/test/CoverageManifest.hs`,
`core/hostbootstrap-core/test/PortabilitySpec.hs`, `core/hostbootstrap-core/test/Spec.hs`,
`core/hostbootstrap-core/test/WslGlobalWallHostSpec.hs`,
`core/hostbootstrap-core/test/WslGlobalWallWindowsSpec.hs`,
`core/hostbootstrap-core/test/CompileFailSpec.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Wsl2/GlobalWall/Host.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Handoff/Process.hs`,
`core/hostbootstrap-core/hostbootstrap-core.cabal`
**Substrates**: none
**Docs to update**: `documents/engineering/testing.md`, `documents/languages/haskell.md`

#### Objective

Give the harness § JJ's fifth rule, so a case whose subject this gate host cannot hold says so instead of
disappearing, and give the gate the two § NN absence guards whose shapes are the harness's own.

#### Deliverables

- A case whose subject is unavailable on this gate host asserts the refusal its row declares rather than
  disappearing. A conditional changes an expectation; it does not remove a case. Both host-wall platform
  rows carry one `rowCase` that runs the body where the row holds and asserts the row's total refusal
  where it does not, and the Windows row's first case asserts that the row's own declaration agrees with
  the gate host it is running on.
- `CoverageManifest` declares, per family, the family's size on **every** gate host, how many of those
  cases drive the platform row, and why the row is conditional. The driver assembles the manifest from
  the same list the runner is given, so what it counts is what runs. Each row's report is observed, not
  declared: every conditional case reaches its row-or-refusal branch through one recording combinator,
  and a final manifest case compares the observed number of row-branch and refusal-branch completions per
  family against `familyRowCases` and `familyRowHolds`, so a case that bypasses recording, never runs,
  throws, or completes the wrong branch fails the gate. A successful callback's completion cannot prove
  the callback contains its intended assertion; the row-specific refusal assertions remain part of each
  case's reviewed contract.
- Platform rows are compiled on every host and answer a total refusal where they cannot apply. The POSIX
  ownership row declares `HostBootstrap.Ownership.Posix.posixOwnershipSupported`, and the WSL global-wall
  host families read `HostBootstrap.Ownership.Row.hostOwnershipSupported`; the global-wall modules are
  `HostBootstrap.Wsl2.GlobalWall.Host`, `.Windows`, and `.ConfigBytes`. `HostBootstrap.Handoff.Process`
  is compiled everywhere and ends its child through `HostBootstrap.Effect.ChildGroup`, which carries no
  total non-POSIX refusal: on POSIX it signals the child's process group, and its Windows row is
  `terminateProcess` of the single launched child, which ends that child and not processes it launched. The package
  description carries no `os()`-, `arch()`-, or `flag()`-conditional module or `buildable` field (only
  `build-depends` binds `unix` or `Win32` per host), and the live-provider suite is compiled on every host
  and decides at runtime through `requirePlatformAndConfirmation` whether its subject is available.
- The process owner's compile-fail fixture carries one expectation rather than one per host. The suite
  driver carries no platform `#if` that removes a case; its only conditionals are the
  `System.Posix.Files` import and the `fixFileCreationMask` definition (Sprint 2.3).
- `PortabilitySpec` gains the two absence guards for the harness's own shapes, each naming its
  [rationale.md](rationale.md) § Gates and validation entry: no `os()`, `arch()`, or `flag()` condition —
  in an `if` or an `elif`, under any field-name case — decides which modules the package builds or whether
  a component is buildable, and no spec binds `PATH` — not the suite process's own through `setEnv` or
  `unsetEnv`, and not a child's through a `"PATH"` or `"Path"` string token in an environment-binding
  position (the first element of a binding tuple, or an `env = Just` list) — outside an explicit allow-list.
  The allow-list holds exactly `RecursiveLifecycleSpec.recursiveFixtureEnvironment`, whose `fixture-tools`
  stand-ins are the process-transport fixture the recursive-lifecycle phase records as not being evidence
  of a provider crossing (§ NN), and each entry carries that rationale.
- The work is test-harness and package-description only; it introduces no new production module, no new
  named production type, and no command call site.

#### Validation

`core/hostbootstrap-core/test/CoverageManifest.hs` contains:

- The structural per-family inventory checks over the same suite list supplied to the runner.
- "branch comparisons reject missing, opposite, and excess completions", which applies the count
  comparison to valid counts and each invalid shape for both possible declarations.
- "only callbacks returning successfully record their selected branch", which observes both successful
  branches and proves a throwing callback contributes no completion.
- "every conditional family ran the branch its row declares", sequenced after the other groups with
  tasty `after AllFinish`, which reports and checks each family's actual successful row/refusal counts.
  `ConditionalCase` supplies the shared recording path, and `Spec.hs` resets it before the suite.

Those counts detect absent recording or execution, opposite or excess completions, and thrown
callbacks. They establish that the selected callback returned successfully. The `IO ()` callback API
cannot establish that an arbitrary callback contains a meaningful assertion: replacing its assertions
with `pure ()` still records completion. The retained refusal bodies call the real row and match its
refusal; their assertions remain subject to review and behavioral coverage.

`core/hostbootstrap-core/test/PortabilitySpec.hs` contains
"no host condition decides which modules the package builds" and
"host condition fields include elif, flags, and mixed field case" for conditional-build scanning.
"no spec binds PATH outside the allow-list" checks the live binding corpus and its single non-stale
exception; "PATH binding detection distinguishes writes and tuple bindings from lookup" proves the
scanner's positive and negative cases. The focused native-Windows 25/25 result is recorded in Sprint
2.3; observed completion counts are established by the complete suite.

The complete declared phase gate and host static gate passed on 2026-10-26; Sprint 2.3 records
the commands, gate host, case totals, and observed conditional completions.

#### Remaining Work

None.

### Sprint 2.5: The fifth rule reaches conditional ownership transactions [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/test/CoverageManifest.hs`,
`core/hostbootstrap-core/test/ClusterBackendSpec.hs`,
`core/hostbootstrap-core/test/ProviderAliasSpec.hs`
**Substrates**: none
**Docs to update**: `documents/engineering/testing.md`

#### Objective

A family whose subject is an ownership transaction rather than a platform row is counted on every gate
host, and a family whose subject holds everywhere is counted like any other.

#### Objective boundary

Sprint 2.4 gives the harness the rule and applies it to the platform rows. The families here are
conditional on what a transaction needs rather than on a row. This sprint owns only whether their cases
exist on a host that cannot run them; the transactions belong to the phases that own them. A manifest row
is temporary by construction: a family leaves the manifest when its subject stops being host-conditional.
The [cluster-lifecycle, budgets, and cordoning phase](phase-16-cluster-lifecycle-and-cordoning.md) owns
the cluster transaction and the [worked-demo phase](phase-24-worked-demo.md) the guest alias transaction.

#### Deliverables

- `ProviderAliasSpec`'s family "the shipped guest alias ownership row" (5 cases) carries no case-removing
  `#ifdef`. Each case exists on every gate host and takes its expectation from `kernelCase`: the shipped
  symbolic-link transaction runs where `localGuestAliasSupported` holds, and the row's
  `ShippedRefused (OwnershipUnsupported _)` answer to the same transaction is asserted where it does not.
- The alias refusal is asked through the production route: the case drives `runShippedOwnership
  ownershipRowForHost` with the alias's own transaction, and a source case asserts the alias adapter uses
  `ShipTakeSymbolicLink` and carries no legacy guest alias driver or guest tool probe.
- `ClusterBackendSpec`'s family holds on every gate host: the cluster's transaction is the protected
  store's exclusive entry and its effects are described commands, so the family carries no manifest row
  and is counted like any other. A source case asserts the hidden backend component retains capability
  data and no injected executor.
- `CoverageManifest` declares the alias family, so the gate output names it, names its size, and says which
  branch this host took. A case that vanished is a failed count rather than a smaller total.
- The manifest's admission criterion is "a subject a gate host may not have", which covers a platform row
  and an ownership transaction alike.

#### Validation

The manifest is proved by the gate itself: the alias family's declared size is part of the run, so a suite
that stopped running one of its cases fails on the count. The refusal body is non-vacuous because it runs
the production ownership transaction and matches the exact `OwnershipUnsupported` refusal.

Dated 2026-08-20 validation evidence (x86_64-windows, GHC 9.12.4, Cabal 3.16.1.0): canonical
`cabal test all --ghc-options=-Werror` from `core/` passed 2,227/2,227 in 310.17 seconds; the
same host passed `poetry run python -m hostbootstrap.check_code` and
`poetry run python -m hostbootstrap.test_all` at 231. The family shape above is evidenced by a
`cabal test all` from `core/` whose `CoverageManifest` line reads "ProviderAliasSpec / the shipped guest
alias ownership row: 5 cases" and which carries no cluster row.

#### Remaining Work

None.

### Sprint 2.6: The build description carries the warnings the gate asserts [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/hostbootstrap-core.cabal`, `core/hostbootstrap-core/test/PortabilitySpec.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/engineering/cabal_layout.md`, `documents/engineering/code_check_doctrine.md`

#### Objective

The warning policy is a property of the build description. The [worked demo](phase-24-worked-demo.md)
applies the same rule to its own package. A plain `cabal build` refuses exactly what the gate refuses, so a warning
cannot land and sit until whoever runs the gate next happens to remember the flag — and
`-Wpartial-fields` is in the policy because a record selector on a multi-constructor type throws at the
call site rather than failing to compile.

#### Deliverables

- The `common warnings` stanza of the core package carries `-Werror`, so the build description asserts the policy every gate asserts, and every component imports that stanza.
- `-Wpartial-fields` joins it, and the library, bare executable, and its declared test components compile clean under it.
- The gate command in every document reduces to `cabal test all` with no remembered flag, and § JJ's spelling is the one that survives.
- No module of a core suite or library carries an `OPTIONS_GHC` (or legacy `OPTIONS`) suppression pragma, in any spelling GHC accepts.
- `PortabilitySpec` holds the policy as absence guards: the stanza's `ghc-options` carry `-Werror` and `-Wpartial-fields` as whole flags; every `library`, `executable`, and `test-suite` stanza carries `import: warnings`; no component `ghc-options` line carries `-Wwarn`, `-Wno-error`, or a `-Wno-` form of a policy flag; and no module under `src`, `app`, `internal`, `test` (excluding `test/compile-fail`), or `provider-live` opts out through a pragma.

#### Validation

`core/hostbootstrap-core/test/PortabilitySpec.hs` contains:

- "the build description carries the warning policy the gate asserts", checking whole required tokens
  in the core package's shared warning stanza.
- "every component imports the warning stanza and none overrides it", checking every component and
  its own option fields.
- "no module suppresses a warning the policy asserts", reading every effective component source root
  in the core package, including its test modules and excluding compile-fail inputs.
- "warning pragma detection handles both accepted pragma names", covering case variants of
  `OPTIONS_GHC` and legacy `OPTIONS` while exempting string content.
- "warning overrides are matched as whole policy flags", covering weakening flags without treating a
  stricter unrelated flag as a weakening.

Plain `cabal build all` and `cabal test all` use the policy from package metadata; no remembered
warning flag is needed. The focused native-Windows 25/25 `PortabilitySpec` result is recorded in Sprint
2.3. Full build and suite evidence is recorded against the complete phase gate.

The complete declared phase gate and host static gate passed on 2026-10-26; Sprint 2.3 records
the commands, gate host, case totals, and observed conditional completions.

`PortabilitySpec` runs every package case through `forCorePackage`, which reads the core package's root and
Cabal description and no other. The cases above, "every component declares exactly the module files under its
source directories", "no test source removes a case under a CPP conditional", and "only SourceGuard walks a
source tree" therefore hold warnings, component ownership, and source shape with no consumer checkout.

#### Remaining Work

None.

### Sprint 2.7: One source-introspection toolkit for the suites [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/test/SourceGuard.hs`, `core/hostbootstrap-core/test/SpecIndexSpec.hs`, `core/hostbootstrap-core/test/CordonSpec.hs`,
`core/hostbootstrap-core/test/PortabilitySpec.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/engineering/testing.md`

#### Objective

`SourceGuard.hs` is the one toolkit a source guard reads this repository's own sources through, and it
owns both halves of that job: the lexical reader that turns a module into tokens, imports, and exports,
and the structural reader that locates the package, walks its source tree, and reads one field out of
its description. A guard is an assertion about a set of modules, so one reader is what makes two guards
over the same field enumerate the same set. Each later phase routes its own suites' walkers through this
toolkit, and the one-sided module-enumeration case in `SpecIndexSpec`, a later phase's suite, is deleted by
that suite's owner, the [recursive-lifecycle-command phase](phase-17-recursive-lifecycle-command.md).

#### Deliverables

- The Cabal-stanza reader (for every component stanza, not only the main library), the `exposed-modules`/`other-modules` field reader, the source-tree walker, the package-root bracket, and the significant-line counter live once in `SourceGuard`, beside the token reader, and this phase's own suite, `PortabilitySpec`, walks a source tree, locates the package root, and reads a stanza only through it.
- One `exposed-modules` parser serves every guard, and it reads both layouts Cabal permits — a value beginning on the field's own line and a value continuing on indented lines — under any field-name case.
- `CordonSpec` reads imports and the exposure field through the shared toolkit, and keeps only its own typed refusals.
- A guard over test sources enumerates every `hs-source-dirs` of both test-suite stanzas (`test`, recursively, excluding `test/compile-fail`, and `provider-live`) through the shared walker.
- `PortabilitySpec` checks the enumeration without a frozen number and in both directions: every module a component's `exposed-modules`/`other-modules` fields name has a file under one of that component's `hs-source-dirs`, and every module file under any component's `hs-source-dirs` is named, by exact module-name equality, by a component whose `hs-source-dirs` contain it. A reader that under-reads a field reports the difference as a named set.

#### Validation

`core/hostbootstrap-core/test/PortabilitySpec.hs` contains:

- "every component declares exactly the module files under its source directories", resolving each
  declared module and `main-is` file under its component's effective roots and requiring every
  enumerated source to have an owning component.
- "the shared stanza reader accepts inline, continued, and common source fields", covering imported
  source roots, field-name case, inline and continued values, and comma-separated module lists.
- "module enumeration distinguishes a module from its nested module", proving an `M.Internal`
  declaration cannot satisfy the ownership check for `M`.

`SourceGuard.componentStanzas`, `fieldValues`, `fieldModules`, and `listComponentSources` supply that
inventory; `listTestSources` and `forEachTestSourceBut` cover all test-suite roots recursively while
excluding compile-fail inputs. `PortabilitySpec` uses the shared walkers, `CordonSpec` consumes shared
import and exposure readers, and `SpecIndexSpec` delegates its component inventory to the toolkit.
The focused native-Windows 25/25 `PortabilitySpec` result is recorded in Sprint 2.3. The complete suite
checks the source guards that consume these helpers.

The complete declared phase gate and host static gate passed on 2026-10-26; Sprint 2.3 records
the commands, gate host, case totals, and observed conditional completions.

#### Remaining Work

None.

### Sprint 2.8: Module contracts state what the code does [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/test/CoverageManifest.hs`,
`core/hostbootstrap-core/test/Expect.hs`, `core/hostbootstrap-core/hostbootstrap-core.cabal`
**Substrates**: none
**Docs to update**: `documents/engineering/testing.md`

#### Objective

Every harness comment and package-description comment this phase's sprints introduced states what the
code does, and the shared test helpers carry no export nobody calls. The `HostBootstrap.Handoff.Process`
module header belongs to the module's owner, the
[recursive-lifecycle-command phase](phase-17-recursive-lifecycle-command.md).

#### Deliverables

- The `CoverageManifest` comment that justifies the alias row describes the shipped symbolic-link ownership
  transaction and the POSIX symbolic-link and no-replace hard-link primitives it needs, matching the row's
  reason string.
- The `hostbootstrap-core.cabal` comment above `library lifecycle-transaction-internal` names the
  comparison it draws: `colima-backend-internal`'s private
  `HostBootstrap.Ensure.Colima.Backend.Resolver.Testing`.
- `Expect` exports only helpers with callers and carries each Haddock once.

#### Validation

Source review compares `CoverageManifest.hs`'s alias-row explanation with
`ProviderAliasSpec.kernelCase` and the shipped ownership transaction: the described requirements are
POSIX symbolic links and no-replace hard links. The Cabal comparison names the private
`HostBootstrap.Ensure.Colima.Backend.Resolver.Testing` module. `Expect.hs` exports only
`expectRight`, `expectRightLabelled`, `expectOwned`, and `expectOccupied`, each with callers, and
carries the `expectRight` Haddock once.

The core test build checks the remaining helper signatures through their consumers, including
`OwnershipPosixSpec` and `OwnershipWindowsSpec`; the complete host static gate validates the assembled
tree. No automated case proves that a prose comment accurately describes its subject: the named source
comparison is the review evidence for that part.

The complete declared phase gate and host static gate passed on 2026-10-26; Sprint 2.3 records
the commands, gate host, case totals, and observed conditional completions.

#### Remaining Work

None.

### Sprint 2.9: The committed Haskell source style [Done]

**Status**: Done
**Implementation**: `fourmolu.yaml`, `.hlint.yaml`, `core/hostbootstrap-core/app/Main.hs`
**Substrates**: none
**Docs to update**: `documents/engineering/code_check_doctrine.md`, `documents/languages/haskell.md`

#### Objective

Give the first Haskell package an explicit style contract that applies as sources are authored.

#### Deliverables

- The repository root carries the formatter options and the justified lint hint policy.
- From the repository root, Fourmolu reads the committed options for formatter-readable Haskell paths.
  HLint reads the committed policy for library and app sources. Each owning phase checks its sources
  and names any module whose CPP prevents parsing.
- Tool versions are recorded as evidence. A project can run both tools against its own files before
  any container is built or published.

#### Validation

Run Fourmolu and HLint on the core app entrypoint from the repository root to prove that the tools
read the committed configuration on project sources. The package gate remains the Cabal build and
suite declared above.

On 2026-12-06 on native arm64 macOS, Fourmolu 0.19.0.1 loaded the repository configuration and
accepted `core/hostbootstrap-core/app/Main.hs`. HLint 3.10 checked the same file and reported no hints.

#### Remaining Work

None.

## Remaining Work

None.

## Documentation Requirements

**Architecture docs to create/update:**
- `documents/architecture/hostbootstrap_core_library.md` — the library's surfaced command tree and the two
  entrypoints.

**Engineering docs to create/update:**
- `documents/engineering/code_check_doctrine.md` — the committed Haskell source style and its scope.
- `documents/engineering/cabal_layout.md` — the workspace layout, compiler pin, and optimisation level.
- `documents/engineering/testing.md` — the gate kinds and the harness portability rules.

**Language docs to create/update:**
- `documents/languages/haskell.md` — the host-portability idioms a suite uses.

**Cross-references to add:**
- root `README.md` names the repository layout and the hosts the fast suites run on.
- `CLAUDE.md` and `AGENTS.md` name the `core/`-rooted build and test commands.
