# Phase 26 — Apple Silicon substrate

**Status**: Active
**Depends on**: Phase 23 (base image and warm store), Phase 24 (the worked demo)
**Substrates**: apple-silicon
**Gate**: repository Python-bootstrapper `poetry run hostbootstrap run --project-root demo test run --gate apple-silicon all`
reporting every required case passed on an Apple Silicon host, plus a focused live exact-plan direct-Colima adapter lane
Require the independently observed Apple browser/variant/backend roster and final cleanup.
Also run `cd core && cabal build all` and all four commands of the
[host static gate (§ JJ)](development_plan_standards.md#jj-host-portable-static-gate-and-test-harness) natively on the macOS
gate host (the Mac itself, on arm64) and again on the arm64 Linux gate host (an aarch64 Ubuntu container or VM that the same
Mac carries through Colima or Lima), each recorded with its own dated evidence.
Also run the standalone documentation and structural quality tools natively on both gate hosts against the final source and
policy identity.
Also qualify the native arm64 rolling base tags with `poetry run hostbootstrap base build-and-push --flavor <flavor> --arch arm64`
(Sprint 26.11) on this machine's arm64 Docker engine.
This is one composite gate and every part of it runs on the one Apple Silicon Mac (`macos/arm`); nothing in it needs a second
machine.
**Gate kind**: deferred
**Evidence covers**: `quality/scopes/26.yaml` `core/hostbootstrap-core/src` `core/hostbootstrap-core/internal` `core/hostbootstrap-core/app` `core/hostbootstrap-core/test` `core/hostbootstrap-core/provider-live` `core/hostbootstrap-core/hostbootstrap-core.cabal` `core/cabal.project` `hostbootstrap` `pyproject.toml` `demo/src` `demo/app` `demo/test` `demo/hostbootstrap-demo.cabal` `demo/cabal.project` `demo/docker` `demo/chart` `demo/playwright/package.json` `demo/playwright/playwright.config.ts` `demo/playwright/tests` `demo/playwright/routed.ts` `demo/quality` `demo/web/spago.yaml` `demo/web/src/Main.purs` `demo/web/src/index.js` `.dockerignore` `fourmolu.yaml` `.hlint.yaml` `core/hostbootstrap-core/dhall` `tests` `demo/kind.yaml` `demo/nvkind-in-cluster.yaml` `demo/README.md` `demo/AGENTS.md` `demo/CLAUDE.md` `demo/documents` `demo/DEVELOPMENT_PLAN/00-overview.md` `demo/DEVELOPMENT_PLAN/development_plan_standards.md` `demo/DEVELOPMENT_PLAN/system-components.md` `docker/basecontainer.Dockerfile` `docker/compatibility-smoke.Dockerfile` `core/warm-deps`

> **Purpose**: Add the Apple-only Metal accelerator realization, exercise Lima/Colima as the Apple-host
> realization of universal `linux-cpu`, confirm the additional Apple behavior, and record on that one Apple Silicon Mac
> the macOS and arm64 Linux gate-host runs and the native arm64 base publication.

## Phase Objective

This is an **acceptance phase** (§ II). It does not create a second CPU substrate: it confirms the universal
`linux-cpu` contract through the Apple provider and accepts the additional Metal and host-native behavior.
Nothing depends on that Apple-only dimension.

It has two jobs: supply the accelerator realization only this substrate has, and confirm on real hardware
the lower Phase 15 (host providers and the self-reference lift) Lima provider and every behavior the
baseline lane cannot exercise — because a run on one architecture and provider validates only that lane.

Its gate requires one gate hardware set, `macos/arm`, an Apple Silicon Mac, and every command the gate names runs on
that machine, so the phase is never interrupted by a need to switch hardware. The machine fills two cells of § JJ's
coverage matrix, Apple Silicon / Metal and `linux-cpu` on arm64, and this phase records the two gate-host runs it
produces, the macOS gate host and the arm64 Linux gate host, together with the native arm64 base publication. The
publication contract itself (§ FF) belongs to the lower [base-image phase](phase-23-base-image-and-warm-store.md);
this phase runs its arm64 half, which only a native arm64 engine can run. The x86_64 Linux and Windows gate-host runs
belong to the [NVIDIA GPU](phase-27-nvidia-gpu-substrate.md) and
[Windows and WSL2](phase-28-windows-and-wsl2-substrate.md) acceptance phases, each on the machine that produces them.

## What this phase confirms

Every baseline phase closes on its own gate. The behaviours below are the ones that need *this* substrate, and
listing them here is what keeps a static closure from silently dropping live coverage:

- the sealed invocation-shape boundary, on the one lane where a host-resident daemon must survive its launcher;
- the Lima provider's full lifecycle: provision at the declared budget, reboot-to-ready, the durable share mount,
  the guest alias, stop on `down`, and VM deletion on terminal `destroy`;
- the exact plan-owned direct-Colima profile/wall adapter against the native Colima surface, including
  same-name conflict refusal and non-activation of the shared `default` profile;
- the guest-alias ownership transaction against the Lima guest's macOS-backed durable share: one closed
  symbolic-link act shipped to the project binary installed in the guest, which opens the shared protected
  store, publishes through a no-replace hard link inside the host-backed durable target, and binds and
  conditionally releases the symlink's own kernel identity, with no discovered `flock`, `stat`, or Python
  front end;
- host-native accelerator placement: the host daemon dials the web service's accelerator listener through the
  runtime-assigned `127.0.0.1` port of the Docker relay recorded inside the Lima provider frame, re-observed by
  `withHostAcceleratorExposure` rather than configured or copied from a child frame, instead of an in-cluster
  service address. The Incus-backed `linux-cpu` realization places the daemon in the cluster, so
  [Sprint 24.30](phase-24-worked-demo.md) confirms only the registry, web, and S3 store listeners and leaves
  this one to the host-daemon acceptances; each matrix's `e2e-tabs` arithmetic reaches the Metal worker only
  through it (Sprint 26.7, Sprint 26.8);
- the host daemon's claim primitives on the Darwin kernel after a holder is killed: the OS-held exclusive entry
  releases to a successor, while the compare-and-swapped owner record survives and is removed only by a delete
  guarded by its observed version, shown by a native process probe (Sprint 26.6);
- the live kill-and-restart of the host accelerator daemon that [Sprint 24.43](phase-24-worked-demo.md)
  assigns to the substrate acceptance that declares the host: a stale claim left by a killed predecessor is
  resolved by the next run (Sprint 26.8);
- the harness ownership bracket's full release path against a real provider, from a pristine host;
- the bounded process runner's macOS branch, whose working-directory handling both backends now share.
  A gate host that is not Apple never takes that branch, so one answer where there were two is
  confirmed here rather than asserted by the phase that unified it.

Beside those, the same machine produces the evidence that the host-portable sources and the base image hold on arm64,
and this phase records it (§ II, § JJ, § FF):

- the complete host static gate passes host-native on a **macOS** gate host and on an **arm64 Linux** gate host, each
  recorded with its own dated evidence. The differences between those runs and another family's are the ones the
  suites *declare* — a case skipped on one family carries an explicit platform condition naming the frame it needs — and
  never an undeclared difference in totals. The § JJ absence guards are non-vacuous on each family, so a host-shaped
  idiom reintroduced on either fails the gate there (Sprint 26.10);
- the standalone documentation and structural quality tools build and run natively on both of those gate hosts against
  the final source and policy identity, each host with its own receipt (Sprint 26.10);
- the arm64 rolling base tags are published and qualified natively on this machine's arm64 Docker engine, each pulled
  digest recorded and its compatibility smoke passing against that digest (Sprint 26.11).

The Linux family is split by architecture because § N builds every binary host-native: an arm64 Linux gate host compiles
and self-tests genuinely different code from an x86_64 one, so neither is evidence for the other (§ JJ). None of these
runs confirms a substrate. A gate host is identified by what it is rather than by how it came to exist, so the arm64
Linux gate host, a container or VM that this Mac carries, is evidence for arm64 Linux and for no `linux-cpu` substrate
gate, and the macOS run fills no cell of its own.

## What the Apple Silicon machine records

This phase requires one gate hardware set, `macos/arm`, an Apple Silicon Mac (§ II). One machine fills two of the five
cells of § JJ's coverage matrix and produces two gate-host runs, and this phase records all of them:

- the cells: Apple Silicon / Metal, which the live matrix and the focused direct-Colima lane fill, and `linux-cpu` on
  arm64, which the host static gate on an arm64 Linux gate host fills with no substrate claim;
- the gate-host runs: the macOS gate host and the arm64 Linux gate host, each with the complete host static gate and the
  standalone quality tools run natively, and each with its own dated evidence naming its family, architecture, and
  machine (Sprint 26.10). The arm64 Linux run fills the `linux-cpu` cell and the macOS run fills no cell of its own;
- the native arm64 base publication, run on this machine's own arm64 Docker engine (Sprint 26.11).

No cell or run here needs another machine, and no other phase's gate asks this machine for evidence.

## Sprints

### Sprint 26.1: Lima provider acceptance [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Lima.hs`,
`core/hostbootstrap-core/test/LimaSpec.hs`
**Substrates**: apple-silicon
**Contracts checked**: `documents/engineering/lima.md`

#### Objective

Confirm the Phase 15 (host providers and the self-reference lift) Lima lifecycle realization against its
Apple host surface.

#### Deliverables

- Provisioning applies the project's declared sizing; the VM is created at budget rather than at a default.
- Reboot-to-ready observes readiness; the durable host-path share is mounted through the per-substrate primitive.
- `down` stops the VM and `destroy` deletes it; terminal Harness cleanup drives the destroy path, so a completed
  run does not leave an instance behind.
- The guest alias uses the shared ownership transaction: one closed symbolic-link act shipped to the project
  binary installed in the guest, which records absence before publication, publishes through a no-replace hard
  link inside the host-backed durable target, binds the symlink's kernel identity, and conditionally releases
  only that identity. No guest lock primitive, `stat` dialect, or interpreter is discovered.
- The target record and inner `limactl shell` renderer come from the lower lift-context phase, while the
  provider lifecycle builders come from the host-providers phase; this sprint confirms rather than
  redefines either boundary.

#### Validation

`LimaSpec` covers the `limactl` argument builders: start from the named template, the writable host share at
create, stop, shell, copy, status, and the guarded delete, plus the lower target/renderer reexport.
`ProviderSpec` pins the Lima provider's provision, stop, guarded-delete, and existence-probe plans; the Lima
reboot-to-ready plan (`limactl start` followed by the `limactl shell ... true` wait probe) has no unit case
here, and its provider-level case belongs to the host-providers phase. `ProviderAliasSpec` pins the shipped
ownership transaction and the absence of any guest tool probe. Dated live evidence: the Apple/Lima lifecycle
lane reported `10/10`, exercising the `lima` reconciler, `vm up` at budget, the durable share, the guest
alias, and terminal VM deletion; Sprint 26.6 records each `project destroy` starting the stopped guest so its
retained children can be reached, which is the live start-to-ready of an existing Lima guest.

#### Remaining Work

None.

### Sprint 26.2: The Metal accelerator realization [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Ensure/AppleMetal.hs`,
`demo/src/HostBootstrapDemo/Accelerator/`
**Substrates**: apple-silicon
**Contracts checked**: `documents/engineering/accelerator_daemon.md`

#### Objective

Build and run the Swift/Metal worker.

#### Deliverables

- The `apple-metal` reconciler, a chain step rather than a CLI verb, verifies the Xcode Command Line
  Tools-provided Swift/Metal stack (`swiftc`, `xcrun`, `system_profiler`, the macOS SDK path, and a Metal smoke
  build) and is a no-op when present. Its one frame row is `ProvidedElsewhere`: it installs nothing, and a
  host without the tools fails fast with the `xcode-select --install` remediation.
- The worker is built with the host toolchain and reached over the private listener with a CBOR round trip.
- The daemon is host-resident and singleton; its launch uses the sealed invocation-shape boundary so a
  pre-readiness failure writes its cause somewhere readable rather than to a closed descriptor.

#### Validation

Dated live evidence: `e2e-tabs` passed on both variants on Apple Silicon, asserting the daemon-returned sum,
backend, and artifact hash through the browser — so Metal ensure, the worker build, the WebSocket connect, and
the CBOR round trip are proved live rather than merely started.

#### Remaining Work

None.

### Sprint 26.3: Apple Silicon acceptance [Done]

**Status**: Done
**Implementation**: the whole tree; the focused direct-Colima lane is in
`core/hostbootstrap-core/test/ColimaSpec.hs`, with its native resolver and exact namespace ownership in
`core/hostbootstrap-core/internal/colima-backend/HostBootstrap/Ensure/Colima/Backend/Resolver/Native.hs`
and `core/hostbootstrap-core/internal/colima-ownership/HostBootstrap/Ensure/Colima/Ownership.hs`
**Substrates**: apple-silicon
**Contracts checked**: `documents/operations/demo_runbook.md`

#### Objective

Confirm the current build on this substrate.

#### Deliverables

- From a pristine host — no durable root, no build directory, no VM instance, no protected store — run
  `test init` then `hostbootstrap run -- test run --gate apple-silicon all` and record `10/10 passed`.
- Audit the end state: both run leases closed, no mode, config, or data-root record left, the generated sibling
  config gone, the per-run data directory empty with its parent preserved, the durable root intact, and the VM
  removed.
- Record the observed duration against a 60–80 minute envelope over four bring-ups and four destroys.
- Run the focused exact-plan direct-Colima adapter lane against native Colima and record its profile derivation,
  conflict-refusal, `default`-profile non-activation, and cleanup results.
- The in-container `check-code` runs `fourmolu` and `hlint` on each bring-up; the maintainer
  `base build` and `base build-and-push` commands run the same formatter and linter host-side before any
  Docker build.

#### Validation

On 2026-08-26/27, a pristine run on macOS 26.5 (build 25F71), arm64, GHC 9.12.4, Cabal
3.16.1.0, Lima 2.1.2, and Colima 0.10.3 completed in about 79 minutes and reported `10/10 passed`.
`test init` began with no `.build`, protected store, generated sibling config, run-data parent, or Lima
instance. The matrix used Harness runs `run-3f4b674921968` and `run-3f6cfe2de3ad0`; all four fresh guest
generations pulled base digest
`sha256:3634916e85b1fda411ae671a4bca2f72745e0bd106e2e9efebccc25415e0bc49`, completed the
in-container code check/export verification, and produced derived image digests
`sha256:90395b4f7b0b0a21ebca2907f3e8caed49265667c1e2864ea2580cc9cc7a40d9`,
`sha256:bcaf9967c427900354364f134b6ef86814712e750c5e771d0a7ec86119dd3018`,
`sha256:e78a9ea521743bf3f60f3611ceb8c61c5fdc77e263bf29c6a762e67346ddf7fb`, and
`sha256:4cf7708ae600aebf29410fcc706609d600db3b435e5147da8be9d218358bbe47`.

The terminal audit found both run leases `closed`, no project mode, generated-config, or data-root
ownership record, no generated `hostbootstrap-demo.dhall`, an empty preserved `.test_data` parent, no
live accelerator process, and no Lima instance. Both `durable-readback` rows proved the exact durable
root across the engine-owned destroy/recreate before terminal release. The ambient Docker context remained
`colima`, and the pre-existing `default` Colima profile remained running with its original 9-CPU,
48-GiB-memory, 512-GiB-disk wall.

The opt-in native direct-Colima test completed in 38.88 seconds with isolated profile `h-85bdaf`. It
derived that opaque exact-plan profile, acquired and settled it, refused a same-plan incompatible 9-CPU
re-entry as `Conflict`, never activated the shared `default` profile, and removed the exact profile,
Docker context, data, temporary/cache namespaces, and isolated home. The final warning-clean core gate
passed 2,475/2,475 in 369.23 seconds.

#### Remaining Work

None. The pristine Apple/Lima matrix, terminal ownership audit, and native exact-plan direct-Colima lane
are complete.

### Sprint 26.4: The Apple Silicon acceptance run [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: apple-silicon
**Contracts checked**: `documents/engineering/testing.md`, `documents/operations/demo_runbook.md`

#### Objective

Record both live acceptance lanes against the same tree on an Apple Silicon host.

#### Deliverables

- A dated run of the repository Python-bootstrapper's complete demo matrix reporting `10/10 passed`.
- A dated native exact-plan direct-Colima lane proving acquisition, conflict refusal, and cleanup.
- A terminal ownership audit and a covers digest matching the tree both lanes exercised.

#### Validation

**2026-09-09 — passed.** Both lanes ran on native arm64 macOS 26.6.2 (build 25G83), with Lima 2.1.2,
Colima 0.10.3, kind 0.31.0, GHC 9.12.4, Cabal 3.16.1.0, Python 3.14.3, and Poetry 2.3.2.

The demo began without `.build`, `.hostbootstrap`, `.test_data`, `.data`, generated sibling config,
Lima instance, or accelerator process. From the repository root,
`poetry run hostbootstrap run --project-root demo test init` built the host-native binary and wrote its
sibling test config. The Python module resolved to this checkout's `hostbootstrap/` package.

`poetry run hostbootstrap run --project-root demo test run all` reported **10/10 passed**, with exit 0,
in **6,801.62 seconds (1 hour 53 minutes 22 seconds)**, starting at 12:40:05 UTC. This exceeds the
60–80 minute planning envelope; the initial cold host-native build is additional. Both `hello-world`
(`run-26ffba3bd2610`) and `hello-universe` (`run-2731778d2db60`) passed `pristine-bootstrap`,
`web-build`, `e2e-tabs`, `registry-persistence`, and `durable-readback`. The matrix completed four fresh
Lima bring-ups and four destroys, including one same-run durable reconstruction per variant, with no
`BROKEN`, `LEAKED`, or `FAILED` row. Each image completed its in-container check-code and export
verification; both variants exercised the host Metal daemon through their end-to-end assertions.

Every fresh guest pulled published base digest
`sha256:3634916e85b1fda411ae671a4bca2f72745e0bd106e2e9efebccc25415e0bc49`.
The derived image digests, in generation order, were:

| Variant | Generation | Derived image digest |
|---|---|---|
| `hello-world` | Initial | `sha256:95d4d6ca5259bf802710947c55b8294c56eab040c9dc7c3d1ccf138da8c5ff2a` |
| `hello-world` | Durable reconstruction | `sha256:40cd65ee7a98c2f61cac61c88db137d19c665578342f405443cdd7363bcec5f2` |
| `hello-universe` | Initial | `sha256:70b3a02e683f650357a170978b074fef82fb89c32b8e5a5afef3668fda95176a` |
| `hello-universe` | Durable reconstruction | `sha256:46d4e1c75198fd0f71e31f032c4334be20b95c7987bcaa47bc9d44fbe4aab271` |

The terminal audit confirmed both protected leases encode `closed` (epochs 4 and 8); no project mode,
generated-config, or data-root record remains. The generated `.build/hostbootstrap-demo.dhall` is absent;
the test config and five installed identity artifacts remain. `.test_data` is preserved and empty,
`.data` retains its initial absent state, no accelerator process or Lima instance remains, and the ambient
Docker engine has no containers. The Colima `default` (Running) and `incus` (Stopped) JSON listings and
Docker context listing are byte-identical to preflight, with `colima` still selected.

From `core/`,
`HOSTBOOTSTRAP_COLIMA_LIVE=1 cabal test hostbootstrap-core-test --ghc-options=-Werror --test-options='--pattern Colima' --test-show-details=direct`
passed **33/33** in **41.51 seconds**. The live case took 38.18 seconds, derived profile `h-c2a539`,
refused the incompatible same-name acquisition, and reported exact profile/context/data cleanup with
ambient `default` unchanged. No managed `h-*` profile remains. The 31-file covers measurement matched
before and after both lanes; the dated run retains that original digest. That measurement spans the
eight-root Apple provider scope Sprint 26.6 lists (`AppleMetal`, Colima, Lima, the provider modules, and
`internal/effect`), not the 25-root host-portable scope the header declares from Sprint 26.7 on.

The supporting native macOS static gate also passed: `cabal build all --ghc-options=-Werror` and
`cabal test all --ghc-options=-Werror --test-show-details=direct` from `core/`, with **2,497/2,497**
core cases in 391.11 seconds (401.70 seconds including component work). The provider-live component
compiled and reported its declared `Unsupported: provider-live not requested` disposition; this is no
claim of Linux provider acceptance. From the repository root, the Python code check passed and the
Python suite passed **235/235** in 1.56 seconds.

The closing `DocValidatorSpec` gate passed **5/5**, checking governed-document conformance, phase/index
status harmony, and the recorded evidence against the tree. `git diff --check` passed.

#### Remaining Work

None. Both live lanes, the terminal audit, and the matching evidence measurement are complete.

### Sprint 26.5: The Apple Silicon acceptance against the current tree [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: apple-silicon
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

This phase's evidence covers the host-portable tree, so ordinary source change expires its claim —
which § G names as the expected state for an acceptance phase between runs rather than as an unclosed
phase. The claim is re-established by running the gate on an Apple Silicon host, not by re-recording a digest
over a tree nothing re-tested. That machine also carries the macOS gate host and an arm64 Linux gate host.

#### Deliverables

- The phase's declared gate is re-run in full on the hardware it declares.
- A gate-evidence row records the date, the gate host, the command as run, and the result.
- The row names which program ran where two share a name, and prefers an invocation against the tree over a separately installed one.
- The covers digest is re-measured over this phase's own paths and recorded.
- Every cell this hardware can produce is recorded by this phase on the one machine, so no second machine is owed.

#### Validation

On 2026-09-16, the complete declared gate passes on `MacBookPro`, native arm64 macOS 26.6.2 (build 25G83),
Apple M1 Max with 64 GiB memory, GHC 9.12.4, Cabal 3.16.1.0, Python 3.14.3, Poetry 2.3.2,
Lima 2.1.2, and Colima 0.10.3. Preflight finds no demo `.build`, `.hostbootstrap`, `.test_data`,
`.data`, Lima instance, demo process, or ambient Docker container. The ambient Docker context is
`colima`; the `default` Colima profile is Running at 9 CPUs, 32 GiB memory, and 512 GiB disk,
and the `incus` profile is Stopped at 2 CPUs, 2 GiB memory, and 100 GiB disk.

The repository Poetry environment is installed from `pyproject.toml`, and the imported Python package
resolves to this checkout. The repository bootstrapper's
`poetry run hostbootstrap run --project-root demo test init` passes in 1,147.48 seconds,
including its cold host-native build, and writes the sibling test config. Its SHA-256 is
`8a88f68edd459803fe6ffa8a60cabc4615fea91ce489842a6ba798fbab43136b` before and after the matrix.

The focused live lane passes from `core/` with
`HOSTBOOTSTRAP_COLIMA_LIVE=1 cabal test hostbootstrap-core-test --test-options='--pattern Colima' --test-show-details=direct`:
33/33 cases in 40.31 seconds (132.39 seconds including test compilation). Its native case takes
36.99 seconds, derives exact profile `h-f3b022`, refuses the incompatible same-name acquisition,
and confirms exact profile/context/data cleanup with the ambient default unchanged.

Supporting native checks pass: `cabal build all` from `core/` in 199.40 seconds,
`poetry run python -m hostbootstrap.check_code`, and
`poetry run python -m hostbootstrap.test_all` at 251/251 in 1.71 seconds. The complete
`cabal test all --test-show-details=direct` from `core/` passes 2,546/2,546 in 381.88 seconds
(391.90 seconds including component work), including the documentation validator. The provider-live
component builds and reports its declared no-request `Unsupported` result.

The repository bootstrapper's `poetry run hostbootstrap run --project-root demo test run all`
starts at 13:25:19 UTC and exits 0 with **10/10 passed** in 7,066.79 seconds (1 h 57 min 46.79 s).
Each variant passes `pristine-bootstrap`, `web-build`, `e2e-tabs`, `registry-persistence`, and
`durable-readback`, including its same-run guest destruction and durable reconstruction.
The first guest's measured allocation matches the declared 6 CPUs, 10 GiB memory, and 80 GiB disk,
with the exact run's writable durable share. All four fresh guests pull published CPU/arm64 base
`sha256:3634916e85b1fda411ae671a4bca2f72745e0bd106e2e9efebccc25415e0bc49`.
Each completes its host-native bootstrap, derived-image gate, and export verification, then starts
MinIO, the registry, the web service, and the host-native accelerator daemon.

| Variant and run | First image | Image after durable reconstruction |
|---|---|---|
| `hello-world`, `run-3efb3a560f8` | `sha256:98db091f15c7cce1e4c5cc562be119c2625a1eac0f28cda3616aa9b447562aab` | `sha256:e6fa8eb7d03f8aa138c4a439f400aa4d8dac9d761e6f92ff3c790183d7ea97a6` |
| `hello-universe`, `run-7625e8580c8` | `sha256:5f6b0d72901c0d874e448d18fe2a89e7ff3d414fd190d8c7b1d8de514867867a` | `sha256:40b846a5369a681be8b0b72a7e78fa7bdc7cf07c92502ff6b37ecd696c41ec95` |

The terminal audit at 15:23 UTC confirms both run leases Closed (epochs 4 and 8), both profiles
Available, and no run config, data-root, or mode ownership records. The sibling production config
is absent, `.test_data` is empty, and `.data` remains absent. No Lima instance or demo process
remains. The ambient Docker context, both Colima profiles and their budgets, and empty ambient
container set match preflight; the focused lane's temporary Colima profile is absent.

The post-run measurement of the 31 covered files matches the pre-run measurement and the original
`d0f43dfbf6dc47459720e424ceb7ca73855905990313b028c10cc47c9bdd3ca2`. No covered source changes
were needed. Those 31 files are the eight-root Apple provider scope Sprint 26.6 lists, the covers set this
visit measures; the 25-root host-portable scope the Objective describes is first measured on Apple in
Sprint 26.7.
After closure, `cabal test hostbootstrap-core-test --test-options='--pattern DocValidatorSpec' --test-show-details=direct`
passes 11/11 in 2.77 seconds, checking status harmony, governed documentation, and the recorded
evidence against the tree. `git diff --check` passes.

#### Remaining Work

None.

### Sprint 26.6: Revalidate Apple Silicon against the portable S3 store [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: apple-silicon
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Run this phase's declared Apple Silicon gate after the worked-demo phase closes
on the portable S3 store, so the acceptance result covers the current consumer.

#### Deliverables

- The full `10/10` matrix and focused direct-Colima lane pass on Apple Silicon.
- Terminal ownership, ambient-state restoration, and covered-source digest are recorded.
- The host daemon's claim primitives under the daemon's exact key behave as designed after the holder is
  killed with `SIGKILL` on the Darwin kernel, shown by a native process probe: the OS-held exclusive entry
  releases to a successor, while the compare-and-swapped owner record survives, refuses an `ExpectAbsent`
  overwrite, and is removed only by a delete guarded by its observed version. No live daemon is killed; the
  live kill-and-restart is Sprint 26.8.

#### Validation

**2026-10-14 — passed.** The complete declared gate passes on `MacBookPro`, native arm64 macOS 26.6.2
(build 25G83), Apple M1 Max with 64 GiB memory, GHC 9.12.4, Cabal 3.16.1.0, Python 3.14.3, Poetry 2.3.2,
Lima 2.1.2, Colima 0.10.3, and kind 0.31.0. Preflight at 13:17 UTC finds no demo `.build`, `.hostbootstrap`,
`.test_data`, `.data`, Lima instance, or demo process. The ambient Docker context is `colima`; the `default`
Colima profile is Running at 9 CPUs, 32 GiB memory, and 512 GiB disk, the `incus` profile is Stopped at 2 CPUs,
2 GiB memory, and 100 GiB disk, and the ambient engine holds one exited container and its image set from
unrelated work. Those listings, the registry-credential file's hash, and the empty Lima instance list are
recorded in a snapshot that the terminal audit compares byte for byte.

The repository Poetry environment is installed from `pyproject.toml`, the imported Python package resolves to
this checkout, and `doctor` reports `substrate: apple-silicon (arm64)` with every prerequisite satisfied. The
repository bootstrapper's `poetry run hostbootstrap run --project-root demo test init` passes in
1,138.13 seconds, including its cold host-native build, and writes the sibling test config declaring 6 CPUs,
10 GiB memory, 80 GiB storage, and both stable variants. Its SHA-256 is
`8a88f68edd459803fe6ffa8a60cabc4615fea91ce489842a6ba798fbab43136b` before and after the matrix.

The focused live lane passes from `core/` with
`HOSTBOOTSTRAP_COLIMA_LIVE=1 cabal test hostbootstrap-core-test --test-options='--pattern Colima' --test-show-details=direct`:
33/33 cases in 44.99 seconds (48.58 seconds for the whole command). Its native case takes 41.39 seconds,
derives exact profile `h-5fc3ad`, refuses the incompatible same-name acquisition, never activates the shared
`default` profile, and confirms exact profile, context, and data cleanup. The ambient snapshot taken afterwards
is byte-identical to the one taken before, and no `h-*` profile or context remains.

Supporting native checks pass. From `core/`, `cabal build all` takes 143.35 seconds and
`cabal test all --test-show-details=direct --test-options=--hide-successes` passes 2,552/2,552 in 451.44 seconds
(550.15 seconds for the whole command), including the documentation validator. From `demo/`,
`cabal test all -j1 --test-show-details=direct --test-options=--hide-successes` passes 151/151 demo cases in
5.44 seconds and 2,552/2,552 core cases in 445.86 seconds (700.28 seconds for the whole command). From the
repository root, `poetry run python -m hostbootstrap.check_code` passes and
`poetry run python -m hostbootstrap.test_all` passes 251/251 in 1.63 seconds. Both Cabal workspaces run the
provider-live component to its declared no-request `Unsupported` result, and the core suite reports its
direct-Colima lane as not requested whenever the opt-in is absent.

The repository bootstrapper's `poetry run hostbootstrap run --project-root demo test run all` starts at
13:36:40 UTC and exits 0 with **10/10 passed** in 7,038.97 seconds (1 h 57 min 18.97 s). This exceeds the
60–80 minute planning envelope as the 2026-09-09 and 2026-09-16 runs did, and the cold host-native build is
additional. Both `hello-world` (`run-213d587d67d20`) and `hello-universe` (`run-2170646c59da0`) pass
`pristine-bootstrap`, `web-build`, `e2e-tabs`, `registry-persistence`, and `durable-readback`, including each
variant's same-run guest destruction and durable reconstruction. The matrix completes four Lima bring-ups and
four destroys, with no `BROKEN`, `LEAKED`, `FAILED`, or `REFUSED` row and none of the extra teardown, data-root,
generated-config, or mode-close rows that report a failed cleanup. During the first generation `limactl list`
reports the guest at the declared 6 CPUs, 10 GiB memory, and 80 GiB disk (`vz`, aarch64). Each of the four
`project destroy` calls reports `starting hostbootstrap-demo-vm so its retained children can be reached` before
it deletes the guest, and the terminal audit below finds nothing retained, which is the Lima-branch
confirmation that [Sprint 24.46](phase-24-worked-demo.md) assigns to this acceptance.

All four fresh guests pull published CPU/arm64 base
`sha256:3634916e85b1fda411ae671a4bca2f72745e0bd106e2e9efebccc25415e0bc49` with the forwarded Docker Hub
credential, complete the host-native bootstrap and the derived-image build whose in-image code check runs as
part of it, and verify the exported runtime, config, public keys, and web bundle. Each then brings up the
VersityGW S3 store with its `registry` bucket present, the in-cluster registry, the web service, and the
host-native accelerator daemon (pids 83523, 26453, 67982, and 10179). The VersityGW store, which earlier
records exercise only on x86_64, therefore reaches readiness and carries the registry on arm64 in four Lima
guests. The base digest equals the one the earlier Apple visits record: the published arm64 base predates the
base Dockerfile's 2026-09-14 change, which the plan records as republished for the amd64 flavors only, so this
visit exercises that arm64 publication as it stands against the current tree. Republishing it is a
separate registry push, which agents perform as the rebuild → republish → pull rule requires.

| Variant and run | Pushed manifest digest | After durable reconstruction |
|---|---|---|
| `hello-world`, `run-213d587d67d20` | `sha256:fc5b7ec3d8fd91b220b7853c8be31b61ce7ac9a3d6877317b29f86f87ffd615e` | `sha256:645df7bcf534bc2ccccbc120642fed529d49f2431c9dae24db5df10f148e0ae4` |
| `hello-universe`, `run-2170646c59da0` | `sha256:b36de67ba7b141d9c6d34fa8d26eb48d9362556f31490528d561241d3b0d9965` | `sha256:858ef38a7db1337450ac1d0679cb87494b209a20b199b12c1cbec53c03589654` |

The terminal audit at 15:34 UTC confirms both protected leases encode `closed` (epochs 4 and 8) and both
profiles `available`; no project mode, generated-config, or data-root record remains. The generated
`.build/hostbootstrap-demo.dhall` is absent; the test config at its exact hash and the five installed identity
artifacts remain. `.test_data` is preserved and empty, `.data` retains its initial absent state, and no
accelerator process, witness file, or ownership claim, no Lima instance, and no demo process remains. The
ambient Docker context (`colima` still selected), both Colima profiles and their budgets, the ambient container
and image sets, the registry-credential file's hash, and the Lima listing are byte-identical to the preflight
snapshot, and no lane or run leftover (profile, context, isolated home, or stage tarball) survives.

A separate native macOS process probe compiles `core/hostbootstrap-core/internal/ownership/HostBootstrap/Protected.hs`
from this tree, byte-identical to the file this phase's covers digest now measures, and uses the daemon's exact
`hostbootstrap-demo.accelerator.owner` key and `hostbootstrap-demo/accelerator-daemon\n` payload in a temporary
protected store. A live holder that has published the ownership claim with `ExpectAbsent` excludes a competing
entry. After `SIGKILL` ends the holder without running its bracket finalizer, a successor in a fresh process
acquires the entry immediately, observes the unchanged store identity and owner bytes, is refused an
`ExpectAbsent` overwrite, and removes the owner with a delete guarded by the version it observed. All assertions
pass and no probe process survives. This is evidence for the native claim primitives the host daemon uses,
which the demo suite (151/151 above) separately pins as the daemon's claim implementations. It does not claim
that a live daemon was killed during the matrix.

The 31 covered files measure `d0f43dfbf6dc47459720e424ceb7ca73855905990313b028c10cc47c9bdd3ca2` before the
static legs, before the matrix, and after both lanes and the audit, matching the original digest below; no
covered source change was needed.
After closure, `cabal test hostbootstrap-core-test --test-options='--pattern DocValidatorSpec' --test-show-details=direct`
passes 11/11 in 3.03 seconds, checking status harmony, governed documentation, and the recorded evidence
against the tree. `git diff --check` passes.

The 2026-10-14 pass retains its original eight-root, 31-file evidence scope: `core/hostbootstrap-core/src/HostBootstrap/Ensure/AppleMetal.hs` `core/hostbootstrap-core/src/HostBootstrap/Ensure/Colima.hs` `core/hostbootstrap-core/src/HostBootstrap/Ensure/Colima` `core/hostbootstrap-core/src/HostBootstrap/Ensure/Lima.hs` `core/hostbootstrap-core/src/HostBootstrap/Lima.hs` `core/hostbootstrap-core/internal/colima-backend` `core/hostbootstrap-core/src/HostBootstrap/Substrate/Provider` `core/hostbootstrap-core/internal/effect`.
Its dated result and original digest remain evidence for that source, without restamping:

- 2026-10-14 ; `MacBookPro`, arm64 macOS 26.6.2 (build 25G83), Apple M1 Max,
  Lima 2.1.2, Colima 0.10.3, kind 0.31.0, GHC 9.12.4, Cabal 3.16.1.0, Python 3.14.3, Poetry 2.3.2 ;
  repository Python bootstrapper `poetry run hostbootstrap run --project-root demo test init` then
  `poetry run hostbootstrap run --project-root demo test run all` from the repository root, plus
  `HOSTBOOTSTRAP_COLIMA_LIVE=1 cabal test hostbootstrap-core-test --test-options='--pattern Colima' --test-show-details=direct`
  from `core/` ; pass ; covers d0f43dfbf6dc47459720e424ceb7ca73855905990313b028c10cc47c9bdd3ca2

Sprint 26.7 owns revalidation after the subsequent shared teardown-observer correction and expansion
of the evidence scope; these dated Apple results remain intact.

#### Remaining Work

None. Both live lanes, the terminal audit, and the matching evidence measurement are complete.

### Sprint 26.7: Revalidate the corrected teardown against the expanded live scope [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: apple-silicon
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Re-establish Apple Silicon acceptance for the shared terminal observer and provider-projected durable
readback, with both native gate legs measured against the full authored inputs they consume.

#### Deliverables

- The complete `10/10` Apple matrix and focused direct-Colima lane pass with the corrected observer.
- Terminal ownership and ambient-state restoration are audited, and both gate legs record the fresh
  845-file covers digest without replacing the earlier runs' scopes or hashes.
- The affected CPU/arm64 base is rebuilt, published, and pulled on a native arm64 host before the matrix,
  settling the Dockerfile/publication drift recorded in Sprint 26.6; its pulled digest is recorded.

#### Validation

**2026-10-20 — both native gate legs pass.**
The complete repository Python-bootstrapper
`poetry run hostbootstrap run --project-root demo test run all` runs on native `MacBookPro`,
arm64 macOS 26.6.2 (build 25G83), Apple M1 Max/64 GiB, GHC 9.12.4, Cabal 3.16.1.0,
Poetry 2.3.2, Python 3.14.3, and Lima 2.1.2. This narrative records no separate Colima version
observation; the Colima 0.10.3 in the header's 2026-10-20 row is the version the 2026-10-16 entry
below records on this host. It runs 17:49:19–20:07:19 UTC,
exits 0 in 8,280.90 seconds, and reports **10/10 passed**. Both variants pass all five
cases, including Metal arithmetic/backend/source-fingerprint assertions and durable
same-run destroy/recreate readback. Phase 24 validates its complete gate first; this
unchanged-source run also supplies the Apple matrix leg under this phase's own scope.

The 25-root, 845-file source scope is independently measured before staging, in all five
actual guests (Production plus four Harness generations), and after the matrix at
`ecf6b4522ebbd983f3f702fe6b95e14c7d1c3843811b7fb0c781b3a5a094d0e7`.
Sprint 24.50 records each fresh machine/image identity and both independent restart-gap
proofs, where each exact marker retains its inode, bytes, and hash before the recreated
application exists. All guests use native VZ/aarch64 with the declared 6 CPUs, 10 GiB memory,
and 80 GiB disk. The host has 652 GiB free before the matrix. Each guest explicitly pulls
the published CPU/arm64 base
`sha256:c5bedce2f8cc9bcdc82d46eedfda9bb10bbb2837b64d59258a777a18988590cf`.
Phase 23's publication inputs remain unchanged at `01f1270d3cbc657325290f425e77e9492fa6ceef4e577a69891a2d1450e065b0`;
the previous native build-and-push prerequisite remains satisfied without a new publication.

The independent 20:07:38 UTC terminal audit passes: both actual Harness leases are Closed
at version 6, epochs 7 and 11; profiles are Available at version 3, epochs 6 and 10.
No mode/config/data-root ownership, generated sibling config, VM/directory, daemon claim/
witness, or native owned process remains; `.test_data` exists empty. Persisted Harness
journals remain Open at version 1 with Idle coordinators, separately from the final Closed
leases. The complete Production data tree and terminal records, post-Production executable,
all five identities, and operator test config are unchanged. Ambient Colima `default`, its
budget/configuration, Docker context, 38 container identities, 11 image entries, and
credential-configuration hashes match the fresh pre-live baseline. All three owned observers
stop cleanly at 20:08:08 UTC. The 2026-10-17 lane below
retains its original date and source provenance.

After Phase 24's closing native `DocValidatorSpec` passes 11/11 at 20:14:47 UTC,
the separate opted-in native command
`HOSTBOOTSTRAP_COLIMA_LIVE=1 cabal test hostbootstrap-core-test --test-options='--pattern Colima' --test-show-details=direct`
runs from `core/` at 20:15:06–20:16:16 UTC. It exits 0 in 70.02 seconds, with
**33/33 passed** in 65.71 seconds; its actual live case takes 61.74 seconds. Exact profile
`h-05493d` is acquired, the conflicting plan is refused, and its profile/context/data are
cleaned without activating the shared default. The independent 20:16:31 UTC post-Colima
audit confirms its profile/Lima directories are absent and contexts contain only `colima`
and `default`. Ambient default profile, budget, configuration/credential hashes, Docker
context, all 38 container identities, and all 11 image entries are unchanged. All 379
protected records are enumerated; terminal authority, complete Production tree, installed
artifacts, operator test config, and absence of ephemeral project state remain unchanged.
The post-Colima 25-root/845-file measurement still matches
`ecf6b4522ebbd983f3f702fe6b95e14c7d1c3843811b7fb0c781b3a5a094d0e7`.

**2026-10-17 — native Apple attempt failed (superseded by the 2026-10-20 pass).** `MacBookPro`, arm64 macOS 26.6.2
(build 25G83), Apple M1 Max, GHC 9.12.4, Cabal 3.16.1.0, Poetry 2.3.2, and
repository-venv Python 3.14.3. `poetry run hostbootstrap doctor` passes. Before bootstrap,
all four demo state roots and the Lima listing are absent/empty. Ambient Colima profiles,
Docker context, containers/images, and configuration hashes are captured without credential
contents. The 25-root, 845-file live scope measures
`08d45edf2e1b616834a61ccf12783a8f04c84589c9a40f4f20eeff2f9099ee96`;
the publication scope remains `01f1270d3cbc657325290f425e77e9492fa6ceef4e577a69891a2d1450e065b0`.
Explicit `docker pull docker.io/tuee22/hostbootstrap:basecontainer-cpu-arm64` returns the
published digest `sha256:c5bedce2f8cc9bcdc82d46eedfda9bb10bbb2837b64d59258a777a18988590cf`.
The existing dated build-and-push prerequisite therefore remains satisfied. Python code
checks pass, and the supported Python runner passes 251/251 in 2.24 seconds. Native `cabal build all` passes. Plain `cabal test all` from `core/` passes
2,552/2,552 in 640.66 seconds (810.93 seconds including component compilation).
The opted-in native Colima command above then passes 33/33 in 57.78 seconds (64.24 seconds
for the command), deriving isolated profile `h-5badba`, refusing the conflict, and proving
exact profile/context/data cleanup with ambient `default` unchanged. The standalone
`test init` passes after approximately 29 minutes of cold host-native bootstrap. Binary,
operator test config, and five installed identity artifacts are fingerprinted for the closing
comparison. The complete matrix starts at 16:36:49 UTC against the unchanged 845-file source
scope. It exits 1 at 16:39:02 UTC after 133.16 seconds with **0/12 passed**. Run
`run-3096b80fd8548` (`hello-world`) refuses the declared 80-GiB disk budget against 29 GiB
free before provider creation. Its five cases are `BROKEN`; two additional `LEAKED?` rows report
unsettled teardown and mode close; all five `hello-universe` cases are `REFUSED` because prior
variant ownership is unresolved. No derived project image or accelerator computation is validated.

Reverse reachability creates a default 4-CPU/4-GiB/100-GiB Lima guest after the capacity refusal.
The guest has neither `/usr/local/bin/hostbootstrap-demo` nor the durable alias, so child teardown
refuses and the protected mode-close attempt reports broker generation 2 versus recorded 1.
The confirmed absent-provider reverse defect is owned by Sprint 24.46; the generation refusal
is recorded as an observed consequence, without claiming a separately diagnosed kernel defect.
After independently establishing that the guest was created by this exact attempt and carries
no project binary or durable alias, `limactl stop --force hostbootstrap-demo-vm` and
`limactl delete --force hostbootstrap-demo-vm` remove only that guest at 16:39–16:40 UTC.

The operator test config and installed identities are preserved. Generated sibling config and
`.data` are absent; `.test_data` is empty, and no accelerator daemon was launched. The protected
store retains `lease.hostbootstrap-demo.run-3096b80fd8548` at record version 3, Bound epoch 2;
`mode.hostbootstrap-demo` at version 2, Harness epoch 2; and the consumed profile at version 2,
epoch 1. These records are retained for supported recovery. There is no standalone sweep-only
Harness command; the next selected `test run` attempts recovery before allocating a new run.
No terminal ownership pass or Apple phase closure is claimed.

The read-only post-attempt audit confirms the installed binary, test config, and all five
identity artifacts match the post-init snapshot, including SHA-256, device/inode, owner,
mode, size, and modification/change timestamps. Both ambient Colima profile states and
budgets, the Docker context, and profile/credential-configuration hashes match preflight.
No Lima instance remains after the exact guest deletion at 16:40:09 UTC. Fresh nonblocking
exclusive opens of the protected-store and run-liveness locks succeed; the retained mode is
protected state, with no live owning process. Both live-source
measurements remain `08d45edf2e1b616834a61ccf12783a8f04c84589c9a40f4f20eeff2f9099ee96`;
this unchanged-source observation does not convert the failed matrix into acceptance.

No dated entry in this plan records a selected `test run` between this attempt and the 2026-10-20 pass,
or how the retained `run-3096b80fd8548` lease, the Harness mode, and the consumed profile leave the
protected store: the 2026-10-20 visit (Sprint 24.50) begins with `.hostbootstrap` absent. This phase
therefore claims no Apple confirmation that the next selected `test run` recovers a capacity-refused,
Bound Harness lease and its mode; that recovery is a baseline recovery and harness contract, not one of
the behaviours this phase lists.

On 2026-10-16, after the pass below, the shared assertion-frame durable-root adoption expires that Apple
completion evidence. The 25-root, 845-file source then measures
`08d45edf2e1b616834a61ccf12783a8f04c84589c9a40f4f20eeff2f9099ee96`.
This is a source measurement, with no new native Apple gate pass. The native Linux CPU and
NVIDIA observations cannot supply either native Apple gate leg.

The 2026-10-16 native Apple pass retains its actual commands and source provenance:

-  2026-10-16 ; `MacBookPro`, native arm64 macOS 26.6.2 (build 25G83),
Apple M1 Max, 64 GiB memory, Lima 2.1.2, Colima 0.10.3, GHC 9.12.4, Cabal 3.16.1.0,
Python 3.14.3, Poetry 2.3.2 ; repository Python-bootstrapper
`poetry run hostbootstrap run --project-root demo test run all` from the repository root reporting
`10/10 passed`, plus `HOSTBOOTSTRAP_COLIMA_LIVE=1 cabal test hostbootstrap-core-test --test-options='--pattern Colima' --test-show-details=direct`
from `core/` reporting `33/33 passed`, followed by terminal ownership, Production-data preservation,
ambient-state, and source-digest audits ; pass ;
covers 8f51333e732dca9ab234aaad99eec0a4856afa15b4c95835d18115381b11f582

**2026-10-16 — passed.** Both declared legs run on `MacBookPro`, native arm64 macOS 26.6.2
(build 25G83), Apple M1 Max with 64 GiB memory, GHC 9.12.4, Cabal 3.16.1.0, Python 3.14.3,
Poetry 2.3.2, Lima 2.1.2, and Colima 0.10.3. Phase 24 closes first, after its full gate and an
11/11 closing `DocValidatorSpec` pass. Its complete Apple matrix supplies this phase's matrix leg
against identical covered source; the separate opted-in Colima leg follows that closure.

The live gate's 25 evidence roots contain 845 files: the core and consumer components compiled by
in-image `check-code`, package/project and bootstrap metadata, authored chart, browser and SPA
inputs, and style and Docker-context contracts. The core test root includes `ColimaSpec.hs`, its
registration, and fixture helpers. Generated bridges, caches, runtime state, and external toolchains
remain outside this authored-source set. Before the matrix, after it, and after Colima, the scope
measures `8f51333e732dca9ab234aaad99eec0a4856afa15b4c95835d18115381b11f582`.
The 2026-10-15 measurement
`cb608a90e5ca585ddd064cfc69010e02283159d44c926bda4b273a8bb8f3e10b` retains its source
provenance; the current measurement includes the minimal formatting and conditional-pragma work
validated in Sprints 24.49a and 24.49b.

The combined visit begins with no demo `.build`, `.hostbootstrap`, `.test_data`, `.data`, generated
config, or Lima instance. Production init/up/down/destroy passes before Harness initialization.
Only the verified generated Production sibling config is removed between the two scopes; installed
identities, terminal protected records, and the complete Production `.data` tree remain intact.
The combined-visit procedure is documented in `documents/operations/demo_runbook.md`.

The CPU/arm64 publication prerequisite passes at 15:14 UTC through the canonical repository command
`poetry run hostbootstrap base build-and-push --flavor cpu --arch arm64`, including source preflight,
native build, local-image consumer smoke, publication, explicit pull, and pulled-image consumer
smoke. The affected rolling tag is `docker.io/tuee22/hostbootstrap:basecontainer-cpu-arm64`.
Its pulled digest is
`docker.io/tuee22/hostbootstrap@sha256:c5bedce2f8cc9bcdc82d46eedfda9bb10bbb2837b64d59258a777a18988590cf`.
Every fresh demo guest pulls that digest.

From the repository root,
`poetry run hostbootstrap run --project-root demo test init` passes, then
`poetry run hostbootstrap run --project-root demo test run all` exits 0 with **10/10 passed**,
approximately 15:51–17:59 UTC (about 129 minutes). This exceeds the 60–80 minute planning envelope.
`hello-world` (`run-2b855a179ead0`) and `hello-universe` (`run-2bbd549fc29c0`) each pass
`pristine-bootstrap`, `web-build`, `e2e-tabs`, `registry-persistence`, and `durable-readback`.
The matrix completes four fresh native Lima VZ/aarch64 bring-ups and four terminal destroys,
including each variant's same-run durable reconstruction. Each guest has 6 CPUs, 10 GiB memory,
and 80 GiB disk and completes native bootstrap, in-image code check, and export verification.
Sprint 24.50 records all four observed machine IDs and derived-image SHA-256 identities.

Both variants' `e2e-tabs` assertions reach the host Swift/Metal worker through the browser, API, and
CBOR WebSocket: `1.5 + 2.25` returns `3.75`, the backend is `apple-metal`, the returned source
fingerprint has 16 hexadecimal characters, and `16777216 + 1` has the expected Float32 rounding.
These arithmetic assertions run once per variant. Daemon readiness alone is not computation
evidence; no physical GPU registry identity or compiled-worker binary hash is claimed.
The earlier dated native killed-holder probe in Sprint 26.6 retains its original scope.

From `core/`,
`HOSTBOOTSTRAP_COLIMA_LIVE=1 cabal test hostbootstrap-core-test --test-options='--pattern Colima' --test-show-details=direct`
passes **33/33 in 42.68 seconds**. The native case takes **39.15 seconds**, derives exact isolated
profile `h-50d4ef`, acquires and settles it, obtains the routed Docker server version, refuses the
incompatible same-name plan as `Conflict`, and confirms exact profile/context/data cleanup without
activating ambient `default`. This is the opted-in live lane, not its no-request refusal case.

The terminal audit confirms both Harness leases are Closed: version 6 at epochs 7 and 11, with
Available profiles at epochs 6 and 10. No mode, generated-config, or data-root ownership
record remains; the generated Production sibling config is absent and `.test_data` is preserved
and empty. No demo accelerator process, live daemon ownership/PID/readiness/output artifact, or
Lima instance remains. Production's closed lease, terminal root, and closed journal remain intact.
The entire Production `.data` fingerprint is unchanged from terminal Production teardown:
`4b1bb49a369f2ce3680822979fdbe2c1994b9a5e29763e6ab95fd11a5d0504b8`, covering 39 entries,
24 regular files, 10,508 file bytes, and no symlinks. The installed binary, test config, and all five
identity artifacts retain their audited identities and modes. Sprint 24.50 records the full audit.

After Colima, the ambient Docker context remains `colima`; the `default` profile remains Running
at 9 CPUs, 32 GiB memory, and 512 GiB disk, and `incus` remains Stopped at 2 CPUs, 2 GiB memory,
and 100 GiB disk. Both profile configuration hashes and the Docker credential-configuration hash
match preflight. Unrelated ambient workloads are preserved. The separately owned arm64 Linux
static-gate container belongs to the same visit's gate-host evidence, not the demo lifecycle.

The supporting native host static gate passes in full, including the demo workspace leg and both
Python commands. The finalized core refresh passes 2,552/2,552 in 453.84 seconds; the demo target
passes 159/159 in 5.45 seconds; the final Python runner passes 251/251 in 1.89 seconds.
These static runs establish their own gate hosts, not additional substrate claims.
The earlier Apple visits retain their original dates, source scopes, commands, and digests.
The post-Colima read-only audit at 18:04 UTC independently confirms the same Production-data,
installed-identity, test-config, terminal-record, process, and Lima results. The closing native
`DocValidatorSpec` passes 11/11 in 3.13 seconds; `git diff --check` passes.

The earlier 2026-09-16 Apple pass retains its original narrower scope: `core/hostbootstrap-core/src/HostBootstrap/Ensure/AppleMetal.hs` `core/hostbootstrap-core/src/HostBootstrap/Ensure/Colima.hs` `core/hostbootstrap-core/src/HostBootstrap/Ensure/Colima` `core/hostbootstrap-core/src/HostBootstrap/Ensure/Lima.hs` `core/hostbootstrap-core/src/HostBootstrap/Lima.hs` `core/hostbootstrap-core/internal/colima-backend` `core/hostbootstrap-core/src/HostBootstrap/Substrate/Provider` `core/hostbootstrap-core/internal/effect`.
Its dated result and original digest are preserved without restamping:

- 2026-09-16 ; `MacBookPro`, arm64 macOS 26.6.2 (build 25G83), Apple M1 Max,
  Lima 2.1.2, Colima 0.10.3, GHC 9.12.4, Cabal 3.16.1.0, Python 3.14.3, Poetry 2.3.2 ;
  repository Python bootstrapper `poetry run hostbootstrap run --project-root demo test run all`
  from the repository root, plus `HOSTBOOTSTRAP_COLIMA_LIVE=1 cabal test hostbootstrap-core-test --test-options='--pattern Colima' --test-show-details=direct`
  from `core/` ; pass ; covers d0f43dfbf6dc47459720e424ceb7ca73855905990313b028c10cc47c9bdd3ca2

#### Remaining Work

None.

### Sprint 26.8: A killed accelerator daemon's claim resolves on the next run on Darwin [Active]

**Status**: Active
**Implementation**: none — this sprint records a run
**Substrates**: apple-silicon
**Contracts checked**: `documents/operations/demo_runbook.md`

#### Objective

Confirm on the Darwin kernel, against a live host accelerator daemon, the kill-and-restart that
[Sprint 24.43](phase-24-worked-demo.md) assigns to the substrate acceptance that declares the host: the state a
hard kill leaves behind is resolved by the next `project up` through `stopHostAcceleratorDaemonUnlocked`, with
no operator deleting protected records by hand. Sprint 26.6's process probe shows only the primitives; this
sprint kills the real daemon and its launcher. The window between `claimHostAcceleratorDaemon` and the pid-file
write cannot be hit from outside the process, so the pid-less owner record left there is pinned by Sprint
24.43's `CommandsSpec` decision table rather than by this run.

#### Deliverables

- Kill point A, the daemon: after Production `project up` reports `accelerator-daemon: host daemon ready`,
  `kill -9` the PID in `demo/.build/accelerator-daemon/hostbootstrap-demo.accelerator.pid`. The next
  `project up` reports the prior lifecycle clear, its identity probe finds the PID dead, it removes the pid
  file, releases the `hostbootstrap-demo.accelerator.owner` record from the protected store in the daemon's
  directory, and launches the daemon under a new PID.
- Kill point B, the launcher: `kill -9` the `project up` process after that pid file exists and before it
  prints the readiness line. The next `project up` stops the surviving daemon (graceful, or forced only when
  its identity still matches), releases the owner record, and launches afresh.
- After each recovery the accelerator addition `1.5 + 2.25` returns `3.75` with backend `apple-metal`, and the
  protected store holds exactly one owner record for the daemon.
- A terminal `project down` then leaves no pid, readiness, shutdown, or output file, no owner record, and no
  process with the daemon's identity.

#### Validation

Closure requires, on an Apple Silicon host against a tree whose Sprint 24.43 work is complete: both kill
points above run, each recorded with its date, host, the killed PID, the successor PID, the `project up` exit
code, the accelerator result, and a read-back of the protected store showing the owner record absent after
`project down`; neither recovery uses `limactl`, `rm`, or a direct protected-store edit. The same machine
re-runs this phase's declared live gate (the matrix and the focused direct-Colima lane), because the source change
Sprint 24.43 makes expires this phase's evidence, and its record names the runtime-assigned loopback port of the host
accelerator listener each variant's daemon dialed alongside that variant's `e2e-tabs` arithmetic result.

#### Remaining Work

- On the Apple Silicon Mac, once Sprint 24.43 closes: run kill point A and kill point B against
  Production `project up` and record each as Validation states.
- On the same machine: run this phase's declared live gate (the `10/10` matrix and the focused direct-Colima lane) and
  its terminal and digest audits, and record the gate-evidence row, including the host accelerator listener's
  runtime-assigned loopback port each variant's daemon dialed.

### Sprint 26.9: Platform journey evidence [Planned]

**Status**: Planned
**Substrates**: apple-silicon
**Contracts checked**: [mutation and gate evidence](../documents/engineering/gate_evidence.md), [web service testing](../documents/engineering/web_service_testing.md).

#### Objective

Admit the exact engine, variant and backend receipts for Apple Silicon/Metal from the unmodified release candidate.

#### Deliverables

A real Apple Silicon run with Metal backend identity, required browser results and observed cleanup tied to this candidate.

#### Validation

Run the phase’s existing full matrix and platform-specific obligations. Match every applicable Chromium, Firefox and WebKit journey to an actual terminal result, real backend/refusal, tool identity and observed cleanup. A CPU-only or wrong-host receipt cannot close the hardware obligation.

#### Remaining Work

Record the real platform campaign and reconcile the complete routed journey roster.

### Sprint 26.10: Gate-host acceptance on macOS and arm64 Linux [Planned]

**Status**: Planned
**Implementation**: none — this sprint records a run
**Substrates**: apple-silicon
**Contracts checked**: [code checks](../documents/engineering/code_check_doctrine.md), [platform testing](../documents/engineering/testing.md).

#### Objective

Record the complete host static gate (§ JJ) passing host-native on the two gate hosts this phase's Apple Silicon Mac
produces: the macOS gate host, which is the Mac itself on arm64, and an arm64 Linux gate host, an aarch64 Ubuntu
container or VM that the same Mac carries through Colima or Lima. The arm64 Linux run fills the `linux-cpu` on arm64
cell of § JJ's coverage matrix and the macOS run fills no cell of its own. A gate host is identified by what it is, so
each run is evidence for its own family and architecture and for no substrate. Both runs, and the standalone
documentation and structural tools beside them, execute on this one machine against the same unchanged covered source,
so no second machine is owed.

#### Deliverables

- On the macOS gate host, `cd core && cabal build all` and all four commands of the host static gate (§ JJ), each from
  the repository root, with the Poetry environment resolved from `pyproject.toml` on that host.
- The same on an arm64 Linux gate host: an init-enabled aarch64 Ubuntu container or VM carried by the Mac, holding the
  working-tree bytes and the real checkout metadata in its own filesystem with no host bind mount, Docker socket, or
  registry credential, and with its Python environment resolved inside it. A container needs a reaping PID 1, which
  Docker's init supplies, for the hard-parent-death case of the Colima suite to observe its grandchild. No project
  ensure or provider step creates this gate host (§ JJ).
- Each run at that host's default open-file limit, with the soft limit recorded in its row.
  [Sprint 25.31](phase-25-documentation-reconciliation.md) makes the test sources read strictly; this sprint records
  the run that holds them to that limit.
- Each run's total differs from another family's only through conditions the suites declare, every conditional test
  group meets its declared case count, no case is skipped, and the § JJ absence guards are non-vacuous on that family.
- The standalone documentation and structural quality tools (the documentation checker, the source inventory and the
  readability check of the shared quality package) built and run natively on both gate hosts, one receipt per host
  naming the actual compiler, source selection, platform branches, and checker and policy identity.
- This phase's covers digest measured before and after each run, so each row names the tree it tested.
- One dated gate-evidence row per gate host, recording its family, architecture and machine, the toolchain versions,
  each command as run with its total and duration, and the measured digest.

#### Validation

Run on the Apple Silicon Mac this phase declares: the macOS run natively on the Mac and the arm64 Linux run inside the
container or VM it carries, with no second machine. Per host, record the OS version, the toolchain versions, each
command with its total and duration, the soft open-file limit in force, and the covers digest before and after the run.
For each quality-tool receipt verify the source inventory, UTF-8, case and path handling, required CPP coverage, tool
and policy identity, and retained warnings. A run on one gate host never stands in for the other, and a host without a
run stays outstanding.

#### Remaining Work

Run `cd core && cabal build all` and the four host static gate commands on the macOS gate host and on an arm64 Linux
gate host, run the standalone quality tools natively on both, and record each host's dated row against its measured
covers digest.

### Sprint 26.11: Native arm64 base publication and qualification [Planned]

**Status**: Planned
**Implementation**: none — this sprint records a run
**Substrates**: apple-silicon
**Contracts checked**: [code checks](../documents/engineering/code_check_doctrine.md), [base publisher](../documents/engineering/base_image.md), [build and release](../documents/engineering/build_release.md).

#### Objective

Publish and qualify the arm64 rolling base tags natively, on this phase's Apple Silicon Mac, whose Docker engine is
arm64. Native-architecture enforcement refuses emulation (§ FF), so an emulated build is no substitute and no other
machine supplies this run. The [base-image phase](phase-23-base-image-and-warm-store.md) owns the publication contract
that both architectures execute and runs the amd64 tags on its own hardware; this sprint is the arm64 half of that
contract. The arm64 publication under Recorded runs predates this phase's ownership and was measured at an earlier
covers digest, so it is not evidence for the current source.

#### Deliverables

- For each affected flavor (the cpu tag, and the cuda tag when it is built on demand), the canonical
  `poetry run hostbootstrap base build-and-push --flavor <flavor> --arch arm64` from the repository root: the
  repository source preflight, the cold native build from the current compatible upstream versions, the compatibility
  smoke against the fresh local image, the push, the pull, and the smoke against the pulled digest.
- Only the affected tags are published: those whose inputs, `docker/basecontainer.Dockerfile` and the warm-store inputs
  under `core/warm-deps/`, differ from the recorded publication. A partial publication names the tags actually changed.
- Each published tag's pulled digest, flavor, architecture, and policy version, as the command and its smoke report them.
- The quality smoke steps run as root and as uid 65534, and each quality tool's ELF machine matches the image machine.
- The compatibility consumer exercises the shared rule: it refuses a failing common rule beside its passing control.
- A dated gate-evidence row naming this machine, the command, the pulled digests, and this phase's covers digest.

#### Validation

Record each architecture, flavor, policy version and pulled digest. Demonstrate that the compatibility consumer
exercises the shared rule. Record that the quality smoke steps ran as root and as uid 65534 and that each tool's ELF
machine matched the image machine. A partial publication identifies the tags actually changed. Docker Hub
authentication is the user's: if the Docker CLI is logged out, or Docker Hub refuses the login as missing or expired,
the sprint stops and asks the user to run `docker login`, resumes once the user has logged in, and never requests,
prints, copies, or writes the credential.

#### Remaining Work

Run the canonical native arm64 base build-and-push for each affected flavor on this machine's arm64 Docker engine, and
record the pulled digests, the root and uid 65534 quality smoke, the ELF machine match, and the tags actually changed.

## Recorded runs

These dated rows cover the commands and inputs recorded at the time. The current gate additionally
requires the open qualifications above.

**Gate evidence**: 2026-10-20 ; `MacBookPro`, native arm64 macOS 26.6.2 (build 25G83),
Apple M1 Max, 64 GiB memory, Lima 2.1.2, Colima 0.10.3, GHC 9.12.4, Cabal 3.16.1.0,
Python 3.14.3, Poetry 2.3.2 ; repository Python-bootstrapper
`poetry run hostbootstrap run --project-root demo test run all` from the repository root
reporting `10/10 passed`, plus
`HOSTBOOTSTRAP_COLIMA_LIVE=1 cabal test hostbootstrap-core-test --test-options='--pattern Colima' --test-show-details=direct`
from `core/` reporting `33/33 passed`, followed by terminal ownership, Production-data
preservation, ambient-state, and source-digest audits ; pass ;
covers ecf6b4522ebbd983f3f702fe6b95e14c7d1c3843811b7fb0c781b3a5a094d0e7

The three rows below record the macOS gate-host run, the arm64 Linux gate-host run, and the arm64 rolling-tag
publication that this phase's machine produces. Each establishes only its own run, at the covers digest it names and
for no other source.

**Gate evidence**: 2026-10-20 ; `MacBookPro`, native arm64 macOS 26.6.2 (build 25G83),
Apple M1 Max, 64 GiB memory, GHC 9.12.4, Cabal 3.16.1.0, Poetry 2.3.2,
repository-venv Python 3.14.3 ; `cabal build all` and plain `cabal test all` from `core/`,
`cabal build all -j1`, plain `cabal test all`, and
`cabal test hostbootstrap-demo-test --test-show-details=direct --test-options=--hide-successes`
from `demo/`, `poetry run python -m hostbootstrap.check_code` and
`poetry run python -m hostbootstrap.test_all` from the repository root ; pass ;
covers b53b1dffdc3ba5a75abfe5c000f1a6766e3dda0328ad34f40ed62fb290314328
**Gate evidence**: 2026-10-20 ; `hostbootstrap-portability-arm64-20261020-335fac`, aarch64 Ubuntu
24.04.5 LTS container, Linux 6.8.0-100-generic, carried by `MacBookPro` through Colima,
capped at 4 CPUs and 10 GiB memory with no swap, GHC 9.12.4, Cabal 3.16.1.0, Python 3.12.3,
Poetry 2.5.1 ; `cabal build all -j1` and
`cabal test all -j1 --test-show-details=direct --test-options=--hide-successes` from `core/`,
`cabal build all -j1`, `cabal test all -j1 --test-show-details=direct --test-options=--hide-successes`,
and `cabal test hostbootstrap-demo-test -j1 --test-show-details=direct --test-options=--hide-successes`
from `demo/`, `poetry run python -m hostbootstrap.check_code` and
`poetry run python -m hostbootstrap.test_all` from the repository root,
inheriting `CABAL_DIR=/opt/cache/cabal` ; pass ;
covers b53b1dffdc3ba5a75abfe5c000f1a6766e3dda0328ad34f40ed62fb290314328
**Gate evidence**: 2026-12-11 ; Apple M1 Max MacBook, native arm64 macOS 27.2 with a dedicated Colima profile (aarch64, 4 vCPUs, 14 GiB, 120 GiB) ; `DOCKER_CONTEXT=colima-hostbootstrap-publish poetry run hostbootstrap base build-and-push --flavor cpu --arch arm64` (source preflight, build, local compatibility smoke, push, pull, and smoke against the pulled digest `docker.io/tuee22/hostbootstrap@sha256:ca7afe64d03a86197db1b5bf9a391b647563a51361998c09793992658635a904`) ; pass ; covers c206ff55f86c8ae8f4b3551735b8b4c2fb4a231dc203061726fc043cd9349847

## Remaining Work

- Sprint 26.8: the live kill-and-restart of the host accelerator daemon on Darwin (daemon killed, launcher
  killed), resolved by the next `project up`, plus the declared live gate re-run recording the host accelerator
  listener's runtime-assigned loopback port, on the Apple Silicon Mac.

- Sprint 26.9: Record the real platform campaign and reconcile the complete routed journey roster. The campaign runs from the macOS
  host: from inside an aarch64 Lima guest the linux-cpu realization is an Incus VM and that guest has no nested virtualization, so a
  2026-12-11 attempt there refused with “ensure kvm: /dev/kvm not found”.

- Sprint 26.10: run `cd core && cabal build all` and the four host static gate commands natively on the macOS gate host
  and on an arm64 Linux gate host, each at its default open-file limit, run the standalone documentation and structural
  quality tools natively on both, and record each host's dated row against its measured covers digest.

- Sprint 26.11: run the canonical native arm64 base build-and-push for each affected flavor on this machine's arm64
  Docker engine, and record the pulled digests, the root and uid 65534 quality smoke, the ELF machine match, and the
  tags actually changed.

## Documentation Requirements

**Architecture contracts:**
- `documents/architecture/build_and_run_model.md` — the Apple realization's place in the provider dispatch.

**Engineering contracts:**
- `documents/engineering/testing.md` — the gate kinds this phase closes on and the runs it records, including the
  macOS and arm64 Linux gate-host runs.
- `documents/engineering/lima.md` — the Lima provider lifecycle.
- `documents/engineering/accelerator_daemon.md` — the Metal worker and host-native placement.
- `documents/engineering/code_check_doctrine.md` — the standalone documentation and structural tools run natively on
  both gate hosts.
- `documents/engineering/base_image.md` and `documents/engineering/build_release.md` — the native arm64 publication
  and the pulled-digest evidence it records.

**Cross-references to verify:**
- `documents/operations/demo_runbook.md` — the Apple sequence, the duration envelope, and the pristine-host
  precondition.
- `development_plan_standards.md` § II, § FF, and § JJ name this phase as the owner of the Apple Silicon cells, the
  macOS and arm64 Linux gate-host runs, and the native arm64 publication.
