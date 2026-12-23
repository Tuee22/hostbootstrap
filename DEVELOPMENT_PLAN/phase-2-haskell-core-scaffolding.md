# Phase 2 — Haskell core scaffolding

**Status**: Done
**Depends on**: Phase 1 (Python pre-binary floor)
**Substrates**: none (static)
**Gate**: `cabal build all` and `cabal test all` from `core/`, on the gate host
that runs it. From `quality/`, run `cabal test --offline core-prefix-controls --test-show-details=direct`
to build and test the isolated core foundation and qualify its command dispatch case. Also run
`cabal build --offline -fsource-analysis --enable-tests all` and
`cabal test --offline -fsource-analysis source-inventory-controls source-parser-controls --test-show-details=direct`.
Run `cabal run -v0 --offline hostbootstrap-source-quality -- inventory --root .. --package quality/hostbootstrap-quality.cabal --components quality/scopes/quality-components.txt --flag +governance-controls --flag +strict-warnings --flag +source-analysis` and
`cabal run -v0 --offline hostbootstrap-source-quality -- inventory --root .. --package core/hostbootstrap-core/hostbootstrap-core.cabal --components quality/scopes/core-components.txt`.
Feed the merged census to `cabal run -v0 --offline hostbootstrap-source-quality -- verify --root ..` and
verify a fresh copy of the audited files with the copy as the root. Run the qualified READ001–READ010 checker using
`cabal run -v0 --offline -fsource-analysis hostbootstrap-readability -- --root .. --package quality/hostbootstrap-quality.cabal --catalog quality/policy/readability.json --flag +governance-controls --flag +strict-warnings --flag +source-analysis --json` and
`cabal run -v0 --offline -fsource-analysis hostbootstrap-readability -- --root .. --package core/hostbootstrap-core/hostbootstrap-core.cabal --sources quality/scopes/core-readability.txt --catalog quality/policy/readability.json --json`
from `quality/`. Cross-family confirmation belongs to the three acceptance phases (§ II), each on its own
machine: the [Apple Silicon acceptance phase](phase-26-apple-silicon-substrate.md), the
[NVIDIA acceptance phase](phase-27-nvidia-gpu-substrate.md), and the
[Windows and WSL2 acceptance phase](phase-28-windows-and-wsl2-substrate.md).
**Gate kind**: deferred
**Gate evidence**: 2026-12-23 ; matt-caledon-desktop, native x86_64 Ubuntu 24.04.5 LTS, Linux 7.0.0-44-generic, GHC 9.12.4, Cabal 3.16.1.0 ; `cabal build all` and `cabal test all --test-show-details=direct --test-options=--hide-successes --test-options=--color=never` from `core/` and `cabal build --offline -fsource-analysis --enable-tests all` and `cabal test --offline -fsource-analysis source-inventory-controls source-parser-controls --test-show-details=direct` and `cabal test --offline core-prefix-controls --test-show-details=direct` and `cabal run -v0 --offline hostbootstrap-source-quality -- inventory --root .. --package quality/hostbootstrap-quality.cabal --components quality/scopes/quality-components.txt --flag +governance-controls --flag +strict-warnings --flag +source-analysis` and `cabal run -v0 --offline hostbootstrap-source-quality -- inventory --root .. --package core/hostbootstrap-core/hostbootstrap-core.cabal --components quality/scopes/core-components.txt` and `cabal run -v0 --offline hostbootstrap-source-quality -- verify --root ..` and `cabal run -v0 --offline -fsource-analysis hostbootstrap-readability -- --root .. --package quality/hostbootstrap-quality.cabal --catalog quality/policy/readability.json --flag +governance-controls --flag +strict-warnings --flag +source-analysis --json` and `cabal run -v0 --offline -fsource-analysis hostbootstrap-readability -- --root .. --package core/hostbootstrap-core/hostbootstrap-core.cabal --sources quality/scopes/core-readability.txt --catalog quality/policy/readability.json --json` from `quality/` ; pass ; covers 840b4ad545e0818308b1e71bc45eb057a34fb4d781a05dbc74b214a8bfbe2280
**Evidence covers**: `quality/scopes/2.yaml`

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
**Contracts checked**: `documents/engineering/cabal_layout.md`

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
`core/hostbootstrap-core/src/HostBootstrap/CLI/CommandLine.hs`,
`core/hostbootstrap-core/app/Main.hs`, `core/hostbootstrap-core/test/CLISpec.hs`
**Substrates**: none
**Contracts checked**: `documents/architecture/hostbootstrap_core_library.md`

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
- Both entrypoints use the core's shared `optparse` runner. The core supplies the closed command tree.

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
**Contracts checked**: `documents/engineering/testing.md`, `documents/languages/haskell.md`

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
`core/hostbootstrap-core/test/CoverageCheck.hs`,
`core/hostbootstrap-core/test/PortabilitySpec.hs`, `core/hostbootstrap-core/test/Spec.hs`,
`core/hostbootstrap-core/test/WslGlobalWallHostSpec.hs`,
`core/hostbootstrap-core/test/WslGlobalWallWindowsSpec.hs`,
`core/hostbootstrap-core/test/CompileFailSpec.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Wsl2/GlobalWall/Host.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Handoff/Process.hs`,
`core/hostbootstrap-core/hostbootstrap-core.cabal`
**Substrates**: none
**Contracts checked**: `documents/engineering/testing.md`, `documents/languages/haskell.md`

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

The manifest in `core/hostbootstrap-core/test/CoverageManifest.hs` uses the checks and controls in
`core/hostbootstrap-core/test/CoverageCheck.hs`:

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
**Contracts checked**: `documents/engineering/testing.md`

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
**Contracts checked**: `documents/engineering/cabal_layout.md`, `documents/engineering/code_check_doctrine.md`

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
**Contracts checked**: `documents/engineering/testing.md`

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
**Contracts checked**: `documents/engineering/testing.md`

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
**Contracts checked**: `documents/engineering/code_check_doctrine.md`, `documents/languages/haskell.md`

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

### Sprint 2.10: Component and artifact inventory [Done]

**Status**: Done
**Implementation**: `quality/source/HostBootstrap/Quality/Components.hs`,
`quality/source/HostBootstrap/Quality/Artifacts.hs`, `quality/source-app/Main.hs`,
`quality/source-test/Main.hs`, `quality/scopes/core-components.txt`,
`quality/scopes/quality-components.txt`, `quality/hostbootstrap-quality.cabal`
**Substrates**: none (static)
**Contracts checked**: [Haskell quality](../documents/engineering/haskell_quality.md), [code checks](../documents/engineering/code_check_doctrine.md), [source hygiene](../documents/engineering/gitignore_guardrails.md).

#### Objective

Resolve Cabal component roots and CPP profiles and audit working-tree sources, tracked paths, binary content and generator-owned outputs.

#### Deliverables

A read-only inventory shared by the build and checkers. It reports authored, generated, excluded, missing and unanalyzable inputs by component and configuration, and reconciles Git tracking with the working tree.

#### Validation

On 2026-12-14 on native Ubuntu 24.04.5 x86_64 with GHC 9.12.4 and Cabal 3.16.1.0,
`cabal build --offline exe:hostbootstrap-source-quality` and
`cabal test source-inventory-controls --offline --test-show-details=direct` passed from `quality/`.
The three controls exercised enabled CPP options, omission of a private component, untracked
authored source, changed copies, tracked ignored files, renamed binary content and misplaced
generated text. The normal inventory command agreed with the reviewed rosters and verified
20 inputs across seven quality components and 1,077 inputs across 34 core components. Its
scratch copy control verified the audited bytes without Git metadata at the destination.

#### Remaining Work

None.

### Sprint 2.11: Source parser and normalized regions [Done]

**Status**: Done
**Implementation**: `quality/parser/HostBootstrap/Quality/Expressions.hs`, `quality/parser/HostBootstrap/Quality/SourceParser.hs`, `quality/parser-test/Main.hs`
**Substrates**: none (static)
**Contracts checked**: [Haskell quality](../documents/engineering/haskell_quality.md), [code checks](../documents/engineering/code_check_doctrine.md), [source hygiene](../documents/engineering/gitignore_guardrails.md).

#### Objective

Build a GHC-compatible parser adapter with component extensions, fixities, required CPP branches, binding regions and useful source spans.

#### Deliverables

A pinned source parser, a small normalized expression representation and fixtures pairing original spans and bindings with the regions the metrics measure.

#### Validation

On 2026-12-14, `cabal test source-parser-controls --offline -fsource-analysis --test-show-details=direct`
from `quality/` passed four controls with GHC 9.12.4 and warnings treated as errors.
The controls checked equivalent grouping and standard application, shadowing and local
binding budgets, Linux and Windows CPP selections with original source spans, and analysis
failures for unreadable files and unsupported expressions.

#### Remaining Work

None.

### Sprint 2.12: Expression and callback metrics [Done]

**Status**: Done
**Implementation**: `quality/parser/HostBootstrap/Quality/Metrics.hs`, `quality/parser/HostBootstrap/Quality/Report.hs`, `quality/parser-test/MetricsSpec.hs`
**Substrates**: none (static)
**Contracts checked**: [Haskell quality](../documents/engineering/haskell_quality.md), [code checks](../documents/engineering/code_check_doctrine.md), [source hygiene](../documents/engineering/gitignore_guardrails.md).

#### Objective

Implement READ001 through READ004 on the normalized source tree with grouped, versioned human and JSON diagnostics.

#### Deliverables

Four implemented rule IDs, source-located grouped diagnostics and fixtures on each side of the node, computation, decision and callback ceilings.

#### Validation

On 2026-12-14, `cabal test source-parser-controls --offline -fsource-analysis --test-show-details=direct`
from `quality/` passed 12 cases with GHC 9.12.4 and warnings treated as errors. The eight new cases
checked the exact working and hard thresholds, guarded alternatives, separate statement budgets and
aggregate callback size, the named-helper boundary, grouped rendering and stable fingerprints after
formatting.

#### Remaining Work

None.

### Sprint 2.13: Pipeline analysis [Done]

**Status**: Done
**Implementation**: `quality/parser/HostBootstrap/Quality/Expressions.hs`, `quality/parser/HostBootstrap/Quality/SourceParser.hs`, `quality/parser/HostBootstrap/Quality/Metrics.hs`, `quality/parser-test/PipelineSpec.hs`
**Substrates**: none (static)
**Contracts checked**: [Haskell quality](../documents/engineering/haskell_quality.md), [code checks](../documents/engineering/code_check_doctrine.md), [source hygiene](../documents/engineering/gitignore_guardrails.md).

#### Objective

Count homogeneous resolved pipelines for READ005 and show changes in family or direction through READ009.

#### Deliverables

An operator-identity and fixity-aware pipeline count and a mixed-pipeline advisory.

#### Validation

On 2026-12-14, `cabal test source-parser-controls --offline -fsource-analysis --test-show-details=direct`
passed all 15 cases from `quality/`. The three pipeline controls covered anonymous stages at the
working and hard boundaries, shadowing and qualified imports, explicit grouping, and mixed pipeline
families and directions.

#### Remaining Work

None.

### Sprint 2.13a: Callback, argument, clone and helper advisories [Done]

**Status**: Done
**Implementation**: `quality/parser/HostBootstrap/Quality/Expressions.hs`, `quality/parser/HostBootstrap/Quality/SourceParser.hs`, `quality/parser/HostBootstrap/Quality/Metrics.hs`, `quality/parser-test/AdvisorySpec.hs`
**Substrates**: none (static)
**Contracts checked**: [Haskell quality](../documents/engineering/haskell_quality.md).

#### Objective

Report READ006, READ007, READ008 and READ010 for nested callbacks, inline arguments, clones and local helper chains.

#### Deliverables

A versioned advisory catalog and clone fingerprints with representative nonoverlapping locations.

#### Validation

On 2026-12-14, `cabal test source-parser-controls --offline -fsource-analysis --test-show-details=direct`
passed all 20 cases from `quality/`. Five advisory controls checked the nested-callback, substantial-argument
and helper thresholds, disjoint alpha-normalized matches, and distinct free names, pattern scopes and
visible type applications. Clone comparisons stay within a normalization scope when pattern or statement
bindings prevent a comparison across scopes.

#### Remaining Work

None.

### Sprint 2.14: Trusted readability policy [Done]

**Status**: Done
**Implementation**: `quality/parser/HostBootstrap/Quality/ReadabilityPolicy.hs`, `quality/parser/HostBootstrap/Quality/Report.hs`, `quality/readability-app/Main.hs`, `quality/policy/readability.json`, `quality/parser-test/PolicySpec.hs`
**Substrates**: none (static)
**Contracts checked**: [Haskell quality](../documents/engineering/haskell_quality.md), [code checks](../documents/engineering/code_check_doctrine.md), [source hygiene](../documents/engineering/gitignore_guardrails.md).

#### Objective

Bind baselines, thresholds and scoped exceptions to trusted rule and source identities and expose them through the diagnostic executable.

#### Deliverables

Rule-versioned baselines and narrow, expiring exception records. Render human and machine-readable results with distinct violation and analysis-failure exits.

#### Validation

On 2026-12-14, `cabal test source-parser-controls source-inventory-controls --offline -fsource-analysis --test-show-details=direct`
passed 25 parser, metric and policy cases and three inventory cases from `quality/`. The executable
returned 0 for a warning, 1 for a hard finding and 2 for a parse or command configuration error. Policy
controls refused changed review bytes, the wrong profile, wildcard scope, duplicate review records and
ambiguous matches. They also checked a worsened baseline, an expired exception and a retained warning.
The CLI control exercised a Cabal package with the default source directory.

#### Remaining Work

None.

### Sprint 2.14a: Calibration and prefix selection [Done]

**Status**: Done
**Implementation**: `quality/policy/readability-calibration.json`, `quality/policy/readability-holdout.json`, `quality/parser-test/CalibrationSpec.hs`, `quality/scopes/2.yaml`, `quality/scopes/core-readability.txt`
**Substrates**: none (static)
**Contracts checked**: [Haskell quality](../documents/engineering/haskell_quality.md), [code checks](../documents/engineering/code_check_doctrine.md), [source hygiene](../documents/engineering/gitignore_guardrails.md).

#### Objective

Calibrate the checker on 15–30 examples with explicit review judgments and confirm the decisions on a disjoint holdout. Declare the owned prefix selection.

#### Deliverables

A calibration corpus and holdout, a reproducible source selection, and initial diagnostics for the governance package and owned core sources.

#### Validation

On 2026-12-14, `cabal build --offline -fsource-analysis --enable-tests all` from `quality/` passed
with warnings treated as errors. The source inventory and parser controls passed all 52 cases, including
15 calibration examples and six reserved holdout examples. The readability executable analyzed all 26
selected quality files and all 18 selected core files without analysis failures. Both selections exited 1
with hard findings, including 150 measurements in quality and 680 in core. These observations inform
the enforcement sprint.

#### Remaining Work

None.

### Sprint 2.14b: Checker self-application [Done]

**Status**: Done
**Implementation**: `quality/parser/HostBootstrap/Quality/SourceParser.hs`, `quality/parser/HostBootstrap/Quality/Metrics.hs`, `quality/readability-app/Main.hs`
**Substrates**: none (static)
**Contracts checked**: [Haskell quality](../documents/engineering/haskell_quality.md), [code checks](../documents/engineering/code_check_doctrine.md), [source hygiene](../documents/engineering/gitignore_guardrails.md).

#### Objective

Apply the qualified readability rules to the parser, diagnostics and executable. Name the source-loading, AST normalization, fingerprinting and command configuration boundaries.

#### Deliverables

The checker implementation passes its own hard readability ceilings under the quality package's selected configuration.

#### Validation

On 2026-12-14, `cabal test --offline -fsource-analysis source-parser-controls --test-show-details=direct`
passed all 49 cases from `quality/`. The quality selection reported 141 hard findings across the rest of
the package and zero hard findings in `quality/parser/` and `quality/readability-app/`. The prior census
reconciled 10 quality and 34 core components and the verifier checked 1,112 copied input files in a scratch directory.

#### Remaining Work

None.

### Sprint 2.14c: Inventory self-application [Done]

**Status**: Done
**Implementation**: `quality/source/HostBootstrap/Quality/Artifacts.hs`, `quality/source/HostBootstrap/Quality/Components.hs`, `quality/source-app/Main.hs`
**Substrates**: none (static)
**Contracts checked**: [Haskell quality](../documents/engineering/haskell_quality.md), [code checks](../documents/engineering/code_check_doctrine.md), [source hygiene](../documents/engineering/gitignore_guardrails.md).

#### Objective

Apply the qualified readability rules to the inventory executable and libraries, keeping the component and input census unchanged.

#### Deliverables

Named boundaries for Cabal profile resolution, path enumeration and census reporting.

#### Validation

On 2026-12-14, the 52 source controls, Fourmolu and HLint passed. The executable reconciled all
44 declared components and verified all 1,112 copied inputs. The readability run reported no hard
findings in the inventory libraries or executable and 132 hard findings across the remaining quality files.

#### Remaining Work

None.

### Sprint 2.14d: Qualification fixture readability [Done]

**Status**: Done
**Implementation**: `quality/source-test/Main.hs`, `quality/parser-test/Main.hs`, `quality/parser-test/CalibrationSpec.hs`, `quality/parser-test/PolicySpec.hs`
**Substrates**: none (static)
**Contracts checked**: [Haskell quality](../documents/engineering/haskell_quality.md), [code checks](../documents/engineering/code_check_doctrine.md), [source hygiene](../documents/engineering/gitignore_guardrails.md).

#### Objective

Apply the qualified readability rules to the source inventory, parser, calibration and policy fixtures.

#### Deliverables

Named fixture operations with the original case identities and acceptance conditions.

#### Validation

On 2026-12-14, the CLI exit-code control passed in isolation and the combined replay passed all 52
source controls from `quality/`. HLint reported no hints in the affected tests. The readability run
reported no hard findings in `quality/source-test/` and `quality/parser-test/` and 120 hard findings in
the inherited governance implementation and fixtures.

#### Remaining Work

None.

### Sprint 2.14e: Governance profile, scope and digest readability [Done]

**Status**: Done
**Implementation**: `quality/src/HostBootstrap/Quality/Digest.hs`, `quality/src/HostBootstrap/Quality/GateScope.hs`, `quality/src/HostBootstrap/Quality/Policy.hs`
**Substrates**: none (static)
**Contracts checked**: [Haskell quality](../documents/engineering/haskell_quality.md), [code checks](../documents/engineering/code_check_doctrine.md), [source hygiene](../documents/engineering/gitignore_guardrails.md).

#### Objective

Apply the qualified rules to governance profile decoding, phase scope validation and source measurement while preserving policy semantics and evidence identity.

#### Deliverables

Named profile decoding, evidence checks and filesystem diagnostics, with preserved phase-scope measurements.

#### Validation

On 2026-12-14, the standalone documentation check and all 60 governance controls passed, including the
compiled forward-dependency mutant. After the final scope-reader extraction, all six phase-identity controls
passed. The Phase 1 digest matched the recorded value. The readability run reported no hard findings in the
profile, scope or digest modules and 101 hard findings in five other governance files.

#### Remaining Work

None.

### Sprint 2.14f: Documentation validator readability [Done]

**Status**: Done
**Implementation**: `quality/src/HostBootstrap/Quality/Documentation.hs`
**Substrates**: none (static)
**Contracts checked**: [Haskell quality](../documents/engineering/haskell_quality.md), [code checks](../documents/engineering/code_check_doctrine.md), [source hygiene](../documents/engineering/gitignore_guardrails.md).

#### Objective

Apply the qualified rules to the documentation validator while preserving diagnostics, validation scope and the checked forward-dependency mutation.

#### Deliverables

Named check groups, phase table and citation parsing operations, and bounded diagnostic assembly.

#### Validation

On 2026-12-14, the standalone documentation check and all 60 governance controls passed, including the
compiled forward-dependency mutant. The readability run reported no hard findings in the documentation
validator and 69 hard findings in four inherited governance fixture files.

#### Remaining Work

None.

### Sprint 2.14g: Governance fixture readability [Done]

**Status**: Done
**Implementation**: `quality/test-support/DocValidatorSpec.hs`, `quality/test/Main.hs`, `quality/test/QualificationSpec.hs`, `quality/test/ScopeSpec.hs`
**Substrates**: none (static)
**Contracts checked**: [Haskell quality](../documents/engineering/haskell_quality.md), [code checks](../documents/engineering/code_check_doctrine.md), [source hygiene](../documents/engineering/gitignore_guardrails.md).

#### Objective

Apply the qualified rules to inherited governance fixtures while retaining their case identities and acceptance conditions.

#### Deliverables

Named fixture operations and a clean readability run for the entire quality package.

#### Validation

On 2026-12-14, the warning-clean package build, standalone documentation check and all 112 combined
governance, inventory and parser controls passed. HLint reported no hints in the changed fixtures. The
quality package was analyzed across all 26 files with zero hard findings and zero failed inputs.

#### Remaining Work

None.

### Sprint 2.14h: Shared-source ownership selection [Done]

**Status**: Done
**Implementation**: `quality/parser/HostBootstrap/Quality/SourceParser.hs`, `quality/readability-app/Main.hs`, `quality/parser-test/PolicySpec.hs`
**Substrates**: none (static)
**Contracts checked**: [Haskell quality](../documents/engineering/haskell_quality.md), [code checks](../documents/engineering/code_check_doctrine.md), [source hygiene](../documents/engineering/gitignore_guardrails.md).

#### Objective

Select complete owned declarations in shared files. Preserve whole-file parsing, component resolution and the complete core build and test gate.

#### Deliverables

An exact declaration selector that retains all local bindings, checks for missing owners and records its selection in the report configuration.

#### Validation

On 2026-12-14, the executable control checked a clean selected declaration, a hard finding in a selected
local binding, missing declarations, overlapping selection and the whole-file analysis outcome. All 50
parser and readability controls passed. The quality package's complete readability scan still exited 0.

#### Remaining Work

None.

### Sprint 2.14i: Evidence for shared source ownership [Done]

**Status**: Done
**Implementation**: `quality/src/HostBootstrap/Quality/GateScope.hs`, `quality/test/ScopeSpec.hs`
**Substrates**: none (static)
**Contracts checked**: [development plan standards](development_plan_standards.md), [Haskell quality](../documents/engineering/haskell_quality.md).

#### Objective

Measure the authored parts of shared inputs owned by the phase. Keep scope evidence responsive to edits inside those parts and to changes in the declared selection.

#### Deliverables

A phase manifest can select `fragments` with a project-relative `path` and exact `start` and `end`
lines. The region includes the start line and extends to the end line. The digest seals the selected
bytes and the declared boundaries. Missing or repeated markers, overlapping ranges and whole-file
coverage of the same fragment are refused.

#### Validation

On 2026-12-14, all eight phase identity controls passed from `quality/`. The fragment controls checked
that edits outside a range preserve evidence, edits inside expire it, and conflicting or unavailable
ranges are refused. The Phase 1 digest remained unchanged and the complete quality package scan exited 0.

#### Remaining Work

None.

### Sprint 2.14j: Core scope and enforcement [Done]

**Status**: Done
**Implementation**: `quality/core-prefix/Main.hs`, `quality/core-prefix/cases.txt`,
`quality/core-prefix/fixture/hostbootstrap-core.cabal`, `quality/core-prefix/fixture/Spec.hs`
**Substrates**: none (static)
**Contracts checked**: [development plan standards](development_plan_standards.md), [Haskell quality](../documents/engineering/haskell_quality.md).

#### Objective

Record and check the core declarations owned by Sprints 2.1–2.9 and close the complete phase gate.

#### Deliverables

Qualify the owned source declarations using named CLI entry and test operations. Keep the conditional
case registration order, expected branches and test names. The readability roster identifies complete
owned declarations in shared files. The phase evidence manifest records their byte ranges and covers
the standalone core scaffolding modules as whole files.

The isolated foundation builds the shared parser, fixture path renderer, source reader and conditional
completion checker from their authored sources using the pinned core workspace and warning stanza.
The fixture registers commands and conditional callbacks with those same components. Its isolated
compiled variant drops one registered command and is expected to fail the dispatch assertion.

#### Validation

On 2026-12-14, the warning-enabled core build passed on native x86_64 Ubuntu 24.04.5 with GHC 9.12.4
and Cabal 3.16.1.0. The initial complete suite finished 6,082 cases with six failures in 3,082.91
seconds. Retained output identifies the conditional completion manifest and the governed documentation
case. The recursive family recorded 45 of its expected 46 branch completions in that run. All 51 cases
selected by the recursive lifecycle group passed when replayed in isolation. The exact documentation
case passed after the checker options were moved into a fenced command example. The standalone
documentation gate also passed.

The owned core readability trial reported 44 hard findings on 15 selected source files. After
extracting named operations and retaining the shared declaration boundaries, the selection reported
zero hard findings and zero failed inputs.
The preliminary combined runner selection passed 59 cases. The quality package passed 62 governance,
three inventory and 50 source parser cases, and the working-tree and copied-artifact censuses verified
1,112 inputs before the isolated fixture was added.

The isolated foundation built with the pinned compiler and the core warning stanza. Its executable
listed the 13 reviewed case paths in the declared order and passed all 13. The rebuilt command-omission
variant had a different executable digest, selected exactly one case and failed it with
“registered command refused: check-code”. The final focused native Cabal selection passed 249 core
cases in 119.03 seconds. The complete native inventory retained 6,082 distinct case paths in their
original order after the parser and conditional completion extraction.

On the current candidate, the quality build, all 50 parser cases, all three inventory cases and both
documentation gate legs passed. The quality and core inventories covered 45 Cabal components and
1,118 inputs. Artifact verification passed against the checkout and against a fresh copy. The
readability runs analyzed 27 quality files and 17 owned core files with zero hard findings and zero
failed inputs. The reports retain 408 quality warning measurements and 122 core warning measurements
below the catalog's hard ceilings. The check used zero review allowances.

On 2026-12-15, the unfiltered native replay finished all 6,082 cases in 2,837.56 seconds with six
failures. The recursive family counted a root-only provider cycle as a POSIX guest callback. The
authority closure omitted the standalone quality digest source, the documentation facade remained
pinned without a declared supplemental entry, and the private CLI dispatch check still named the
previous parser call site. The plan digest check expected the SHA-256 implementation inside the core
facade. The rooted resource check expected the abandoned-release write at the former call site.
The guards now check the actual owner boundaries and keep the existing export, digest and dispatch
assertions. The recursive manifest preserves the root-only case and measures its guest cases separately.
The five individual failing cases and the root-only provider cycle all passed in a focused replay.
The revised manifest label is the only change to the 6,082 native case paths. The working-tree and
copied-artifact censuses again accounted for all 1,118 inputs, and the owned core readability
selection again reported zero hard findings and zero failed inputs.
The aggregate completion check passed alongside the 589 cases in its 56 declared conditional
families. All 590 selected cases passed in 344.25 seconds.

On 2026-12-15, the warning-enabled native build and the unfiltered core suite passed.
All 6,082 core cases passed in 3642.02 seconds. The provider suite reported its expected unrequested
result, and the prefix and source inventory controls also passed through the core workspace.

#### Remaining Work

None.

### Sprint 2.14k: Refresh evidence after the coverage manifest formatting [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: none (static)
**Contracts checked**: `documents/engineering/code_check_doctrine.md`

#### Objective

Re-run the declared gate against the covered source that changed when the committed formatter placed a comment inside the recursive-lifecycle conditional family row: `core/hostbootstrap-core/test/CoverageManifest.hs`.

#### Deliverables

- Record the re-run's host, command, and the new covered-source digest as a `**Gate evidence**` row.

#### Validation

Evidence expiry under § C, not a design-error reopening. On 2026-12-16 the committed formatter (`fourmolu` 0.19.0.1 with `fourmolu.yaml`) moved the two comment lines before the row-case count of the recursive-lifecycle conditional family in `core/hostbootstrap-core/test/CoverageManifest.hs` to follow the leading comma, a change of comment placement only, and the publisher's formatter and linter gates, replayed over the audited census, then passed all eleven groups with none failed.

The declared gate was re-run over the final tree. In the dedicated x86_64 Ubuntu 24.04.5 CPU guest, `cabal build all` from `core/` exited 0 in 59.7 seconds, and the unfiltered `cabal test all` from `core/` passed all 6323 cases of the core suite, the coverage manifest aggregate among them, in 5,021.94 seconds of test time (94 minutes of wall time with the build), with the soft open-file limit at 1,048,576, and its `core-prefix-controls` and `source-inventory-controls` component suites passed as well. From `quality/` on the native desktop, `core-prefix-controls`, the source-analysis build, `source-inventory-controls` and `source-parser-controls` passed. The quality and core inventories merged to 1,163 audited files (39 quality and 1,124 core), and `verify` accepted the merged census read from standard input twice, with the checkout as the root and with a fresh copy of exactly the audited files as the root (“Verified 1163 copied inputs” both times). The READ001–READ010 checker reported no failed input for either package: 27 inputs analyzed and 3 excluded for the quality package, 17 analyzed and 322 excluded for the core package. The documentation gate passed at the outer root and at the demo root, and the recorded covers digest of every Done phase was re-measured and matched.

#### Remaining Work

None.

### Sprint 2.15: Re-run the declared gate under the one-machine standards [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: none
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

On 2026-12-17 on matt-caledon-desktop, native Ubuntu 24.04.5 x86_64 (Linux 7.0.0-44-generic) with GHC 9.12.4 and Cabal 3.16.1.0, the
declared gate ran unchanged on this one machine, which also hosted unrelated projects' processes throughout. From `core/`, `cabal build all` and
`cabal test all --test-show-details=direct --test-option=--hide-successes --test-option=--hide-progress --test-option=--color=never` ran on a cold
build directory (the soft open-file limit was the desktop's 524,288). The suite ran 6,324 cases in 3,473.80 seconds, and 6,323 passed. The one
failure was the focused documentation case, which refused the newly closed Sprint 0.11 `Validation` because it quoted a fixture name
that the validator's corpus does not hold; the name was reworded and that one case was re-run alone and passed (81.47 seconds), the remaining
cases having run in the full sweep. From `quality/`, `cabal test --offline core-prefix-controls` passed (1 case, 58.65 seconds, including the
dropped-command variant), `cabal build --offline -fsource-analysis --enable-tests all` built, and `source-inventory-controls` (3 cases) and
`source-parser-controls` (50 cases) passed. The two inventories listed 1,163 audited files between them, and `verify` accepted that merged census
as copied into the working tree and again as a fresh copy of exactly those files ("Verified 1163 copied inputs" both times). The readability checker
exited 0 on the quality package and on the core package with no failed coverage and no outstanding Hard finding. The first readability run of the
quality package had refused four Hard findings in this session's new gate-hardware check and fixtures; they were refactored into smaller bindings
and the governance controls were re-run green (63 of 63) before this gate began.

The Phase 2 covers digest measured bb6b68c21ba7e98fe258b236d27559ca4b96b10a8b19678774b7eeaf6029eb03 before the run and after it.

#### Remaining Work

None.

### Sprint 2.16: Re-run the declared gate after the strict test reads and the interpreter guard [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: linux-cpu
**Contracts checked**: [development plan standards](development_plan_standards.md), [platform testing](../documents/engineering/testing.md)

#### Objective

The documentation reconciliation phase edits its core test sources: it adds the
interpreter-token guard and replaces every lazy file read in the core and demo test sources with a strict
read. An edit to a covered path expires this phase's recorded gate evidence under § C, and the digest over its
`**Evidence covers**` paths no longer matches. Nothing in this phase's behavior changes. Re-run the phase's declared
gate unchanged on the one machine that closes it, then record the covers digest it measures.

#### Deliverables

- The declared `**Gate**` of this phase, run unchanged, with every command passing on one machine.
- A `**Gate evidence**` row naming that machine and the digest `hostbootstrap-quality digest` measures for this
  phase.

#### Validation

On 2026-12-22 on matt-caledon-desktop, native Ubuntu 24.04.5 x86_64 (Linux 7.0.0-44-generic) with GHC 9.12.4 and Cabal 3.16.1.0, the declared gate ran unchanged on this one machine at its default soft open-file limit of 524,288, which the run recorded and did not raise. `cabal build all` and `cabal test all` from `core/` passed 6,343 of 6,344 cases in 4,148.69 seconds, with the isolated prefix control in 56.57 seconds and the live-provider component passing; the one case that failed was the focused documentation case, which refused a citation in the then-newly closed text of the documentation reconciliation phase, and after the citation was corrected it passed alone in 71.08 seconds. The covers digest measured before and after the run was unchanged.

From `quality/`: the isolated core prefix control passed in 43.75 seconds, the source-analysis build passed, the source inventory and parser controls passed (3 and 50 cases), the two inventories merged to 1,163 inputs and `verify` reported “Verified 1,163 copied inputs” both against the checkout and against a fresh copy of exactly those files, and both readability scans reported no failed coverage and exited 0.

#### Remaining Work

None.


### Sprint 2.17: Re-run the declared gate after the NVIDIA acceptance fixes [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: linux-cpu
**Contracts checked**: [development plan standards](development_plan_standards.md), [platform testing](../documents/engineering/testing.md)

#### Objective

The NVIDIA acceptance phase's first live runs on this tree found two defects, and the fixes edit paths this phase's `**Evidence covers**` names: the demo's assertions read a durable file with a local `cat` that the interpreter refuses in the outer host's own frame, and the core's retained-cluster release resolved every cluster as the kind driver, so a Linux GPU cluster was looked up where its records do not live. An edit to a covered path expires this phase's recorded gate evidence under § C, and the digest over its `**Evidence covers**` paths no longer matches. Re-run the phase's declared gate unchanged on the one machine that closes it, then record the covers digest it measures.

#### Deliverables

- The declared `**Gate**` of this phase, run unchanged, with every command passing on one machine.
- A `**Gate evidence**` row naming that machine and the digest `hostbootstrap-quality digest` measures for this
  phase.

#### Validation

On 2026-12-23 on matt-caledon-desktop, native Ubuntu 24.04.5 x86_64 (Linux 7.0.0-44-generic) with GHC 9.12.4 and Cabal 3.16.1.0, the declared gate ran unchanged on this one machine at its default soft open-file limit of 524,288, which the run recorded and did not raise, against the final candidate whose covers digest measured 840b4ad545e0818308b1e71bc45eb057a34fb4d781a05dbc74b214a8bfbe2280 before the run and after it. `cabal build all` and `cabal test all` from `core/` passed 6,345 of 6,345 cases in 4,905.91 seconds, with the isolated prefix control passing in 74.15 seconds. An earlier sweep on the previous candidate failed one source guard that pins the cluster backend's export list; the pin was updated, the case passed alone, and the complete sweep above is the confirming run.

From `quality/`: the source-analysis build passed, the source inventory and parser controls passed (3 and 50 cases), the isolated core prefix control passed in 101.12 seconds, the two inventories merged to 1,163 inputs and `verify` reported “Verified 1,163 copied inputs” both against the checkout and against a fresh copy of exactly those files, and both readability scans reported no failed coverage and exited 0 with no outstanding hard finding.

#### Remaining Work

None.


## Recorded runs

These dated rows cover the commands and inputs recorded at the time. The current gate additionally
requires the open qualifications above.

**Gate evidence**: 2026-12-16 ; matt-caledon-desktop (native x86_64 Ubuntu 24.04.5 LTS, Linux 7.0.0-44-generic) and a dedicated x86_64 Ubuntu 24.04.5 CPU guest with Linux 6.8.0-151, nested KVM, Incus 6.0.0 and QEMU 8.2.2, GHC 9.12.4 and Cabal 3.16.1.0, Docker 29.1.3, Kind 0.32.0, Kubernetes and kubectl 1.36.1 and Helm 4.3.1 ; `cabal build all` and `cabal test all --test-show-details=direct` from guest `core/` with the soft open-file limit at 1,048,576 (6323 of 6323 cases in 5,021.94 s) and `cabal test --offline core-prefix-controls --test-show-details=direct` and `cabal build --offline -fsource-analysis --enable-tests all` and `cabal test --offline -fsource-analysis source-inventory-controls source-parser-controls --test-show-details=direct` and `cabal run -v0 --offline hostbootstrap-source-quality -- inventory --root .. --package quality/hostbootstrap-quality.cabal --components quality/scopes/quality-components.txt --flag +governance-controls --flag +strict-warnings --flag +source-analysis` and `cabal run -v0 --offline hostbootstrap-source-quality -- inventory --root .. --package core/hostbootstrap-core/hostbootstrap-core.cabal --components quality/scopes/core-components.txt` and `cabal run -v0 --offline hostbootstrap-source-quality -- verify --root ..` (merged census on standard input, then again over a fresh copy of the audited files as the root) and `cabal run -v0 --offline -fsource-analysis hostbootstrap-readability -- --root .. --package quality/hostbootstrap-quality.cabal --catalog quality/policy/readability.json --flag +governance-controls --flag +strict-warnings --flag +source-analysis --json` and `cabal run -v0 --offline -fsource-analysis hostbootstrap-readability -- --root .. --package core/hostbootstrap-core/hostbootstrap-core.cabal --sources quality/scopes/core-readability.txt --catalog quality/policy/readability.json --json` from `quality/` on the desktop ; pass ; covers d97dccf3357ba27320b6097f3f46f5449a2da0ba09ac17d791bc73d8f9f4c77a
**Gate evidence**: 2026-10-26 ; `DESKTOP-R6BTBVS`, native x86_64 Windows 11 10.0.26300.9457, GHC 9.12.4, Cabal 3.16.1.0 ; `cabal build all && cabal test all --test-options=--hide-successes` from `core/` ; pass ; covers in-gate
**Gate evidence**: 2026-12-07 ; dedicated x86_64 Ubuntu 24.04.5 CPU guest, Linux 6.8.0-151, nested KVM, GHC 9.12.4, Cabal 3.16.1.0 ; `cabal build all && cabal test all --test-options=--hide-successes` from `core/` (5,972 of 5,972 cases, 2,273 s) ; pass ; covers in-gate
**Gate evidence**: 2026-12-15 ; matt-caledon-desktop, native x86_64 Ubuntu 24.04.5 LTS, Linux 7.0.0-44-generic, GHC 9.12.4, Cabal 3.16.1.0 ; `cabal build all` and `cabal test all --test-show-details=direct --test-option=--hide-successes --test-option=--hide-progress --test-option=--color=never` from `core/` and `cabal build --offline -fsource-analysis --enable-tests all` and `cabal test --offline -fsource-analysis source-inventory-controls source-parser-controls --test-show-details=direct` and `cabal test --offline core-prefix-controls --test-show-details=direct` and `cabal run -v0 --offline hostbootstrap-source-quality -- inventory --root .. --package quality/hostbootstrap-quality.cabal --components quality/scopes/quality-components.txt --flag +governance-controls --flag +strict-warnings --flag +source-analysis` and `cabal run -v0 --offline hostbootstrap-source-quality -- inventory --root .. --package core/hostbootstrap-core/hostbootstrap-core.cabal --components quality/scopes/core-components.txt` and `cabal run -v0 --offline hostbootstrap-source-quality -- verify --root ..` and `cabal run -v0 --offline -fsource-analysis hostbootstrap-readability -- --root .. --package quality/hostbootstrap-quality.cabal --catalog quality/policy/readability.json --flag +governance-controls --flag +strict-warnings --flag +source-analysis --json` and `cabal run -v0 --offline -fsource-analysis hostbootstrap-readability -- --root .. --package core/hostbootstrap-core/hostbootstrap-core.cabal --sources quality/scopes/core-readability.txt --catalog quality/policy/readability.json --json` from `quality/` ; pass ; covers a193eb92e58c588ff0d56e9665f5397fade9e2e7deba518c2d5a040b8404ae8e

## Remaining Work

None.

## Documentation Requirements

**Architecture contracts:**
- `documents/architecture/hostbootstrap_core_library.md` — the library's surfaced command tree and the two
  entrypoints.

**Engineering contracts:**
- `documents/engineering/code_check_doctrine.md` — the committed Haskell source style and its scope.
- `documents/engineering/cabal_layout.md` — the workspace layout, compiler pin, and optimisation level.
- `documents/engineering/testing.md` — the gate kinds and the harness portability rules.

**Language docs to create/update:**
- `documents/languages/haskell.md` — the host-portability idioms a suite uses.

**Cross-references to verify:**
- root `README.md` names the repository layout and the hosts the fast suites run on.
- `CLAUDE.md` and `AGENTS.md` name the `core/`-rooted build and test commands.
