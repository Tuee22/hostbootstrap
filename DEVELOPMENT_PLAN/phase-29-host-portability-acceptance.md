# Phase 29 — Host-portability acceptance

**Status**: Active
**Depends on**: Phase 24 (the worked demo)
**Substrates**: none (static)
**Gate**: `cabal build all` from `core/`, plus all four commands of the
[host static gate (§ JJ)](development_plan_standards.md#jj-host-portable-static-gate-and-test-harness) — passing
host-native on a Windows gate host, a macOS gate host, an x86_64 Linux gate host, and an arm64 Linux gate
host, each recorded with its own dated evidence
Also run the standalone documentation and structural tools natively on Windows 11, macOS, x86_64 Ubuntu and arm64 Ubuntu against the final source and policy identity.
**Gate kind**: deferred
**Evidence covers**: `quality/scopes/29.yaml` `core/hostbootstrap-core/src` `core/hostbootstrap-core/internal` `core/hostbootstrap-core/app` `core/hostbootstrap-core/test` `core/hostbootstrap-core/provider-live` `core/hostbootstrap-core/dhall` `core/hostbootstrap-core/hostbootstrap-core.cabal` `core/cabal.project` `hostbootstrap` `tests` `pyproject.toml` `demo/src` `demo/app` `demo/test` `demo/hostbootstrap-demo.cabal` `demo/cabal.project` `demo/docker` `demo/chart` `demo/playwright/playwright.config.ts` `demo/kind.yaml` `demo/nvkind-in-cluster.yaml` `demo/web/src/Main.purs` `demo/web/src/index.js` `.dockerignore` `demo/README.md` `demo/AGENTS.md` `demo/CLAUDE.md` `demo/documents` `demo/quality` `demo/DEVELOPMENT_PLAN/00-overview.md` `demo/DEVELOPMENT_PLAN/development_plan_standards.md` `demo/DEVELOPMENT_PLAN/system-components.md`

> **Purpose**: Confirm on real machines that the sources § N builds host-native everywhere do in fact build
> and self-test on every supported gate host family.

## Phase Objective

This is an **acceptance phase** (§ II, § JJ). Nothing depends on it, so a machine with access to only one
family stops at the worked-demo phase. It declares no substrate: outer-host portability is not a substrate
declaration (§ II), and running a static suite on a Linux gate host does not establish live provider or container acceptance.
Compiled local fixtures can prove the native process and kernel behavior they actually exercise.

Per § G this phase is **expected to sit `Active` between runs**, and that is not a report of unfinished
work in this tree. Its covers set is the host-portable source itself, so any ordinary source change expires
the claim for every gate-host run until each family re-runs. Reading `Active` here as a defect would invite the one
outcome the phase exists to prevent: quietly carrying a stale portability claim because re-recording it is
inconvenient. `Done` is reachable only in the window between the last source change and the next, with all
four gate-host runs freshly recorded.

It exists because of an ownership hole that would otherwise have no owner. § JJ obliges every phase to hold
the five harness rules over its own suites, and that obligation is mechanical — the absence guards check it
on any gate host. But *confirming the portability claim itself* needs three machines, and § C forbids a
baseline phase carrying a closure obligation for hardware it does not declare. Without this phase, either
every § JJ-touching sprint silently acquires a three-machine closure condition, or the claim that the suites
are host-portable is never confirmed at all. Here it is confirmed once, by the phase that declares it.

## What this phase confirms

- the complete host static gate passes host-native on a **Windows** gate host;
- it passes host-native on a **macOS** gate host;
- it passes host-native on an **x86_64 Linux** gate host and on an **arm64 Linux** gate host;
- the differences between those runs are the ones the suites *declare* — a case skipped on one family
  carries an explicit platform condition naming the frame it needs — and never an undeclared difference in
  totals;
- the § JJ absence guards are non-vacuous on each family, so a host-shaped idiom reintroduced on any of them
  fails the gate there.

The Linux family is split by architecture because § N builds every binary host-native: an x86_64 and an
arm64 Linux gate host compile and self-test genuinely different code from one source tree, so neither is
evidence for the other (§ JJ). The other two families are single-architecture in practice and carry no
such split.

This phase owns two of the five cells § JJ's coverage matrix names — `linux-cpu` on x86_64 and `linux-cpu`
on arm64 — and records the four gate-host runs of the three gate-host families. The remaining three cells are substrate acceptances owned by
the [Apple-Silicon](phase-26-apple-silicon-substrate.md),
[NVIDIA-GPU](phase-27-nvidia-gpu-substrate.md), and
[Windows-and-WSL2](phase-28-windows-and-wsl2-substrate.md) phases. Because a hardware set is visited once
(§ JJ), those three visits also produce every gate-host result this phase needs, and this phase requires no
machine of its own: the Apple visit supplies the macOS gate host and an arm64 Linux gate host, the
Linux/NVIDIA visit supplies an x86_64 Linux gate host, and the Windows visit supplies the Windows gate host.
This phase never demands a fresh machine for a gate-host run one of those visits already produces. Sharing a
visit is not a dependency: `**Depends on**` names only the worked-demo phase, a gate-host run recorded on a substrate phase's
visit does not wait for that phase to close, and this phase closes last only because its covers set is the
host-portable tree, which every earlier phase's open work would change.

What this phase does **not** confirm is anything about a substrate. A gate host is identified by what it is
rather than by how it came to exist (§ JJ), so bare metal, a virtual machine, a container, and a WSL2
distribution each count as a gate host of their own family and architecture — and none of them is a
`linux-cpu` substrate gate. Each of the three substrate phases keeps its own declared gate.

The phase records each family in its own sprint (Sprints 29.1–29.3) and then records all four gate-host runs
together against one tree (Sprints 29.4 and 29.5), because each run is independent evidence obtained on an
independent machine. A sprint that bundles every family cannot record a family whose machine is available
until the family whose machine is not also becomes available. A gate-host run that is not available is named as
owed rather than assumed, because a dated run is evidence for the gate host that produced it and for no
other (§ II).

## Sprints

### Sprint 29.1: Windows gate-host acceptance [Done]

**Status**: Done
**Implementation**: none — this sprint changes no source
**Substrates**: none
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Record the host static gate passing host-native on a Windows gate host.

#### Deliverables

- One dated run naming the gate host's OS version, architecture, GHC and Cabal versions, test total, and
  duration. A gate host is identified by what it is rather than by how it came to exist, so metal, a virtual machine, and a container each count.
- The per-family differences this run's total reflects are enumerated against the suites' own platform
  conditions, so a difference in totals is explained by a condition a reader can find rather than by the
  run.
- The run asserts nothing the suites do not already assert. It confirms that what they assert holds here.

#### Validation

The dated run.

Completed 2026-09-05 on native x86_64 Microsoft Windows 11 Home 10.0.26200 with GHC 9.12.4,
Cabal 3.16.1.0, Python 3.12.10, and Poetry 2.4.1. `cabal build all --ghc-options=-Werror` passed,
`cabal test all --ghc-options=-Werror` passed 2,477/2,477, the Python code check passed, and the Python
suite passed 231/231. The reported component durations totalled 6 minutes: 20 seconds for the Cabal build,
327 seconds for the Haskell suite, 7 seconds for the Python code check, and 5 seconds for the Python suite.

The fixed coverage manifest reported the expected Windows realization: all POSIX ownership and shipped
guest-alias cases asserted their rows' declared refusal, while the Windows ownership families exercised the
Win32 kernel, `WslGlobalWallHostSpec` exercised its Windows host row, and three of four
`WslGlobalWallWindowsSpec` cases exercised the Windows kernel. No case in these fixed manifest families
was skipped.

The five-case difference from the POSIX total follows the explicit `mingw32_HOST_OS` conditions in
`HostToolSpec.windowsResolutionCases` (two Windows-only discovery cases), `LiftSpec.shellQuoteCases`
(one POSIX-only shell round-trip), `LiftSpec.effectCases` (five POSIX cases versus one Windows case),
and `LifecycleSpec.snapshotFilesystemFailureCases` (two POSIX-only filesystem cases). The manifest's fixed
families do not cover these conditional groups; the run is evidence for the cases its suite assembled.

Final working-tree refresh on 2026-09-05 on the same native Windows gate host passed
`cabal build all --ghc-options=-Werror` in 159.47 seconds and the complete core suite at
2,489/2,489 in 886.48 seconds (1,243.94 seconds including test compilation). The Python code check
passed and its suite passed 231/231 in 10.23 seconds. This includes Production closure, typed service
definitions, and the final architecture/documentation guards. The five-case difference from the final
macOS and Linux runs is the source selection enumerated above.

#### Remaining Work

None.

### Sprint 29.2: macOS gate-host acceptance [Done]

**Status**: Done
**Implementation**: none — this sprint changes no source
**Substrates**: none
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Record the host static gate passing host-native on a macOS gate host.

#### Deliverables

- One dated run naming the gate host's OS version, architecture, GHC and Cabal versions, test total, and
  duration. The same rule applies, and Apple hardware is the only place this family can be obtained.
- The per-family differences this run's total reflects are enumerated against the suites' own platform
  conditions, so a difference in totals is explained by a condition a reader can find rather than by the
  run.
- The run asserts nothing the suites do not already assert. It confirms that what they assert holds here.

#### Validation

On 2026-09-05, native arm64 macOS 26.6.2 (build 25G83), with GHC 9.12.4, Cabal 3.16.1.0,
Python 3.14.3, and Poetry 2.3.2, passed `cabal build all` in 146.13 seconds, the Python code check
in 9.74 seconds, and the Python suite at 231/231 in 4.48 seconds (1.94 seconds of pytest execution).
`cabal test all --ghc-options=-Werror --test-show-details=direct` passed 2,482/2,482 in 509.20 seconds
including test compilation; the suite itself took 375.83 seconds. Successful component durations totalled
669.55 seconds (11 minutes 10 seconds).

The fixed coverage manifest exercised the POSIX ownership, host-wall, and shipped guest-alias rows against
the Darwin kernel. The Windows ownership families and the three platform-row cases in
`WslGlobalWallWindowsSpec` asserted their declared refusal; its platform-neutral case remained present.
The total matches Linux. The five-case difference from Windows is the explicit source selection described
in Sprint 29.1; this run does not establish coverage for a case another host does not execute.

Final working-tree refresh on 2026-09-05 on the same native arm64 macOS 26.6.2 gate host passed
`cabal build all --ghc-options=-Werror` and the complete core suite at 2,494/2,494 in 402.88 seconds.
The Python code check passed and its suite passed 231/231 in 1.35 seconds. This includes Production closure,
typed service definitions, and the final architecture/documentation guards. Platform accounting retains
the same five-case source-condition difference from Windows.

#### Remaining Work

None.

### Sprint 29.3: Linux gate-host acceptance [Done]

**Status**: Done
**Implementation**: none — this sprint changes no source
**Substrates**: none
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Record the host static gate passing host-native on an x86_64 Linux gate host.

#### Deliverables

- One dated run naming the gate host's OS version, architecture, GHC and Cabal versions, test total, and
  duration. Per § JJ bare metal, a virtual machine, a container, and a WSL2 distribution are each a Linux
  gate host of their own right, so this gate-host run does not require separate metal.
- The per-family differences this run's total reflects are enumerated against the suites' own platform
  conditions, so a difference in totals is explained by a condition a reader can find rather than by the
  run.
- The arm64 Linux gate-host run is a separate one, because § N compiles different code for each architecture. It is
  recorded by Sprint 29.4 on the Apple visit that can produce it, and this sprint makes no claim about it.
- The run asserts nothing the suites do not already assert. It confirms that what they assert holds here.

#### Validation

Completed 2026-09-05 on x86_64 Ubuntu 24.04.4 LTS under WSL2, identified as a Linux gate host by
the guest OS rather than by its substrate, with GHC 9.12.4, Cabal 3.16.1.0, Python 3.12.3, and
Poetry 2.4.3. A cold `cabal build all` passed, `cabal test all --ghc-options=-Werror` passed
2,482/2,482, the Python code check passed, and the Python suite passed 231/231. The recorded
successful component durations totalled 17 minutes 17 seconds: 863 seconds for the cold Cabal
build, 168 seconds for the Haskell suite, 3 seconds for the Python code check, and 2 seconds for
the Python suite.

The fixed coverage manifest reported the expected Linux realization: every `WslGlobalWallHostSpec`
POSIX-row case, every POSIX ownership case, and every shipped guest-alias case exercised its row
against the Linux kernel. Every Windows ownership case and the three platform-row cases in
`WslGlobalWallWindowsSpec` asserted their declared refusal; that family's fourth, platform-neutral
case remained in the fixed family total. No case in these fixed manifest families was skipped. The
five-case difference from Windows follows the source conditions enumerated in Sprint 29.1.

Final working-tree refresh on 2026-09-05 also passed on native x86_64 Ubuntu 24.04.4 LTS,
Linux 7.0.0-28-generic, GHC 9.12.4, Cabal 3.16.1.0, Python 3.12.3, and Poetry 2.4.1.
`cabal build all --ghc-options=-Werror` passed; the complete core suite passed 2,494/2,494 in
148.63 seconds. The Python code check passed and its suite passed 231/231 in 1.34 seconds.
The final documentation-only revalidation passed 3/3 in 0.95 seconds after status reconciliation.

#### Remaining Work

None.

### Sprint 29.4: The current-tree portability run [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: none
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Record the host static gate passing host-native in each gate-host run against the current tree: a
Windows gate host, a macOS gate host, an x86_64 Linux gate host, and an arm64 Linux gate host.

#### Deliverables

- four dated gate-host runs, one per gate host, each naming its family, architecture, machine, and toolchain
  versions;
- the per-family difference in totals enumerated against the suites' own platform conditions;
- each run collected on a visit already owed to a substrate acceptance, so this sprint adds no visit of its
  own (§ JJ). A gate-host run still owed is named as owed, never inferred from a neighbouring run.

#### Validation

On 2026-09-11, the source measured that day passes the native Windows family gate on x86_64
Windows 11 Home 10.0.26200 with an AMD Ryzen 7 5700G, GHC 9.12.4, Cabal 3.16.1.0,
repository-venv Python 3.14.7, and Poetry 2.4.1. From `core/`, the warning-clean build passes and
`cabal test all --ghc-options=-Werror` passes 2,500/2,500 in 338.12 seconds of suite execution; the
provider-live component reports its declared no-request `Unsupported` outcome. From the repository
root, `poetry run python -m hostbootstrap.check_code` passes and
`poetry run python -m hostbootstrap.test_all` passes 235/235 in 3.92 seconds. The Windows ownership
families execute their native rows, and the POSIX-only process fixtures assert their declared refusals,
which is the platform condition the Windows total reflects. That core run carries the documentation
validator, so it is also the run under which this plan's text of that date passes.

The Python environment is reconstructed from `pyproject.toml` on this gate host, because `poetry.lock`
is deliberately untracked and each family resolves its own. That is what makes a per-family Python run
evidence about that family's resolved toolchain rather than a replay of another's.

On the same date, the same source passes the x86_64 Linux gate-host run on `matt-junction`, native x86_64
Ubuntu 24.04.4 LTS, Linux 7.0.0-28-generic, GHC 9.12.4, Cabal 3.16.1.0, Python 3.12.3, and Poetry 2.4.1.
From `core/`, `cabal build all --ghc-options=-Werror` passes in 114.56 seconds and
`cabal test all --ghc-options=-Werror` passes 2,505/2,505 core cases in 169.73 seconds of suite
execution (174.20 seconds for the complete Cabal command). Both components run: the core suite reports
its Apple lane as `Unsupported: native direct-Colima lane not requested`, and the provider-live component
compiles and reports `Unsupported: provider-live not requested`. Each is the declared no-request outcome
of a row that cannot hold its clause on this gate host, which § NN counts as evidence rather than as a
missing case. From the repository root, `poetry run python -m hostbootstrap.check_code` passes
and `poetry run python -m hostbootstrap.test_all` passes 235/235 in 1.59 seconds. The POSIX ownership,
host-wall, and shipped guest-alias rows execute against the Linux kernel, while the Windows ownership
families and the three platform rows in `WslGlobalWallWindowsSpec` assert their declared refusals. The
five-case difference from the Windows total is the source selection enumerated in Sprint 29.1.

This gate-host run was collected on the visit [phase 27](phase-27-nvidia-gpu-substrate.md) already required, which
is the § JJ rule working as intended: the machine convened for the nvidia substrate also carries the
x86_64 Linux gate host, and recording both in one sitting removes any later reason to return to it.

The Python environment on this gate host is likewise reconstructed from `pyproject.toml`, resolving
Python 3.12.3 rather than replaying the Windows family's 3.14.7.

On the same date, the same source passes the macOS gate-host run on `MacBookPro`, native arm64 macOS 26.6.2
(build 25G83) on an Apple M1 Max, with GHC 9.12.4, Cabal 3.16.1.0, Python 3.14.3, and Poetry 2.3.2. From
`core/`, `cabal build all --ghc-options=-Werror` passes in 215.73 seconds and
`cabal test all --ghc-options=-Werror --test-show-details=direct` passes 2,505/2,505 core cases in
412.49 seconds of suite execution (590.05 seconds for the complete Cabal command). Both components run:
the core suite reports its Apple lane as `Unsupported: native direct-Colima lane not requested`, which is
the declared no-request outcome of an opt-in lane [phase 26](phase-26-apple-silicon-substrate.md) records
live, and the provider-live component compiles and reports `Unsupported: provider-live not requested`. From
the repository root, `poetry run python -m hostbootstrap.check_code` passes and
`poetry run python -m hostbootstrap.test_all` passes 235/235 in 5.71 seconds of pytest execution. The fixed
coverage manifest exercises the POSIX ownership, host-wall, and shipped guest-alias rows against the Darwin
kernel, while the eleven Windows ownership cases and three of the four `WslGlobalWallWindowsSpec` cases
assert their declared refusals. The total matches both Linux gate-host runs, and the five-case difference from the
Windows total is the source selection enumerated in Sprint 29.1.

On the same date, the same source passes the arm64 Linux gate-host run on an aarch64 Ubuntu 24.04.4 LTS
container, Linux 6.8.0-100-generic with 9 CPUs and 31 GiB, carried by that same Apple visit through
Colima 0.10.3, with GHC 9.12.4, Cabal 3.16.1.0, Python 3.12.3, and Poetry 2.4.1. Its covered source is
byte-identical to the macOS gate-host run's. From `core/`, a clean `cabal build all --ghc-options=-Werror` passes in
122.71 seconds and `cabal test all --ghc-options=-Werror --test-show-details=direct` passes 2,505/2,505
core cases in 148.69 seconds of suite execution (250.78 seconds for the complete Cabal command), with the
same two declared no-request outcomes. From the repository root,
`poetry run python -m hostbootstrap.check_code` passes and
`poetry run python -m hostbootstrap.test_all` passes 235/235 in 1.68 seconds. The fixed coverage manifest
reports the same Linux realization the x86_64 gate-host run reports, row for row and count for count, which is what
makes the two architectures comparable evidence rather than one standing in for the other.

A container gate host runs under a reaping PID 1. `ColimaSpec`'s hard-parent-death case proves that the
runner's process group dies with its parent by polling the grandchild with signal 0, and a PID 1 that never
reaps leaves that grandchild a zombie the probe still finds. The kernel behaviour under test is the same on
either arrangement; only a reaping init lets the case observe it. This is a property of how a gate host is
assembled (§ JJ), not of the source, and it is named here so the next container visit does not rediscover
it.

The Python environment on each of these two gate hosts is likewise reconstructed from `pyproject.toml`,
resolving Python 3.14.3 on the macOS gate host and Python 3.12.3 on the arm64 Linux gate host.

The core suite carries the documentation validator, so this plan's text is itself gated by these runs. After
the status reconciliation this sprint's closure entails, that validator passes 5/5 against the current text
on both gate hosts, which makes the recorded runs evidence for the plan text of that date.

#### Remaining Work

None. This sprint's runs are evidence for the source measured on 2026-09-11 and for no later tree. Sprint
29.5 owns the four gate-host runs' evidence for the current tree, and any host-portable source change expires all
four and requires fresh coverage from each.

### Sprint 29.5: The host-portability acceptance against the current tree [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: none
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

This phase's evidence covers the host-portable tree, so ordinary source change expires its claim —
which § G names as the expected state for an acceptance phase between runs rather than as an unclosed
phase. The claim is re-established by running the gate on each gate host family, not by re-recording a digest
over a tree nothing re-tested. The four gate-host runs this phase records are produced by three visits; no fourth machine is required.

#### Deliverables

- The phase's declared gate is re-run in full on the hardware it declares.
- A gate-evidence row records the date, the gate host, the command as run, and the result.
- The row names which program ran where two share a name, and prefers an invocation against the tree over a separately installed one.
- The covers digest is re-measured over this phase's own paths and recorded.
- Every gate-host run this hardware can produce is recorded in the same visit, so the machine is not owed a second one.

#### Validation

The entries below run newest first from 2026-10-22 back to 2026-10-16, then follow the earlier visits from
2026-09-14 to 2026-10-15 in date order. A statement in an older entry that a gate host has no run against its
source describes that entry's own date; the 2026-10-22 entry records the last of the four gate-host runs against
the current source, and nothing in this sprint is owed.

**2026-10-22 — complete native Windows gate passed.** Phase 28 completes its live
matrix, terminal ownership/WSL audit, and closure documentation check before this sprint
begins. On `DESKTOP-R6BTBVS`, every declared native Windows command passes:

- `cabal build all` from `core/` passes in 0.82 seconds at 18:15:22 UTC.
- `poetry run python -m hostbootstrap.check_code` passes Ruff, Black, and mypy in
  1.98 seconds at 18:15:23 UTC.
- `poetry run python -m hostbootstrap.test_all` passes 251/251 in 3.67 seconds of
  pytest execution, 5.42 seconds for the runner, at 18:15:27 UTC.
- `cabal test all --test-show-details=direct --test-options=--hide-successes` from
  `core/` runs from 18:15:40.883 to 18:22:00.779 UTC and exits 0 in 379.90 seconds.
  The core component passes 2,548/2,548 in 369.94 seconds; the provider-live component
  passes its declared no-request `Unsupported` result.
- The same complete test command from `demo/` runs from 18:15:40.896 to
  18:24:29.954 UTC and exits 0 in 529.06 seconds, including compilation. The demo
  component passes 164/164 in 5.68 seconds, its core component passes 2,548/2,548 in
  361.83 seconds, and the provider-live component passes without a live-provider request.

Both core suites report the direct-Colima lane's expected no-request `Unsupported` result.
The five-case difference from the macOS/Linux core total follows the explicit platform
conditions enumerated in Sprint 29.1; no new exclusion or weakened gate is introduced.
These are native Windows static results; the preceding phase separately records the
live Windows/WSL2 acceptance.

The 18:24:42 UTC post-gate measurement covers all 24 roots and 857 files at
`b53b1dffdc3ba5a75abfe5c000f1a6766e3dda0328ad34f40ed62fb290314328`, matching the
pre-gate measurement and the three existing current macOS, arm64 Linux, and x86_64 Linux
rows. No covered source changes during these checks. All four gate-host runs now have
complete current-source evidence, closing Sprint 29.5 and this phase.

**2026-10-21 — complete native x86_64 Linux gate passed.** The current header row records
all six commands against the same provider-admission source as the macOS and arm64 Linux rows.
On `matt-caledon-desktop`, the core build passes and plain core `cabal test all` passes
2,553/2,553 in 181.65 seconds; the command starts at 19:13:03 UTC and is observed complete
at 19:18:28 UTC after compilation. The demo build passes; plain demo `cabal test all` starts
at 19:29:38 UTC and is observed complete at 19:35:07 UTC after compilation, passing
164/164 demo cases in 1.31 seconds and
2,553/2,553 core cases in 185.00 seconds. Both workspaces' provider-live components pass
their declared no-request `Unsupported` result, and the core suites report the native
direct-Colima lane's expected no-request `Unsupported` result. Python code checks pass;
the supported Python runner passes 251/251 in 2.06 seconds. The post-gate measurement at
19:35:07 UTC covers all 24 roots and 857 files at
`b53b1dffdc3ba5a75abfe5c000f1a6766e3dda0328ad34f40ed62fb290314328`, matching the pre-gate
measurement. No covered source changes during the checks. At that date the native Windows gate host is the
one gate host without a run against this source; the 2026-10-22 entry above records it.

**2026-10-20 — complete native macOS and arm64 Linux gates passed.** Both current header
rows record their actual gate hosts and complete command sets against the provider-admission
source. At that date the native Windows and x86_64 Linux gate hosts have no run against this source; the
2026-10-21 and 2026-10-22 entries above record them. These host-static results do not establish the worked-demo phase's live gate or advance its closure.

On `MacBookPro`, core build passes and plain core `cabal test all` passes 2,553/2,553 in
553.83 seconds. Demo build passes; plain demo `cabal test all` passes 2,553/2,553 core cases
in 552.81 seconds and 164/164 demo cases in 6.25 seconds. The exact focused demo command
passes 164/164 in 5.86 seconds. Python code checks pass and the supported runner passes
251/251 in 2.45 seconds. The native source measurement is the 16:36:28 UTC pre-live snapshot,
after those static commands: all 24 evidence roots and 857 files measure
`b53b1dffdc3ba5a75abfe5c000f1a6766e3dda0328ad34f40ed62fb290314328`.
That snapshot and the later post-gate host measurement agree; no covered edit is observed between them.

The native arm64 Linux gate uses the explicitly pulled CPU/arm64 base
`docker.io/tuee22/hostbootstrap@sha256:c5bedce2f8cc9bcdc82d46eedfda9bb10bbb2837b64d59258a777a18988590cf`.
The 13 publication inputs retain their independent
`01f1270d3cbc657325290f425e77e9492fa6ceef4e577a69891a2d1450e065b0` measurement.
The init-enabled container has no host bind mounts, Docker socket, or copied registry credential.
Its cgroups report `cpu.max = 400000 100000`, `memory.max = 10737418240`, and
`memory.swap.max = 0`. It contains 977 copied tracked/untracked nonignored working-tree files
and real Git metadata under root-owned `/workspace`; generated runtime, identity, and store trees
are excluded. The in-project Poetry environment imports `/workspace/hostbootstrap`.
Fourmolu 0.19.0.1 accepts all three changed Haskell files and HLint 3.10 reports no hints.

The seven-command gate runs from 16:21:10.501 to 16:40:47.766 UTC in 1,177.25 seconds:

- Core build passes; the complete core test command passes in 287.41 seconds including
  compilation, with 2,553/2,553 core cases in 172.76 seconds.
- Demo build passes in 243.57 seconds. The complete demo workspace command passes in
  314.33 seconds, with 164/164 demo cases in 1.68 seconds and 2,553/2,553 core cases in
  171.19 seconds.
- The exact focused demo command passes in 3.86 seconds, including 164/164 cases in 1.88 seconds.
- Python code checks pass in 2.95 seconds; the supported runner passes in 2.98 seconds,
  including 251/251 cases in 2.08 seconds.

Both Linux workspaces run the provider-live component to its declared no-request `Unsupported`
result, and the native direct-Colima lane is not requested. The fixed coverage manifest retains
all 17 rows; native POSIX rows exercise the Linux kernel and Windows-only rows assert their
specified refusal. Independent host and container measurements before and after the complete
Linux gate agree over all 24 roots and 857 files at
`b53b1dffdc3ba5a75abfe5c000f1a6766e3dda0328ad34f40ed62fb290314328`.
The container filesystem ends with 54,942,324 KiB available, approximately 52.40 GiB; this is
Colima's virtual-disk capacity, separate from the native host filesystem used by the live gate.
After the final seven-document sync at 20:18:19 UTC, the focused Linux command
`cabal test hostbootstrap-core-test -j1 --test-show-details=direct --test-options='--pattern DocValidatorSpec'`
passes 11/11 in 3.42 seconds (6.34 seconds for the command), ending at 20:18:26 UTC.
All seven synced documents are independently byte-identical to their host copies. Host and
container measurements over every phase-23–28 covered-source scope still match their pre-gate
values, including this phase's 857-file digest above.

The owned container's exact ID, name, pinned base, ownership label, and empty mount list are
reverified before cleanup. At 20:19:05 UTC, container
`2bdf072af9b32499ce2d7fcbb3067190261ad4c82f88fc932122d86f9befce8a` is removed and independently
confirmed absent. Exactly its ID leaves the 38-container pre-cleanup inventory; all 37 unrelated
container identities, the image set, Docker context, Colima profile state, and profile/credential
configuration hashes remain unchanged.

Earlier dated gate-evidence rows retain their original commands and source measurements:

- 2026-10-16 ; `matt-caledon-desktop`, native x86_64 Ubuntu 24.04.5 LTS,
  Linux 7.0.0-38-generic, AMD Ryzen 7 5700G, 62 GiB memory, GHC 9.12.4, Cabal 3.16.1.0,
  Poetry 1.8.2, repository-venv Python 3.12.3 ; `cabal build all` and plain `cabal test all` from `core/`,
  `cabal build all`, plain `cabal test all`, and `cabal test hostbootstrap-demo-test` from `demo/`,
  `poetry run python -m hostbootstrap.check_code` and `poetry run python -m hostbootstrap.test_all`
  from the repository root ; pass ;
  covers 1ff47984b9391096aadfb76e3153d9e8c404fe44dd490f339162d617753ea97f

- 2026-10-17 ; `hostbootstrap-portability-arm64-20261017`, aarch64 Ubuntu
  24.04.5 LTS container, Linux 6.8.0-100-generic, carried by `MacBookPro` through Colima,
  capped at 4 CPUs and 10 GiB memory with no swap, GHC 9.12.4, Cabal 3.16.1.0, Python 3.12.3,
  Poetry 2.5.1 ; `cabal build all -j1` and
  `cabal test all -j1 --test-show-details=direct --test-options=--hide-successes` from `core/`,
  `cabal test all -j1 --test-show-details=direct --test-options=--hide-successes` from `demo/`,
  `poetry run python -m hostbootstrap.check_code` and `poetry run python -m hostbootstrap.test_all`
  from the repository root, inheriting `CABAL_DIR=/opt/cache/cabal` ; pass ;
  covers 1ff47984b9391096aadfb76e3153d9e8c404fe44dd490f339162d617753ea97f

- 2026-10-17 ; `MacBookPro`, native arm64 macOS 26.6.2 (build 25G83),
  Apple M1 Max, 64 GiB memory, GHC 9.12.4, Cabal 3.16.1.0, Poetry 2.3.2,
  repository-venv Python 3.14.3 ; `cabal build all` and plain `cabal test all` from `core/`,
  `cabal build all -j1`, plain `cabal test all`, and
  `cabal test hostbootstrap-demo-test --test-show-details=direct --test-options=--hide-successes`
  from `demo/`, `poetry run python -m hostbootstrap.check_code` and
  `poetry run python -m hostbootstrap.test_all` from the repository root ; pass ;
  covers 1ff47984b9391096aadfb76e3153d9e8c404fe44dd490f339162d617753ea97f

**2026-10-17 — complete native macOS gate passed.** The corresponding dated row above records the
native gate host and actual commands. Core build passes; a final timed `cabal build all`
refresh is up to date in 1.36 seconds. Plain core `cabal test all` passes 2,552/2,552 in
640.66 seconds, taking 810.93 seconds including component compilation. Demo build passes
in 181.78 seconds; plain demo `cabal test all` passes its full workspace in 680.75 seconds,
including 2,552/2,552 core cases in 568.87 seconds and the complete demo component.
The exact unfiltered focused demo command then confirms 161/161 in 5.44 seconds. Python
code checks pass in 2.48 seconds; the supported runner passes in 4.16 seconds, with
251/251 tests in 2.25 seconds. The six timed command components total 1,681.46 seconds;
the separately measured focused demo suite is additional.

Both workspaces run the provider-live component to its declared no-request result. The
ordinary static core runs do not request native Colima; Sprint 26.7 separately records its
33/33 opted-in pass. All 17 fixed coverage-manifest rows are present: POSIX ownership,
process, and guest-alias rows exercise the Darwin kernel, while Windows-only rows assert
their declared refusal. No cases are skipped. Independent before/after measurements agree
over all 24 roots and 857 files at
`1ff47984b9391096aadfb76e3153d9e8c404fe44dd490f339162d617753ea97f`.
No covered source changes during the visit. These are host-static results, alongside the
failed live Apple capacity/cleanup attempt recorded in Sprint 26.7; they make no live
acceptance claim. At that date no Windows static run covers this source.

**2026-10-17 — complete arm64 Linux gate passed.** The gate host and exact commands are
recorded in the corresponding dated row above. The isolated, init-enabled container uses the published
CPU/arm64 base `sha256:c5bedce2f8cc9bcdc82d46eedfda9bb10bbb2837b64d59258a777a18988590cf`,
root-owned `/workspace`, real checkout metadata, and copied tracked/untracked nonignored
working-tree inputs. It has no bind mounts, Docker socket, or registry credential. The
in-project Poetry install takes 4.90 seconds and imports `/workspace/hostbootstrap`.

The five-command gate runs from 16:07:42.889 to 16:32:43.633 UTC in 1,500.74 seconds:

- Core build passes in 494.82 seconds; the complete core test command passes in 450.13 seconds,
  including component compilation, with 2,552/2,552 core cases in 274.43 seconds.
- The complete demo workspace command passes in 549.99 seconds, including 2,552/2,552 core
  cases in 168.57 seconds and 161/161 demo cases in 1.28 seconds.
- Python code checks pass in 2.91 seconds; the supported runner passes in 2.89 seconds,
  including 251/251 tests in 2.02 seconds.

Both provider-live components report their declared no-request `Unsupported` result, and the
native direct-Colima lane is not requested. All 17 coverage-manifest rows retain their fixed
case counts: 12 exercise Linux kernel behavior and five assert Windows-only refusal. No cases
are skipped. Independent host/container measurements before and after agree over all 24 roots
and 857 files at `1ff47984b9391096aadfb76e3153d9e8c404fe44dd490f339162d617753ea97f`.
This is the Apple visit's available hardware evidence, collected while the lower Apple live
matrix is still open at that date. The same visit's native macOS complete gate is recorded above; at that
date no Windows static run covers this source. The updated five-file documentation snapshot passes native `DocValidatorSpec`
11/11 in 3.12 seconds and the arm64 Linux focused command
`cabal test hostbootstrap-core-test -j1 --test-show-details=direct --test-options='--pattern DocValidatorSpec'`
11/11 in 3.33 seconds (6.59 seconds wall), ending 16:56:13 UTC. The repository's actual Haskell
`measurePathSetDigest` independently confirms the unchanged phase scope afterward. The exact owned
container is removed at 16:56:40 UTC, and independent inspection proves it absent. Ambient Docker
images/containers, context, and profile/credential-configuration hashes are preserved.
`git diff --check` passes.

The corrected source passes the full native x86_64 Linux gate on `matt-caledon-desktop` on
2026-10-16, with the actual commands and toolchain in its retained dated row above. Core build and
plain core `cabal test all` pass 2,552/2,552 in 231.98 seconds. Demo build passes in 22.12 seconds,
and plain demo `cabal test all` passes 161/161 demo cases in 2.23 seconds and 2,552/2,552 core
cases in 235.92 seconds; its complete workspace command takes 240.35 seconds. The exact
unfiltered demo-component command also passes 161/161 in 1.37 seconds. Both provider-live
components return their declared no-request `Unsupported` result. The Python code check passes
and the supported suite passes 251/251 in 2.04 seconds. No cases are skipped. Before/after
measurements over all 24 roots and 857 files agree at
`1ff47984b9391096aadfb76e3153d9e8c404fe44dd490f339162d617753ea97f`.
These are the available host-static results collected during the worked-demo phase's validation;
they do not advance phase closure past that lower phase's live gate.

The preceding 2026-10-16 static rows retain their original 857-file source scope. They cover
`bcd5a213574b3026c2bce0279b8012a05c80aca160d96dde5cb4088948dbff9f`, before the
assertion-frame durable-root adoption; none is restamped against the corrected source:

-  2026-10-16 ; `MacBookPro`, native arm64 macOS 26.6.2 (build 25G83),
Apple M1 Max, 64 GiB memory, GHC 9.12.4, Cabal 3.16.1.0, Poetry 2.3.2,
repository-venv Python 3.14.3 ; `cabal build all --ghc-options=-Werror` and
`cabal test all --ghc-options=-Werror` from `core/`,
`cabal build all --ghc-options=-Werror` and `cabal test all --ghc-options=-Werror` from `demo/`,
`poetry run python -m hostbootstrap.check_code` and `poetry run python -m hostbootstrap.test_all`
from the repository root, followed by `cabal build all` and
`cabal test all --test-show-details=direct --test-options=--hide-successes` from `core/` after the
final conditional-pragma edit ; pass ; covers bcd5a213574b3026c2bce0279b8012a05c80aca160d96dde5cb4088948dbff9f
-  2026-10-16 ; `hostbootstrap-portability-arm64-20261016`, aarch64 Ubuntu 24.04.5 LTS
container, Linux 6.8.0-100-generic, carried by `MacBookPro` through Colima, capped at 4 CPUs and 10 GiB
memory with no swap, GHC 9.12.4, Cabal 3.16.1.0, Python 3.12.3, Poetry 2.5.1 ;
`cabal build all -j1` and `cabal test all -j1 --test-show-details=direct --test-options=--hide-successes`
from `core/`, `cabal test all -j1 --test-show-details=direct --test-options=--hide-successes` from `demo/`,
`poetry run python -m hostbootstrap.check_code` and `poetry run python -m hostbootstrap.test_all`
from the repository root, inheriting the published base's `CABAL_DIR=/opt/cache/cabal` ; pass ;
covers bcd5a213574b3026c2bce0279b8012a05c80aca160d96dde5cb4088948dbff9f
-  2026-10-16 ; `matt-caledon-desktop`, native x86_64 Ubuntu 24.04.5 LTS,
Linux 7.0.0-38-generic, AMD Ryzen 7 5700G, 62 GiB memory, GHC 9.12.4, Cabal 3.16.1.0,
Poetry 1.8.2, repository-venv Python 3.12.3 ; `cabal build all` and `cabal test all` from `core/`,
`cabal test all` from `demo/`, `poetry run python -m hostbootstrap.check_code` and
`poetry run python -m hostbootstrap.test_all` from the repository root ; pass ;
covers bcd5a213574b3026c2bce0279b8012a05c80aca160d96dde5cb4088948dbff9f

On 2026-10-16, the two changed demo files make the current 24-root, 857-file scope
`1ff47984b9391096aadfb76e3153d9e8c404fe44dd490f339162d617753ea97f`.
Native x86_64 Linux static validation passes on the metal host; the independently provisioned CPU
gate host is running its own complete gate. At that date the native macOS, Windows, and arm64 Linux
gate hosts have no run against this source.

On 2026-10-16, the native Apple visit records the complete macOS static gate incidentally through
the lower worked-demo phase's base-publication source preflight. This collects the visit's hardware
evidence under § JJ while the worked-demo phase remains the lowest Active phase; it does not close
this phase or advance past that lower phase's live gate.

The gate host is `MacBookPro`, native arm64 macOS 26.6.2 (build 25G83), Apple M1 Max with 64 GiB
memory, GHC 9.12.4, Cabal 3.16.1.0, Poetry 2.3.2, and repository-venv Python 3.14.3. The actual
complete source-preflight legs pass:

- From the repository root, `poetry run python -m hostbootstrap.check_code` passes and
  `poetry run python -m hostbootstrap.test_all` passes 251/251 in 1.71 seconds.
- Fourmolu 0.19.0.1 and HLint 3.10 pass over every configured source root of both Cabal projects
  after the minimal formatting and conditional-pragma corrections.
- From `core/`, `cabal build all --ghc-options=-Werror` passes, then
  `cabal test all --ghc-options=-Werror` passes 2,552/2,552 core cases in 439.26 seconds.
- From `demo/`, `cabal build all --ghc-options=-Werror` and
  `cabal test all --ghc-options=-Werror` pass. The demo component passes 159/159 in 5.51 seconds;
  the complete core component also passes.
- Both workspaces run the provider-live component to its declared no-request `Unsupported`
  disposition. At source-preflight time the focused native direct-Colima lane is not requested;
  Sprint 26.7 records its subsequent opted-in native pass.

The separate exact demo command `cabal test hostbootstrap-demo-test --test-show-details=direct
--test-options=--hide-successes` passes 159/159 in 5.45 seconds. A final plain `cabal build all`
from `core/` passes at 14:37 UTC after the final conditional-pragma edit. The 24-root, 857-file
covers set independently measures
`bcd5a213574b3026c2bce0279b8012a05c80aca160d96dde5cb4088948dbff9f`, matching the preceding
preserved macOS row. The same visit's arm64 Linux gate is recorded next; at that date the native Windows
and x86_64 Linux gate hosts have no run against this source. Every earlier row below retains its original date, source scope,
and digest.

The same Apple visit completes the arm64 Linux gate on 2026-10-16 in
`hostbootstrap-portability-arm64-20261016`, an aarch64 Ubuntu 24.04.5 LTS container on Linux
6.8.0-100-generic. It uses the freshly published CPU/arm64 base
`docker.io/tuee22/hostbootstrap@sha256:c5bedce2f8cc9bcdc82d46eedfda9bb10bbb2837b64d59258a777a18988590cf`,
GHC 9.12.4, Cabal 3.16.1.0, Python 3.12.3, and Poetry 2.5.1. The init-enabled container has no host
bind mounts, Docker socket, or copied registry credential. Its actual cgroup limits are
`cpu.max = 400000 100000`, `memory.max = 10737418240`, and `memory.swap.max = 0`: four CPUs,
10 GiB memory, and no swap.

The real Git metadata and all tracked and untracked nonignored working-tree inputs are copied into
root-owned `/workspace`; the in-project Poetry environment is resolved and installed inside Linux,
and its Python package imports from `/workspace/hostbootstrap`. Both Cabal projects retain their
normal build directories and inherit `CABAL_DIR=/opt/cache/cabal`. Compatible dependency misses
resolve and build normally against the inherited opportunistic store. The complete commands pass:

- From `core/`, `cabal build all -j1` passes in 339.46 seconds, followed by the complete
  `cabal test all -j1 --test-show-details=direct --test-options=--hide-successes` command. The
  assembled core tree contains 2,552 cases and all 17 coverage-manifest rows.
- From `demo/`, `cabal test all -j1 --test-show-details=direct --test-options=--hide-successes`
  passes in 548.93 seconds including compilation. The full core component passes 2,552/2,552 in
  165.60 seconds, and the demo component passes 159/159 in 1.45 seconds.
- From the repository root, `poetry run python -m hostbootstrap.check_code` passes in 3.40 seconds,
  and `poetry run python -m hostbootstrap.test_all` passes its 251-case suite in 3.14 seconds
  including the Python runner.

Both Cabal workspaces compile and run the provider-live component to its declared no-request
`Unsupported` disposition; the native direct-Colima lane also reports not requested. The 17-row
coverage manifest retains the macOS case counts: POSIX ownership and guest-alias rows exercise the
Linux kernel here, while Windows ownership and wall rows assert their declared refusal. This is
arm64 Linux host-static evidence collected during the same hardware visit while the lower worked-demo
phase's live gate is running; its later closure does not change the Linux gate's scope.

The whole five-command gate starts at 15:18:36.203 UTC and exits 0 at 15:38:07.226 UTC after
1,171.02 seconds. Independent measurements before and after agree on all 857 covered files:
`bcd5a213574b3026c2bce0279b8012a05c80aca160d96dde5cb4088948dbff9f`. After the worked-demo and
Apple phases close, a post-closure documentation snapshot is copied into this gate host and
`cabal test hostbootstrap-core-test -j1 --test-show-details=direct --test-options='--pattern DocValidatorSpec'`
from `core/` exits 0 at 18:06:31 UTC, passing 11/11 in 3.65 seconds (6.99 seconds for the command). The 857-file source digest
is unchanged. The exact owned container is removed at 18:06:45 UTC; ambient containers, images,
and Docker context are preserved. Later evidence-wording corrections are validated on the native
macOS gate host, with no covered-source change. At the end of that Apple visit the native Windows
and x86_64 Linux gate hosts have no run against this source.

The same 2026-10-16 native macOS visit refreshes the full core suite against the finalized
conditional pragmas: `cabal test all --test-show-details=direct --test-options=--hide-successes`
from `core/` exits 0 at 16:05 UTC with 2,552/2,552 in 453.84 seconds and the provider-live component's
expected no-request `Unsupported` result. Both Python host-static commands pass again; the runner
passes 251/251 in 1.89 seconds. The demo workspace's complete build/test already postdates the final
pragma edits. No covered source changes during these refreshes. After recording the Linux cleanup
and final evidence-wording corrections, the native focused `DocValidatorSpec` passes 11/11 in
3.29 seconds. The index and phase headers agree, and `git diff --check` passes.

On 2026-10-16, the native NVIDIA visit collects the x86_64 Linux static gate on
`matt-caledon-desktop`, Ubuntu 24.04.5 LTS, Linux 7.0.0-38-generic, AMD Ryzen 7 5700G
(16 logical CPUs), 62 GiB memory, GHC 9.12.4, Cabal 3.16.1.0, Poetry 1.8.2, and
repository-venv Python 3.12.3. The Poetry environment is resolved and installed locally. Selecting the
required installed GHC 9.12.4 resolves the host's initial GHC 9.14.1 demo solver refusal without
source changes. Every command leg of this phase's gate passes on this gate host:

- From `core/`, plain `cabal build all` passes, followed by plain `cabal test all` with
  2,552/2,552 cases in 176.98 seconds.
- From `demo/`, plain `cabal test all` passes 159/159 demo cases in 1.23 seconds and
  2,552/2,552 core cases in 182.38 seconds.
- Both workspaces compile and run the provider-live component to its declared no-request
  `Unsupported` disposition. The core suite reports the native direct-Colima lane as not requested;
  native POSIX ownership cases execute and Windows rows assert their declared refusals.
- From the repository root, `poetry run python -m hostbootstrap.check_code` passes with Ruff
  0.17.1, Black 25.12.0, and mypy 1.20.2; `poetry run python -m hostbootstrap.test_all` passes
  251/251 in 2.05 seconds.

The gate completes at 19:20 UTC. Independent before/after measurements agree over all 24 roots
and 857 files at `bcd5a213574b3026c2bce0279b8012a05c80aca160d96dde5cb4088948dbff9f`.
This is the same visit's available host-static evidence under § JJ, collected while the lower
NVIDIA acceptance remains Active; it does not advance phase closure past that live gate.
At that date the native Windows gate host is the one gate host without a run against this source set.

On 2026-09-14, the x86_64 Linux gate host `matt-junction` passes `cabal build all` and
`cabal test all` from `core/` at 2,546/2,546 in 200.71 seconds, the Python code check, and the
Python suite at 251/251 with the coverage configuration's `fail_under = 100` satisfied at
1,413/1,413 statements. Its digest predates the ownership corrections below. That row records the core and Python
legs; it does not record the `demo/` leg of § JJ's complete host static gate.

On 2026-09-16, the Apple visit records the complete macOS gate on `MacBookPro`, native arm64
macOS 26.6.2 (build 25G83), Apple M1 Max with 64 GiB memory, GHC 9.12.4, Cabal 3.16.1.0,
Python 3.14.3, and Poetry 2.3.2. The repository Poetry environment is resolved from `pyproject.toml`.

- From `core/`, `cabal build all` passes in 199.40 seconds and
  `cabal test all --test-show-details=direct` passes 2,546/2,546 in 381.88 seconds
  (391.90 seconds including component work).
- From `demo/`, `cabal test all --test-show-details=direct` passes the 151-case demo component,
  the provider-live component's declared no-request result, and 2,546/2,546 core cases in
  406.31 seconds; the complete workspace command takes 521.53 seconds.
- From the repository root, `poetry run python -m hostbootstrap.check_code` passes and
  `poetry run python -m hostbootstrap.test_all` passes 251/251 in 1.71 seconds.

The POSIX ownership and process cases execute against Darwin; unavailable Windows rows assert their
declared refusals. The native direct-Colima lane has its separate live result in Sprint 26.5.
The 823 covered files measure `6186d83e0e060bf70b4090ee8176abf944debb25ebb5ad6fc7176e99df1ab2b0`.

The same visit records the complete arm64 Linux gate in `hostbootstrap-portability-arm64-20260916`,
an aarch64 Ubuntu 24.04.4 LTS container on Linux 6.8.0-100-generic through Colima 0.10.3.
It uses published CPU/arm64 base digest
`sha256:3634916e85b1fda411ae671a4bca2f72745e0bd106e2e9efebccc25415e0bc49`, the image's own
GHC 9.12.4 and Cabal 3.16.1.0, Python 3.12.3, and Poetry 2.4.1. Docker's `--init` supplies a
reaping PID 1. The covered source is byte-identical to the macOS gate's. The Python environment is
resolved inside this gate host with `POETRY_VIRTUALENVS_CREATE=true` and
`POETRY_VIRTUALENVS_IN_PROJECT=true`, overriding the base image's system-environment defaults.

- From `core/`, `cabal build all` passes in 275.26 seconds and
  `cabal test all --test-show-details=direct` passes 2,546/2,546 in 142.49 seconds
  (243.08 seconds including component work).
- From `demo/`, `cabal test all --test-show-details=direct --test-options=--hide-successes` passes
  151/151 demo cases in 1.09 seconds and 2,546/2,546 core cases in 147.97 seconds.
  The complete workspace command takes 371.76 seconds.
- The repository Python code check passes, and its suite passes 251/251 in 1.89 seconds.

The Linux POSIX rows execute against the guest kernel. Both Cabal workspaces compile and run the
provider-live component with its declared no-request `Unsupported` result; the core suite likewise
reports its direct-Colima lane as not requested. The two POSIX gate hosts report the same core total.

After recording these rows, the focused `DocValidatorSpec` run passes 11/11 on each gate host
(3.42 seconds on macOS and 3.32 seconds on arm64 Linux). The container's final source measurement
still matches `6186d83e0e060bf70b4090ee8176abf944debb25ebb5ad6fc7176e99df1ab2b0`, and the temporary gate
container is removed.

On 2026-09-16, the Windows visit's ownership compilation corrections expire the earlier rows'
covered-source claims. The complete native Windows gate then passes on Windows 11 Home 10.0.26200,
AMD Ryzen 7 5700G, GHC 9.12.4, Cabal 3.16.1.0, Poetry 2.4.1, and repository-venv Python 3.14.7.
These are the same runs used to validate the ownership phase, so this entry records shared evidence
without advancing past the earlier open acceptance phases.

- From `core/`, `cabal build all` passes, and the complete test command passes
  2,541/2,541 in 370.93 seconds (528.74 seconds including component compilation).
- From `demo/`, the complete workspace command passes 151/151 demo cases in 5.47 seconds and
  2,541/2,541 core cases in 368.57 seconds; the workspace command takes 703.01 seconds.
- The repository Python code check passes, and the Python suite passes 251/251 in 4.01 seconds.

Both workspaces run the provider-live component with its declared no-request `Unsupported` result.
The native Windows ownership and host-wall cases exercise the Win32 kernel; POSIX-only rows assert
their declared refusals. The five-case difference from the POSIX totals follows the source conditions
listed in Sprint 29.1. The 823 covered files measure
`f87e2c335a541d015248234b288f9ea5e8a457d65724335883a71f25f82497f9`.

The subsequent short-close correction adds two regression cases. Against the settled source, the
complete native Windows gate passes again: core build plus 2,543/2,543 cases in 413.56 seconds;
demo workspace 151/151 in 5.47 seconds plus 2,543/2,543 core cases in 439.78 seconds; Python code check
and 251/251 tests in 6.42 seconds. Both workspaces run the declared no-request provider-live component.
The same Windows host and toolchain are used, and the 823 covered files now measure
`b50f67e53015c4c35f1f4e329069ba8889d9e5278dab0fe248de8a67bddfb367`.

The same visit passes every leg on an independently provisioned x86_64 Linux host, a container on the
Windows gate host, as recorded in its dated evidence below. The host uses published CPU/amd64 base digest
`sha256:64ccb7f28c96c8c4810bae44719118bf49fbed4700f93919d4d5b06cb22a36d8`, Docker's `--init`, and
an in-project Poetry environment resolved from `pyproject.toml`. The working-tree bytes and checkout
metadata are copied into its Linux filesystem; no project ensure or provider step provisions this gate.

- Core build passes; the complete core suite passes 2,548/2,548 in 216.57 seconds.
- Demo build and its focused 151-case component pass; the complete demo workspace passes its demo
  component and 2,548/2,548 core cases in 174.20 seconds.
- The Python code check passes, and the Python suite passes 251/251 in 1.86 seconds.

The first Python attempt lacks checkout metadata and correctly hides the maintainer commands; copying
that metadata resolves the gate setup error without a source change. Both Cabal workspaces run the
provider-live component with its declared no-request result. The core suite likewise reports its
Apple-only live lane as not requested. The Linux measurement matches the Windows row's 823-file digest.
After the evidence update, `DocValidatorSpec` passes 11/11 on Windows in 4.77 seconds and on x86_64
Linux in 3.50 seconds. The temporary gate container and its dedicated WSL distribution are removed
before the live demo gate starts.

After the session-journal and canonical-resource corrections, the final native Windows gate passes
again on the same host and toolchain. Core build and all 2,547 cases pass in 511.60 seconds; the
provider-live component returns its declared no-request result. Demo build and focused 151-case tests
pass (5.57 seconds), then the complete demo workspace passes 151 demo cases (5.54 seconds), the
provider-live component, and 2,547 core cases (402.99 seconds). The complete demo command takes
611.58 seconds. Python code checks pass, with 251/251 tests in 7.92 seconds. The current 823-file
measurement is `f35c89016994f5470e24b50e56c7bb180f12d79334251f4ac012ac60d2ab836a`.

The final x86_64 Linux gate also passes in the independently provisioned replacement container
`hb-linux-static2-20260916`, using the same published base and versions. Core build succeeds and both
Cabal components record `Pass`; the core executable enumerates 2,552 cases. Demo build and the focused
151-case component pass, then the full workspace passes its demo and provider-live components plus
2,552/2,552 core cases in 211.42 seconds. Python checks pass and all 251 Python cases pass in
2.92 seconds. Linux covered-source bytes match the final Windows measurement above. These are shared
static gate results; the incomplete earlier live phase prevents later acceptance phases from closing.
The updated documentation validator passes 11/11 on Windows in 4.81 seconds and on Linux in
3.44 seconds. Independent digest measurements on both hosts agree for all deferred phase path sets.
After validation, the temporary Linux container and its dedicated WSL distribution are removed, and
the idle WSL utility VM is shut down.

On 2026-09-17, the native Linux visit records the complete header gate against the corrected real-kernel
replacement fixtures. Core passes 2,552 cases in 176.58 seconds; the full demo workspace passes 2,552
core cases in 175.82 seconds and 151 demo cases in 0.69 seconds. Both workspaces run the declared
no-request provider-live component. Python code checks pass and 251 tests pass in 1.65 seconds.
The 823-file digest is `d3ba074e8cff0e8546bf2352ecbaea2a2cf220f03f77cdff6ab3d05fca9570e9`.
This is shared static evidence from the earlier phases, not closure of the remaining acceptance work.

On 2026-09-17, the Windows visit records the complete header gate host-native on
native x86_64 Windows 11 Home 10.0.26200, AMD Ryzen 7 5700G with 15.87 GiB, GHC 9.12.4,
Cabal 3.16.1.0, Poetry 2.4.1, and repository-venv Python 3.14.7. The substrate detector classifies the
host `windows-gpu` (amd64) and the fail-fast host minimums pass. The Poetry environment is resolved
from `pyproject.toml` on this gate host rather than replaying another family's lock, which is what
makes the Python leg evidence about this family's own resolved toolchain.

- From `core/`, `cabal build all` passes warning-clean in 138.97 seconds, and the complete
  test command passes 2,547/2,547 in 402.70 seconds (435.10 seconds for the complete Cabal command).
- From `demo/`, the complete workspace command passes its 151-case demo component in
  5.45 seconds and 2,547/2,547 core cases in 395.64 seconds; the complete command takes
  437.03 seconds.
- Both workspaces compile and run the `hostbootstrap-provider-live-linux-cpu` component, which
  reports its declared no-request `Unsupported` result. The core suite likewise reports its
  direct-Colima lane as not requested.
- From the repository root, `poetry run python -m hostbootstrap.check_code` passes in 8.82 seconds
  and `poetry run python -m hostbootstrap.test_all` passes 251/251 in 3.95 seconds.

The native Windows ownership and host-wall cases exercise the Win32 kernel, while the POSIX-only
rows assert their declared refusals. The core total is five cases below the 2,552 the x86_64 Linux
row reports, which is exactly the source selection enumerated in Sprint 29.1 rather than a difference
this run introduced. The 823 covered files measure
`d3ba074e8cff0e8546bf2352ecbaea2a2cf220f03f77cdff6ab3d05fca9570e9`, byte-identical to the native
x86_64 Linux row above, so the two families record one measured tree on that date. The focused
`DocValidatorSpec` run passes 11/11 on this gate host in 6.16 seconds.

The first `cabal build all --enable-tests` attempt in `demo/` aborted with the GHC RTS internal error
`evacuate: strange closure type -1570714288`, and the identical command passed on immediate retry
with no source, toolchain, or flag change. That is the same intermittent-corruption signature
Sprint 28.5 records on this host from a different program, and it is named here so the next visit
does not read it as a source defect. Every gate leg above is a clean pass.

Separately, `hostbootstrap --help` from the repository Poetry environment aborts on this gate host
with `UnicodeEncodeError` writing U+2192 to a cp1252 stdout, on a Python whose `sys.stdout.encoding`
is the console code page. This is a native-Windows defect in the Python bootstrapper's help
rendering rather than a platform limit, and no gate leg invokes it: the `check-code` command's short
help in `hostbootstrap/cli.py` carries the arrow, and Click prints it in the command listing. The repair
and its regression case belong to the Python pre-binary floor phase, which owns `hostbootstrap/cli.py`;
this phase records the observation and makes no claim about `--help` rendering.

On 2026-09-30, the native Linux/NVIDIA visit records the complete header gate on `matt-junction` again,
now on Ubuntu 24.04.5 LTS and Linux 7.0.0-31-generic with GHC 9.12.4, Cabal 3.16.1.0, Python 3.12.3, and
Poetry 2.4.1. From `core/`, `cabal build all` passes and the complete test command passes 2,552/2,552 in
216.68 seconds. From `demo/`, `cabal build all` and the focused 151-case component pass, and the complete
workspace command passes 151/151 demo cases in 0.83 seconds and 2,552/2,552 core cases in 204.28 seconds.
Both workspaces run the provider-live component to its declared no-request refusal. The Python code
check passes, and 251/251 Python tests pass in 1.55 seconds. The 823 covered files measure
`d3ba074e8cff0e8546bf2352ecbaea2a2cf220f03f77cdff6ab3d05fca9570e9`, the tree the native Windows row
records, so both rows describe one measured tree at that visit. The same visit closes the NVIDIA
acceptance.

On 2026-10-14, the Apple visit records the complete macOS gate on `MacBookPro`, native arm64 macOS 26.6.2
(build 25G83), Apple M1 Max with 64 GiB memory, GHC 9.12.4, Cabal 3.16.1.0, Python 3.14.3, and Poetry 2.3.2.
The repository Poetry environment is resolved from `pyproject.toml`. The original 823-file covers set measures
`d3ba074e8cff0e8546bf2352ecbaea2a2cf220f03f77cdff6ab3d05fca9570e9` before the legs, after the live Apple
matrix, and after the arm64 Linux legs, matching the Windows and x86_64 Linux measurements recorded before
that visit. This covers set omits `demo/`; these runs precede the shared teardown correction and the
expanded current covers set.

- From `core/`, `cabal build all` passes in 143.35 seconds and
  `cabal test all --test-show-details=direct --test-options=--hide-successes` passes 2,552/2,552 in
  451.44 seconds (550.15 seconds for the whole command).
- From `demo/`, `cabal test all -j1 --test-show-details=direct --test-options=--hide-successes` passes the
  151-case demo component in 5.44 seconds and 2,552/2,552 core cases in 445.86 seconds (700.28 seconds for
  the whole command).
- From the repository root, `poetry run python -m hostbootstrap.check_code` passes and
  `poetry run python -m hostbootstrap.test_all` passes 251/251 in 1.63 seconds.

Both workspaces run the provider-live component to its declared no-request `Unsupported` result, and the core
suite reports its direct-Colima lane as not requested; [Sprint 26.6](phase-26-apple-silicon-substrate.md)
records that lane live. The fixed coverage manifest (17 rows) exercises the POSIX ownership, host-wall, and
shipped guest-alias rows against the Darwin kernel, while its eleven Windows ownership cases and three of the
four `WslGlobalWallWindowsSpec` cases assert their declared refusals.

The same visit records the complete arm64 Linux gate in `hostbootstrap-portability-arm64-20261014`, an aarch64
Ubuntu 24.04.4 LTS container on Linux 6.8.0-100-generic with 9 CPUs, carried by the Apple visit through Colima
0.10.3. It uses published CPU/arm64 base digest
`sha256:3634916e85b1fda411ae671a4bca2f72745e0bd106e2e9efebccc25415e0bc49`, the image's own GHC 9.12.4 and
Cabal 3.16.1.0, Python 3.12.3, and Poetry 2.4.1, and Docker's `--init` supplies a reaping PID 1. That base is
the unrepublished arm64 publication described in [Sprint 26.6](phase-26-apple-silicon-substrate.md). The
working-tree bytes and checkout metadata are copied into the container's own filesystem with no bind mount, and
no project ensure or provider step provisions this gate host. The Python environment is resolved inside it with
`POETRY_VIRTUALENVS_CREATE=true` and `POETRY_VIRTUALENVS_IN_PROJECT=true`, overriding the base image's
system-environment defaults. The covered source measures the same digest inside the container before and after
the legs.

- From `core/`, `cabal build all` passes in 254 seconds and
  `cabal test all --test-show-details=direct --test-options=--hide-successes` passes 2,552/2,552 in
  136.67 seconds (231 seconds for the whole command).
- From `demo/`, `cabal test all -j1 --test-show-details=direct --test-options=--hide-successes` passes 151/151
  demo cases in 0.99 seconds and 2,552/2,552 core cases in 135.08 seconds (441 seconds for the whole command).
- The repository Python code check passes, and its suite passes 251/251 in 1.88 seconds.

The Linux POSIX rows execute against the guest kernel, both workspaces run the provider-live component to its
declared no-request `Unsupported` result, and the same 17-row coverage manifest reports the same rows and
counts the macOS gate host reports. The two POSIX gate hosts report the same core total. At that visit,
these runs and the 2026-09-30 native x86_64 Linux and 2026-09-17 native Windows runs record one original
823-file covered tree. That
historical agreement does not establish macOS or arm64 Linux acceptance of the later teardown correction
or the expanded current source set. After recording these rows, the focused
`DocValidatorSpec` run passes 11/11 on the macOS gate host (3.03 seconds) and, inside the container before its
removal, on the arm64 Linux gate host (3.01 seconds). The temporary gate container and the
base image it pulled are removed, and the ambient engine's container list, image list, and Colima listing are
byte-identical to their pre-visit comparison.

On 2026-10-15 the native Windows visit repeats the entire header gate on Windows 11 Home
10.0.26300.9457 with the same Ryzen 7 5700G, now 63.87 GiB visible memory, GHC 9.12.4,
Cabal 3.16.1.0, repository-venv Python 3.14.7, and Poetry 2.4.1. The core build passes;
the complete core suite passes 2,547/2,547 in 403.76 seconds after the compatible dependency
graph refresh. Both Python legs pass, with 251/251 tests in 11.29 seconds. The demo build and
complete workspace test command use the isolated `.build/host-static` directory while the
repository bootstrapper builds its executable in the ordinary workspace: 159/159 demo cases
pass in 5.60 seconds and 2,547/2,547 core cases pass in 384.59 seconds. Both workspaces also
pass the provider-live component's declared no-request refusal. The eight added demo cases
exercise current protected teardown records and entries; the first demo attempt's spec-only
type errors are corrected before the complete successful rerun. No passing composed gate is
inferred from its initially passing core component alone.

This phase's covers set includes the demo source, tests, package and project descriptions, and the
fixtures its static gate reads. Omitting those inputs left a gap: a changed host-native consumer
could retain the old digest even though the declared gate includes the complete demo workspace.
The 2026-10-15 Windows gate above exercises the corrected consumer and every added input, with no
covered-source changes after its pass. The expanded 857-file set measures
`52c01c3d47e20fd75c82c1d64acf5681cf03fb9852693e0896939a5a2edf60d2`, which the dated row below preserves.

The same visit records the complete x86_64 Linux gate inside `hostbootstrap-demo-vm`, Ubuntu
24.04.5 LTS on Linux 6.18.33.2-microsoft-standard-WSL2, carried by `DESKTOP-R6BTBVS` on native
Windows 11 Home 10.0.26300.9457. This Linux gate host has six CPUs, 10 GiB memory, and an 80 GiB
VHD, with GHC 9.12.4, Cabal 3.16.1.0, Python 3.12.3, and Poetry 2.4.1. The real checkout metadata
is copied into its Linux filesystem, its Poetry lock is resolved on Linux, and its in-project Poetry
environment is installed there. Independent Windows and guest measurements agree before and after
the gate: all 857 covered files measure
`52c01c3d47e20fd75c82c1d64acf5681cf03fb9852693e0896939a5a2edf60d2` on both hosts.

The native Cabal commands inherit `CABAL_CONFIG=/root/.config/hostbootstrap-phase28/cabal.config`,
which selects the already populated `/root/hostbootstrap/demo/.build/cabal-store` and one build job.
Both workspaces use their standard build directories so nested compiler probes inherit the same
dependency store. The complete commands and their observed results are:

- From `core/`, `cabal build all -j1` passes in 157.59 seconds, then
  `cabal test all -j1 --test-show-details=direct --test-options=--hide-successes` passes in
  486.40 seconds including compilation; the core suite passes 2,552/2,552 in 327.64 seconds.
- From `demo/`, `cabal test all -j1 --test-show-details=direct --test-options=--hide-successes`
  passes in 536.66 seconds. The demo component passes 159/159 in 2.08 seconds, followed by
  2,552/2,552 core cases in 326.72 seconds.
- Both Cabal workspaces run the provider-live component to its declared no-request `Unsupported`
  result. The Linux and Windows core totals retain the five-case difference described in Sprint 29.1.
- From the repository root, `poetry run python -m hostbootstrap.check_code` passes in 3.25 seconds,
  and `poetry run python -m hostbootstrap.test_all` passes 251/251 in 3.31 seconds of pytest
  execution, with the complete Python runner taking 4.57 seconds.

The durable runner `phase28-linux-static-20261015` exits 0 at 2026-10-15 21:41:23 UTC after
1,214.41 seconds. This is Linux host-static evidence; Sprint 24.49 and Sprint 28.5 separately
record the completed Production and live Harness gates.

The exact 2026-10-15 Windows and x86_64 Linux gate-evidence rows are retained for their expanded
857-file source scope. They predate the formatter update and establish no pass of the formatted tree:

- 2026-10-15 ; `DESKTOP-R6BTBVS`, native x86_64 Windows 11 Home 10.0.26300.9457, AMD Ryzen 7 5700G,
63.87 GiB, GHC 9.12.4, Cabal 3.16.1.0, repository-venv Python 3.14.7, Poetry 2.4.1 ; `cabal build all`
and `cabal test all --test-options=--hide-successes` from `core/`,
`cabal build all --builddir=.build/host-static` and
`cabal test all --builddir=.build/host-static --test-options=--hide-successes` from `demo/`,
`poetry run python -m hostbootstrap.check_code` and `poetry run python -m hostbootstrap.test_all`
from the repository root ; pass ; covers 52c01c3d47e20fd75c82c1d64acf5681cf03fb9852693e0896939a5a2edf60d2
- 2026-10-15 ; `hostbootstrap-demo-vm`, x86_64 Ubuntu 24.04.5 LTS,
Linux 6.18.33.2-microsoft-standard-WSL2 on `DESKTOP-R6BTBVS`, native Windows 11 Home 10.0.26300.9457,
6 CPUs, 10 GiB memory, 80 GiB VHD, GHC 9.12.4, Cabal 3.16.1.0, Python 3.12.3, Poetry 2.4.1 ;
`cabal build all -j1` and `cabal test all -j1 --test-show-details=direct --test-options=--hide-successes`
from `core/`, `cabal test all -j1 --test-show-details=direct --test-options=--hide-successes` from `demo/`,
`poetry run python -m hostbootstrap.check_code` and `poetry run python -m hostbootstrap.test_all`
from the repository root, with inherited `CABAL_CONFIG=/root/.config/hostbootstrap-phase28/cabal.config`
selecting `/root/hostbootstrap/demo/.build/cabal-store` ; pass ;
covers 52c01c3d47e20fd75c82c1d64acf5681cf03fb9852693e0896939a5a2edf60d2

The earlier dated rows below retain their original commands, toolchains, results, and narrower
823-file covers measurements. They establish their recorded runs, not current acceptance of the
expanded source set; none is remeasured against a tree that host did not test.

Those measurements covered exactly `core/hostbootstrap-core/src`, `core/hostbootstrap-core/internal`,
`core/hostbootstrap-core/app`, `core/hostbootstrap-core/test`,
`core/hostbootstrap-core/provider-live`, `core/hostbootstrap-core/dhall`,
`core/hostbootstrap-core/hostbootstrap-core.cabal`, `core/cabal.project`,
`hostbootstrap`, `tests`,
`pyproject.toml`.

- 2026-10-14 ; `hostbootstrap-portability-arm64-20261014`, aarch64 Ubuntu 24.04.4 LTS
  container, Linux 6.8.0-100-generic, carried by `MacBookPro` through Colima 0.10.3, GHC 9.12.4,
  Cabal 3.16.1.0, Python 3.12.3, Poetry 2.4.1 ; `cabal build all` and
  `cabal test all --test-show-details=direct --test-options=--hide-successes` from `core/`,
  `cabal test all -j1 --test-show-details=direct --test-options=--hide-successes` from `demo/`,
  `poetry run python -m hostbootstrap.check_code` and `poetry run python -m hostbootstrap.test_all`
  from the repository root ; pass ; covers `d3ba074e8cff0e8546bf2352ecbaea2a2cf220f03f77cdff6ab3d05fca9570e9`.
- 2026-10-14 ; `MacBookPro`, native arm64 macOS 26.6.2 (build 25G83), Apple M1 Max,
  GHC 9.12.4, Cabal 3.16.1.0, Python 3.14.3, Poetry 2.3.2 ; `cabal build all` and
  `cabal test all --test-show-details=direct --test-options=--hide-successes` from `core/`,
  `cabal test all -j1 --test-show-details=direct --test-options=--hide-successes` from `demo/`,
  `poetry run python -m hostbootstrap.check_code` and `poetry run python -m hostbootstrap.test_all`
  from the repository root ; pass ; covers `d3ba074e8cff0e8546bf2352ecbaea2a2cf220f03f77cdff6ab3d05fca9570e9`.

- 2026-09-30 ; `matt-junction`, native x86_64 Ubuntu 24.04.5 LTS,
  Linux 7.0.0-31-generic, GHC 9.12.4, Cabal 3.16.1.0, Python 3.12.3, Poetry 2.4.1 ;
  `cabal build all` and `cabal test all --test-show-details=direct --test-options=--hide-successes`
  from `core/`, `cabal test all -j1 --test-show-details=direct --test-options=--hide-successes` from `demo/`,
  `poetry run python -m hostbootstrap.check_code` and `poetry run python -m hostbootstrap.test_all`
  from the repository root ; pass ; covers `d3ba074e8cff0e8546bf2352ecbaea2a2cf220f03f77cdff6ab3d05fca9570e9`.
- 2026-09-16 ; `hb-linux-static2-20260916`, x86_64 Ubuntu 24.04.4 LTS container
  with a reaping init, Linux 6.18.33.2-microsoft-standard-WSL2, manually provisioned through
  `hostbootstrap-portability-amd64-20260916b` on the Windows gate host, GHC 9.12.4, Cabal 3.16.1.0,
  Python 3.12.3, Poetry 2.4.3 ; `cabal build all` and
  `cabal test all --test-show-details=direct --test-options=--hide-successes` from `core/`,
  `cabal test all -j1 --test-show-details=direct --test-options=--hide-successes` from `demo/`,
  `poetry run python -m hostbootstrap.check_code` and `poetry run python -m hostbootstrap.test_all`
  from the repository root ; pass ; covers `f35c89016994f5470e24b50e56c7bb180f12d79334251f4ac012ac60d2ab836a`.
- 2026-09-16 ; `MacBookPro`, native arm64 macOS 26.6.2 (build 25G83), Apple M1 Max,
  GHC 9.12.4, Cabal 3.16.1.0, Python 3.14.3, Poetry 2.3.2 ; `cabal build all` from `core/`,
  `cabal test all --test-show-details=direct` from both `core/` and `demo/`,
  `poetry run python -m hostbootstrap.check_code` and `poetry run python -m hostbootstrap.test_all`
  from the repository root ; pass ; covers `6186d83e0e060bf70b4090ee8176abf944debb25ebb5ad6fc7176e99df1ab2b0`.
- 2026-09-16 ; `hostbootstrap-portability-arm64-20260916`, aarch64 Ubuntu 24.04.4 LTS
  container, Linux 6.8.0-100-generic, carried by `MacBookPro` through Colima 0.10.3, GHC 9.12.4,
  Cabal 3.16.1.0, Python 3.12.3, Poetry 2.4.1 ; `cabal build all` and
  `cabal test all --test-show-details=direct` from `core/`,
  `cabal test all --test-show-details=direct --test-options=--hide-successes` from `demo/`,
  `poetry run python -m hostbootstrap.check_code` and `poetry run python -m hostbootstrap.test_all`
  from the repository root ; pass ; covers `6186d83e0e060bf70b4090ee8176abf944debb25ebb5ad6fc7176e99df1ab2b0`.

#### Remaining Work

None.

### Sprint 29.6: Host-portability acceptance of the current source tree [Active]

**Status**: Active
**Implementation**: none — this sprint records a run
**Substrates**: none
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Establish host-portability acceptance against the source tree whose paths this phase's
`**Evidence covers**` names. The documentation-validator and digest changes in the governance phase
expire all four recorded gate-host claims under § C. Each dated result retains the digest it exercised;
a new digest is recorded only with the run that establishes it.

#### Deliverables

- The phase's declared `cabal build all` from `core/` and complete host static gate (§ JJ) pass on each
  declared gate host: Windows, macOS, x86_64 Linux, and arm64 Linux.
- Each host's dated evidence records its actual commands, toolchain, results, and measured covers digest.

#### Validation

Run the complete phase gate on all four declared gate hosts, including the `demo/` leg and both Python
legs of § JJ. Record the source digest before and after each run to confirm it names the tested tree.
This sprint has no current-tree gate-host runs.

A supplementary focused Windows run on 2026-11-06 is interrupted during an executable-identity
copy case: Microsoft Defender classifies the generated test program as
`Program:Win32/Contebrew.A!ml` (threat 251873) and quarantines the binary and its temporary copy.
The executable is absent afterwards. The interrupted process returns 0 without a completed
case total, so it establishes no passing runtime or acceptance evidence. Both inherited-input
and null-input control launches then fail before process creation because the binary is absent.
Windows security settings are unchanged. This is an environment interruption; it is not a
replacement gate or a passing native-host result.

#### Remaining Work

- Run `cabal build all` from `core/` and the complete host static gate (§ JJ) on Windows, macOS,
  x86_64 Linux, and arm64 Linux gate hosts.
- Review the generated test-program quarantine in Windows Security before the native Windows
  runtime gate. The interrupted focused attempt is not passing evidence; the complete phase
  gate still has to run after the final covered-source changes.
- Hold the suite to each host's default open-file limit. On 2026-12-15 the first complete `cabal test all` from
  `core/` in the x86_64 Ubuntu 24.04.5 CPU guest, whose soft limit is the Ubuntu default of 1,024, failed 95 of
  6,123 cases with “Too many open files”. The same suite passed all 6,123 with the soft limit at 1,048,576, and a
  sampler of the test process saw 15 to 20 descriptors at rest and a high-water of 790, because about 430 uses of
  the lazy readFile in 52 core and demo test sources keep their descriptors until a major collection. Replace
  them with strict reads and record each gate host's run at that host's default limit. Editing those test
  sources expires every Done phase whose scope lists them (§ C), so the sweep follows the lower phases' closure
  and its evidence refresh is owed in the same change.
- Record each actual dated result and measured covers digest before marking the sprint and phase `Done`.

### Sprint 29.7: Native quality acceptance [Planned]

**Status**: Planned
**Substrates**: none (static)
**Contracts checked**: [code checks](../documents/engineering/code_check_doctrine.md), [platform testing](../documents/engineering/testing.md).

#### Objective

Build and run the documentation and AST tools as ordinary native processes on native macOS, Windows 11, x86_64 Ubuntu and arm64 Ubuntu.

#### Deliverables

One host-native quality-tool receipt for each supported gate host. Each records the actual compiler, source selection, platform branches, checker and policy identity.

#### Validation

Run the four-leg static gate on each outer host. Verify source inventory, UTF-8, case/path handling, required CPP coverage, tool/policy identity and retained warnings. Missing or foreign-host evidence keeps that host outstanding.

#### Remaining Work

Qualify the final unchanged source and common tooling on each named native host.

## Recorded runs

These dated rows cover the commands and inputs recorded at the time. The current gate additionally
requires the open qualifications above.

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
**Gate evidence**: 2026-10-21 ; `matt-caledon-desktop`, native x86_64 Ubuntu 24.04.5 LTS,
Linux 7.0.0-38-generic, GHC 9.12.4, Cabal 3.16.1.0, Poetry 1.8.2,
repository-venv Python 3.12.3 ; `cabal build all` and plain `cabal test all` from `core/`,
`cabal build all` and plain `cabal test all` from `demo/`,
`poetry run python -m hostbootstrap.check_code` and
`poetry run python -m hostbootstrap.test_all` from the repository root ; pass ;
covers b53b1dffdc3ba5a75abfe5c000f1a6766e3dda0328ad34f40ed62fb290314328
**Gate evidence**: 2026-10-22 ; `DESKTOP-R6BTBVS`, native x86_64 Windows 11 Home
10.0.26300.9457, AMD Ryzen 7 5700G, 63.87 GiB, GHC 9.12.4, Cabal 3.16.1.0,
Poetry 2.4.1, repository-venv Python 3.14.7 ; `cabal build all` from `core/`,
`cabal test all --test-show-details=direct --test-options=--hide-successes` from both
`core/` and `demo/`, `poetry run python -m hostbootstrap.check_code` and
`poetry run python -m hostbootstrap.test_all` from the repository root ; pass ;
covers b53b1dffdc3ba5a75abfe5c000f1a6766e3dda0328ad34f40ed62fb290314328

## Remaining Work

- Sprint 29.6: re-run the complete declared gate on all four gate hosts and record each host's dated
  evidence against its measured covered-source digest.

- Sprint 29.7: Qualify the final unchanged source and common tooling on each named native host.

## Documentation Requirements

**Engineering contracts:**
- `documents/engineering/testing.md` — the gate-host term, the five harness rules, and where the dated
  cross-family evidence lives.

**Cross-references to verify:**
- `DEVELOPMENT_PLAN/README.md` records the dated runs against this phase rather than repeating them in each
  baseline phase.
- `development_plan_standards.md` § JJ names this phase as the owner of cross-family confirmation.
