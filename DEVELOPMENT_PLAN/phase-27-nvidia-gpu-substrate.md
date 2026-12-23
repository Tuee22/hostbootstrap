# Phase 27 — NVIDIA GPU substrate

**Status**: Done
**Depends on**: Phase 24 (the worked demo)
**Substrates**: nvidia
**Gate**: one composite gate, every part of it run on the one machine this phase declares — an x86_64 Linux machine
with an NVIDIA GPU (`linux/cuda`) — so nothing in it needs a second machine. The live matrix is the repository
Python-bootstrapper `poetry run hostbootstrap run --project-root demo test run --gate nvidia-gpu all`
reporting every required case passed on a native Linux host with an NVIDIA GPU, followed by the terminal ownership audit
Require the independently observed native Ubuntu/NVIDIA browser/variant/backend roster and final cleanup.
On the x86_64 Linux gate host that same machine is, `cabal build all` from `core/`, plus all four commands of the
[host static gate (§ JJ)](development_plan_standards.md#jj-host-portable-static-gate-and-test-harness), pass
host-native, each recorded with its own dated evidence.
Also run the standalone documentation and structural tools natively on x86_64 Ubuntu against the final source and policy identity.
**Gate kind**: deferred
**Gate evidence**: 2026-12-23 ; matt-caledon-desktop, native x86_64 Ubuntu 24.04.5 LTS, Linux 7.0.0-44-generic, NVIDIA GeForce RTX 3090 on driver 595.112.07, Docker 29.10.1, GHC 9.12.4, Cabal 3.16.1.0, at soft open-file limit 524,288 ; repository Python-bootstrapper `poetry run hostbootstrap run --project-root demo test init` then `poetry run hostbootstrap run --project-root demo test run --gate nvidia-gpu all` reporting 10 of 10 passed in 4 h 49 min, followed by the terminal ownership audit, `cabal build all` from `core/`, `cabal test all` from `core/` (6,345 of 6,345 in 4,905.91 s), `cabal test all` from `demo/` (408 demo cases and 6,345 core cases), `poetry run python -m hostbootstrap.check_code` and `poetry run python -m hostbootstrap.test_all` from the repository root, and the standalone documentation, source inventory and structural readability tools ; pass ; covers 1ca3788ac4801583b67689722963705ba61de0935cc8e8844e12a0f85bd06ca9
**Evidence covers**: `quality/scopes/27.yaml` `core/hostbootstrap-core/src` `core/hostbootstrap-core/internal` `core/hostbootstrap-core/app` `core/hostbootstrap-core/test` `core/hostbootstrap-core/provider-live` `core/hostbootstrap-core/dhall` `core/hostbootstrap-core/hostbootstrap-core.cabal` `core/cabal.project` `hostbootstrap` `tests` `pyproject.toml` `demo/src` `demo/app` `demo/test` `demo/hostbootstrap-demo.cabal` `demo/cabal.project` `demo/docker` `demo/chart` `demo/playwright/package.json` `demo/playwright/playwright.config.ts` `demo/playwright/tests` `demo/playwright/routed.ts` `demo/kind.yaml` `demo/nvkind-in-cluster.yaml` `demo/quality` `demo/web/spago.yaml` `demo/web/src/Main.purs` `demo/web/src/index.js` `.dockerignore` `fourmolu.yaml` `.hlint.yaml` `demo/README.md` `demo/AGENTS.md` `demo/CLAUDE.md` `demo/documents` `demo/DEVELOPMENT_PLAN/00-overview.md` `demo/DEVELOPMENT_PLAN/development_plan_standards.md` `demo/DEVELOPMENT_PLAN/system-components.md`

> **Purpose**: Add the GPU realizations — the accelerator-capable cluster driver and the CUDA worker — and
> confirm the whole build on that substrate and on its x86_64 Linux gate host, the two cells of § JJ's coverage
> matrix that the one NVIDIA machine fills.

## Phase Objective

This is an **acceptance phase** (§ II). Nothing depends on it, so a machine without an NVIDIA GPU stops at the
worked-demo phase. It carries exactly one substrate beyond the baseline, and it is a genuinely different host
from the baseline lane: substrate classification reads `/proc/driver/nvidia/version` and `/dev/nvidiactl`, so a
host with no NVIDIA markers classifies as `linux-cpu` and cannot stand in for this lane.

It declares one gate hardware set (§ II), `linux/cuda`: an x86_64 Linux machine with an NVIDIA GPU, and that one
machine closes the phase. The phase owns two of the five cells of § JJ's coverage matrix — Linux / NVIDIA and
`linux-cpu` on x86_64 — and records the x86_64 Linux gate-host run on that machine. Its gate is therefore one
composite run on that machine: the live matrix with its terminal audits, `cabal build all` from `core/` and the host
static gate natively on the x86_64 Linux gate host the machine is, and the standalone documentation and structural
tools natively on x86_64 Ubuntu. The arm64 Linux and macOS gate hosts are produced by the machine of the
[Apple Silicon acceptance phase](phase-26-apple-silicon-substrate.md), and the Windows gate host by the machine of the
[Windows and WSL2 acceptance phase](phase-28-windows-and-wsl2-substrate.md), so none of them is needed here.

## What this phase confirms

- the accelerator-capable cluster driver, including a one-GPU device request that the scheduler honours;
- the CUDA worker built by `nvcc` from the CUDA base image inside the in-cluster daemon pod, so the metal host
  needs the NVIDIA driver and container toolkit but no CUDA toolkit;
- in-cluster accelerator placement: the daemon pod dials the web pod's private accelerator listener through the
  `<release>-accelerator` ClusterIP Service, which is the placement the Apple lane does not use;
- the direct-host provider path, where the cluster runs without an intervening VM;
- the Direct chain's managed registry record during the Harness destroy and recreation sequence;
- the single metal-to-container descent, where the cluster lives in a frame the metal host cannot see directly;
- `cabal build all` from `core/` and the complete host static gate — all four commands of § JJ — pass host-native on
  the **x86_64 Linux** gate host this machine is, and any difference from another family's total is one the suites
  *declare*: a case that does not run on this family carries an explicit platform condition naming the frame it
  needs, never an undeclared difference in totals;
- the § JJ absence guards are non-vacuous on that family, so a host-shaped idiom reintroduced there fails the gate
  there;
- the standalone documentation and structural tools build and run as ordinary native processes on x86_64 Ubuntu
  against the final source and policy identity.

## What the NVIDIA machine records

This phase declares exactly one substrate beyond the baseline and one gate hardware set (§ II): `linux/cuda`, an
x86_64 Linux machine with an NVIDIA GPU. That machine carries the nvidia substrate and is itself an x86_64 Linux gate
host, so it fills two of the five cells of § JJ's coverage matrix, and each cell still carries its own dated run, its
own totals, and its own covers digest:

| Cell | What it establishes |
|---|---|
| Linux / NVIDIA | the nvidia substrate acceptance: the live matrix and the accelerator behavior above |
| `linux-cpu` on x86_64 | the host static gate passing on an x86_64 Linux gate host; no substrate claim |

The second cell is filled by a gate-host run, not by a substrate acceptance (§ JJ), and this phase records that one
run: the x86_64 Linux gate-host run. It is `cabal build all` from `core/` and all four commands of the host static
gate natively on the machine's own x86_64 Ubuntu, plus the standalone documentation and structural tools natively on
x86_64 Ubuntu, with dated evidence naming the family, the architecture, and the machine. Every part of the gate runs
on that one machine, so closing this phase never needs another.

A gate-host run is evidence for the gate host that ran it and for no other (§ II, § JJ). The x86_64 run therefore says
nothing about an arm64 Linux, a macOS, or a Windows gate host — § N builds every binary host-native, so an x86_64 and
an arm64 Linux gate host compile genuinely different code from one source tree — and those runs belong to the
acceptance phase of the machine that produces them. It establishes no substrate either: a static suite on a Linux
gate host does not establish live provider, container, cluster, or accelerator acceptance (§ II). The substrate half
of this phase's gate remains the live `10/10` demo run and the accelerator behavior above.

Nor does this phase run Production `project down` or `project destroy`. Its matrix is Harness-scoped: each
`durable-readback` case crosses the Direct reverse route through a same-run destroy and recreation, but no
Production reverse verb runs on this lane. The Direct provider's structured `Unsupported` answer to physical
stop and delete is a host-static contract, proved by `ProviderSpec` ("Direct stop/delete and Direct guest alias
are structured refusals") and `ProviderReconcileSpec` ("a Direct stop refusal mints no successor phase").

## Sprints

### Sprint 27.1: The accelerator cluster driver [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/cluster-ownership/HostBootstrap/Cluster/Command.hs`,
`core/hostbootstrap-core/internal/cluster-ownership/HostBootstrap/Cluster/Ownership.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Cluster/Backend.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Ensure/Cuda.hs`,
`demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/CommandsSpec.hs`
**Substrates**: nvidia
**Contracts checked**: `documents/engineering/cluster_lifecycle.md`

#### Objective

Bring up a GPU-capable cluster from the finalized plan.

#### Deliverables

- The accelerator-capable cluster driver is selected from the classified substrate, and its configuration is
  rendered from the one finalized plan rather than assembled by string edits.
- The GPU request is attached by placement, not declared by a workload: when the context placement is the direct
  Linux GPU container, the in-cluster accelerator daemon manifest selects RuntimeClass `nvidia` and requests and
  limits `nvidia.com/gpu: 1`. The budget preflight carries CPU, memory, and storage only and does not account
  for devices; the adopter's positive-allocatable `nvidia.com/gpu` check below is the device gate.
- The `cuda` ensure step (reconciler `cuda` in `HostBootstrap.Ensure.Cuda`, a chain step rather than a CLI
  verb) requires the NVIDIA kernel driver as a precondition, installs the NVIDIA container toolkit, registers it
  as Docker's default runtime with CDI and volume-mount injection, and restarts Docker. It installs no host
  CUDA toolkit or `nvcc`, and it is a verified no-op when the `nvkind` volume-mount Docker smoke sees a GPU.
- The exact Direct/nvkind adopter waits through the shared bounded node-readiness policy before settling the
  fresh strong-backend observation; an identity conflict or probe fault refuses immediately rather than being
  retried as ordinary startup latency.
- Direct reverse recovers the exact Docker-visible durable profile bind and re-enters the project image through
  a fixed internal route. The core retained-cluster transaction authenticates every bound node identity, deletes
  with the pinned toolchain, proves absence, and releases the ownership record; the outer frame then independently
  proves every declared node absent. Harness alone restores traversal/write permission on non-symlink descendants
  of that exact data root before its owner removes it. Production durable state is never permission-normalized.
- The Direct child observes the source of its exact admitted durable bind from its own Docker container and
  renders that canonical metal-host path into nvkind. It never substitutes the provider-guest
  `/var/tmp/hostbootstrap-demo-data` alias, and reverse permission restoration runs against the child-visible
  side of the same bind rather than asking the metal Docker daemon to reinterpret that path.
- Because the Direct child uses host networking and therefore inherits the metal hostname, bind observation
  inspects the current running-container set and accepts only the unique container whose destination equals the
  exact run-profile path. Absence, duplication, malformed container identities, and inspection faults refuse.
- Before an accelerator workload is released, the exact Direct/nvkind adopter verifies the metal Docker NVIDIA
  runtime and the exact `nvidia` RuntimeClass that nvkind creates, installs the pinned NVIDIA device plugin when
  GPU capacity is not already advertised, waits for its DaemonSet, and requires positive `nvidia.com/gpu`
  allocatable capacity. The plugin and workload both select that runtime; a missing/foreign class or failed
  probe refuses rather than being treated as startup latency.
- The strong cluster backend carries the finalized driver into its clause-holding creation transaction: Kind
  uses `kind create cluster --config`, while nvkind uses `nvkind cluster create --config-template`. Listing,
  kubeconfig readback, identity binding, and conditional deletion continue through Kind after either creator.
- Kind creation remains a quiet, strictly framed report. Nvkind has no quiet flag, so its exact creation branch
  classifies process absence/non-zero exit while treating successful progress streams as non-authoritative;
  success still grants no ownership until fresh kubeconfig readback and every declared node identity bind.

#### Validation

`ClusterBackendSpec` covers the driver selection and the rendered configuration. `ClusterConfigSpec` and
`CommandsSpec` cover bounded readiness and allocatable-probe classification, exact Direct bind-source selection,
distinct provider-guest/Direct rendered paths, closed Production/Harness retained-release routes, declared-node
absence, and Harness-only permission restoration through argument-vector effects. On 2026-08-27, the complete demo
gate passed 149/149 tests, the final core gate passed 2,478/2,478 tests with `-Werror`, and the Python check-code and
231/231-test gates passed. In the live Direct Harness run `run-7040756432cff`, nvkind created the exact
`nvidia` RuntimeClass, the pinned device plugin became Ready on the worker, and that worker advertised one
allocatable `nvidia.com/gpu`. The Running accelerator pod selected that RuntimeClass, carried request/limit
`nvidia.com/gpu: 1`, ran on the exact GPU worker, and reported an NVIDIA GeForce RTX 5090 on driver 595.84.
The first complete post-fix gate then proved both variants' settled reverse and same-run durable recreation,
but reported 9/10 because Chromium's first navigation alone received `ERR_NETWORK_CHANGED`; the other fourteen
browser checks, including Firefox/WebKit and the CUDA daemon result, passed. The browser fixture now retries only
that explicit one-navigation Docker-network transient once; a different or repeated navigation fault still fails.
The clean follow-up matrix used Harness runs `run-707a32c651259` and `run-708bef9d2126e`; all four cluster
generations released their retained node records after exact physical deletion, and both same-run recreation
bound fresh clusters without a stale-record conflict.

#### Remaining Work

None.

### Sprint 27.2: The CUDA worker and in-cluster placement [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Accelerator/`, `demo/src/HostBootstrapDemo/Accelerator.hs`,
`demo/src/HostBootstrapDemo/Commands.hs`
**Substrates**: nvidia
**Contracts checked**: `documents/engineering/accelerator_daemon.md`

#### Objective

Build and run the CUDA worker in the cluster.

#### Deliverables

- The worker is compiled by `nvcc` from the CUDA base image inside the daemon pod. Its artifact identity is
  `stableSourceHash` over the generated worker source, and the browser assertion checks that a 16-hex identity
  is present in `#add-artifact`; it does not compare that value with an expected identity.
- The daemon runs as an in-cluster Deployment and is itself the WebSocket client: it dials
  `ws://<project>-accelerator:<port>/api/accelerator/daemon`, the `<release>-accelerator` ClusterIP Service that
  selects the web pod hosting the private listener. The daemon has no Service of its own. Its readiness probe is
  a marker file the daemon maintains from its own connection events, so the rollout wait completes once the
  daemon has connected to the web pod — the placement the host-native lanes do not use.
- The private-listener contract and the CBOR round trip are the same as every other lane; only the placement
  differs.

#### Validation

Dated live evidence: `e2e-tabs` passed on both variants, asserting through the browser on the GPU lane the
daemon-returned sum, the backend, and the presence of a 16-hex artifact identity
(the browser spec of that run, `#add-artifact` matching `/^[0-9a-f]{16}$/`).

#### Remaining Work

None.

### Sprint 27.3: NVIDIA GPU acceptance [Done]

**Status**: Done
**Implementation**: the whole tree
**Substrates**: nvidia
**Contracts checked**: `documents/operations/demo_runbook.md`

#### Objective

Confirm the current build on this substrate.

#### Deliverables

- From a pristine host, run `test init` then `hostbootstrap run -- test run --gate nvidia-gpu all` and record `10/10 passed`.
- Audit the same end state the other acceptance phases audit: leases closed, no surviving mode/config/data-root
  records, the generated sibling config gone, the durable root intact, and every provider frame removed.
- Confirm the one-GPU request was honoured rather than silently scheduled without a device.
- The in-container `check-code` runs on each bring-up.

#### Validation

On 2026-08-27, the pristine native Linux/NVIDIA matrix completed in about 42 minutes and reported `10/10
passed` for Harness runs `run-707a32c651259` and `run-708bef9d2126e`. Every one of its four project-image
bring-ups pulled base digest `sha256:90f423e5659e3c5642664224735cf261d542f6de8394bd68f71aec57fbb62fc4`,
ran the in-container `check-code`, and pushed derived manifests
`sha256:04a2dca938cabd571a1938508221f48f38a3d0fcc806b60cabdf2fd2057e69a4`,
`sha256:c3b4a89e8c7df56103ae92d58313ab9f0bedf410d5851c82acbea43672242be7`,
`sha256:51adcecad426df976ca3d834519f7c53a34854916f128fcf5c1156486a218e4e`, and
`sha256:e6f30fc760ccb761e028426fb6bc876075349a35ff67272f4337551cf23608f1`.

The worker advertised positive `nvidia.com/gpu`; the Running accelerator Deployment selected RuntimeClass
`nvidia`, requested and limited one GPU, and its CUDA worker served the browser calculation on an NVIDIA
GeForce RTX 5090 with driver 595.84. Both `durable-readback` rows crossed an engine-owned settled reverse,
fresh protected generation, exact plan rebind, and nvkind recreation before reading the retained bytes.

The terminal audit found both run leases `closed`, their lifecycle profiles `available`, no project mode,
generated-config, or data-root ownership row, no generated `.build/hostbootstrap-demo.dhall`, an empty preserved
`.test_data` parent, and no hostbootstrap-named container. The unrelated ambient Docker workload was left
untouched. Fourmolu and HLint were clean; the final core gate passed 2,478/2,478 under `-Werror`, the demo gate
passed 149/149, and the Python check-code plus 231/231 tests passed.

#### Remaining Work

None.

### Sprint 27.4: The NVIDIA acceptance run [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: nvidia
**Contracts checked**: `documents/engineering/testing.md`, `documents/operations/demo_runbook.md`

#### Objective

Record the dated live acceptance matrix on a native Linux host with an NVIDIA GPU.

#### Deliverables

- Initialize the pristine demo with the repository Python bootstrapper:
  `poetry run hostbootstrap run --project-root demo test init` from the repository root.
- Run `poetry run hostbootstrap run --project-root demo test run all` and record `10/10 passed`,
  naming the host, toolchain, accelerator, duration, run IDs, and published base and derived-image digests.
- Observe the Running accelerator workload's one-GPU request and audit the terminal run leases,
  ownership records, generated config, preserved durable parent, and absence of the run's containers.
- Record a passing gate-evidence row with the declared source paths' digest only after the live matrix
  and audit pass.
- Before leaving the machine, also record the complete host static gate on it as this phase's x86_64 Linux
  gate-host run (§ JJ), which is collected here because this machine is the one that can produce it.

#### Validation

The dated live run and terminal ownership audit.

On 2026-09-09, static preflight passed on `matt-junction`, native x86_64 Ubuntu 24.04.4 LTS,
Linux 7.0.0-28-generic, GHC 9.12.4, Cabal 3.16.1.0, Python 3.12.3, and Poetry 2.4.1.
From `core/`, `cabal build all --ghc-options=-Werror` passed and
`cabal test all --ghc-options=-Werror --test-show-details=direct --test-options=--hide-successes`
passed 2,497/2,497 core cases in 165.94 seconds of suite execution after the Hackage refresh,
including the documentation validator (174.20 seconds for the complete Cabal command). The provider-live
component reported `Unsupported: provider-live not requested`, as expected for static preflight.
From the repository root, `poetry run python -m hostbootstrap.check_code` passed and
`poetry run python -m hostbootstrap.test_all` passed 235/235 in 1.57 seconds.

On the same date and host, the repository Python bootstrapper's
`poetry run hostbootstrap run --project-root demo test init` initialized the two variants, and
`poetry run hostbootstrap run --project-root demo test run all` passed **10/10** in **3,177.18 seconds**
(52 minutes 57 seconds). The matrix began without Docker containers, Incus instances, or pre-existing
demo Production state. Both `hello-world` (`run-affca409369d4`) and `hello-universe`
(`run-b0137ecc5f464`) passed pristine bootstrap, web build, end-to-end tabs, registry persistence,
and durable readback. Each durable-readback case crossed settled destruction and fresh same-run
cluster recreation before reading its retained bytes.

All four image generations pulled published CUDA/amd64 base digest
`sha256:90f423e5659e3c5642664224735cf261d542f6de8394bd68f71aec57fbb62fc4`, passed the in-container
`check-code` and export checks, and published these derived image digests to their run-local registries:

| Variant | Generation | Derived image digest |
|---------|------------|----------------------|
| `hello-world` | 1 | `sha256:1a8a5171cc6a5dccbe0875cd3b991799bee0cd0746722ba62b05769dd2a1df1e` |
| `hello-world` | 2 | `sha256:e4cebc2b2b80283e08e3a413b9ead6b39356a1b0b43e7983d917abfb026e5992` |
| `hello-universe` | 1 | `sha256:2449625fbbeaedf5d26ad4e24afd82f8ea854e9714184bee03c3d28e5367930b` |
| `hello-universe` | 2 | `sha256:a19c96e9c0cc88a586967b7a29d2b7f9a18380f6e2c96f90e9e47657ed8812ab` |

Live API observations captured Running accelerator pods `accelerator-daemon-797cfc86f7-dlr9p`
and `accelerator-daemon-5864594989-x52vq` on their respective run's GPU worker. Both selected
RuntimeClass `nvidia` and requested and limited `nvidia.com/gpu: 1`; the observed worker advertised
one allocatable GPU. The host GPU was an NVIDIA GeForce RTX 5090 on driver 595.84, and the
nvkind node image was `kindest/node:v1.36.1`. All four bring-ups reported the NVIDIA device plugin
and allocatable GPU ready before releasing the accelerator workload.

The terminal audit found both leases `closed`, both profiles `available`, no project mode or either
run's generated-config/data-root record, and no generated `.build/hostbootstrap-demo.dhall`.
The test config remained, `.test_data` remained empty, and neither run data directory survived.
Docker reported no running or stopped containers, Incus reported no instances, and NVIDIA reported
no compute process. The terminal source measurement matched the in-run measurement across all
208 covered files, digest `dc81c1b3b2af462ef0e9590b741211b055bf57ceb4082cb75833f10f70f7c0aa`.
The lifecycle compiler annotations and exact Down-to-Destroy continuation changed this phase's covered
source set after that run, so it is retained as the prior dated result rather than as current-tree
acceptance. The run below supersedes it for currency.

On 2026-09-11, the current covered tree passed on the same host: `matt-junction`, native x86_64
Ubuntu 24.04.4 LTS, Linux 7.0.0-28-generic, NVIDIA GeForce RTX 5090 on driver 595.84, GHC 9.12.4,
Cabal 3.16.1.0, Python 3.12.3, and Poetry 2.4.1. Static preflight passed first: from `core/`,
`cabal build all --ghc-options=-Werror` in 114.56 seconds and `cabal test all --ghc-options=-Werror`
at 2,505/2,505 core cases in 169.73 seconds, with the provider-live component reporting
`Unsupported: provider-live not requested`; from the repository root, the Python code check passed and
the Python suite passed 235/235.

The repository Python bootstrapper's `poetry run hostbootstrap run --project-root demo test init`
initialized the two variants, and `poetry run hostbootstrap run --project-root demo test run all`
passed **10/10** in **51 minutes 35 seconds** (11:01:33 to 11:53:08 EDT), exit status 0. Every case
passed in both variants: `pristine-bootstrap`, `web-build`, `e2e-tabs`, `registry-persistence`, and
`durable-readback`, for `hello-world` (`run-b9d0f80ba221f`) and `hello-universe` (`run-b9e805768832f`).

All four generations pulled published CUDA/amd64 base digest
`sha256:90f423e5659e3c5642664224735cf261d542f6de8394bd68f71aec57fbb62fc4`, built with `--no-cache`, ran
the in-container `check-code` and export checks, and published these derived digests to their run-local
registries on ports 32822, 32825, 32828, and 32831:

| Variant | Generation | Derived image digest |
|---------|------------|----------------------|
| `hello-world` | 1 | `sha256:e6d90608f73c0a74b73da066817fd99dbb61bb4daade19be8f94a0654eff25b9` |
| `hello-world` | 2 | `sha256:fb4c5cefa03cba1555c57c616da48ec78f958709178512bbb68df34fbfff00ab` |
| `hello-universe` | 1 | `sha256:19961d3c34bb658546b56e3209469edec093d332fec57beb7beecc8721012e39` |
| `hello-universe` | 2 | `sha256:60689e8ebfcd1ed552f96cdb0a1c142ea9f80a0f06cca02a8ec62c7da7f72629` |

The one-GPU request was **observed live through the Kubernetes API during the run**, not inferred from a
successful rollout. On `hello-world` generation 1, Running pod `accelerator-daemon-5cf57b99c6-gbx8h`
selected RuntimeClass `nvidia` with request and limit `nvidia.com/gpu: 1` on the GPU worker, alongside
device plugin `nvidia-device-plugin-rv99v`; that worker advertised one allocatable GPU and the
control-plane advertised none. The host driver concurrently reported the compute process
`/workspace/demo/.build/accelerator/linux-gpu/fc76cd884d2539b8/accelerator-worker` holding 500 MiB, and
`fc76cd884d2539b8` is the source-derived artifact identity the daemon announced; the browser assertion checks
only that a 16-hex identity is present.

The same observation held on the `hello-world` same-run recreation and the first `hello-universe` cluster,
with every observed pod identity distinct, which establishes that those generations were fresh rather than a
surviving cluster. The `hello-universe` same-run recreation was not observed at pod level in this run:

| Variant and generation | Accelerator pod | Device plugin pod |
|---|---|---|
| `hello-world` 1 | `accelerator-daemon-5cf57b99c6-gbx8h` | `nvidia-device-plugin-rv99v` |
| `hello-world` 2 (same-run recreation) | `accelerator-daemon-f496cb4c7-ghrnw` | `nvidia-device-plugin-dvj8m` |
| `hello-universe` 1 | `accelerator-daemon-786bdbd8bc-wlbbb` | `nvidia-device-plugin-mnksr` |

The terminal audit found both leases `closed` (`run-b9d0f80ba221f`, `run-b9e805768832f`), both profiles
`available`, and no project mode, generated-config, or data-root ownership row. The generated
`.build/hostbootstrap-demo.dhall` was gone while `.build/hostbootstrap-demo.test.dhall` remained,
`.test_data` remained present and empty, no container of either run survived, `incus list` reported no
instance, and the driver reported no accelerator compute process. Unrelated ambient Docker workload on
this host was left untouched, so the container finding is "no container of this run" rather than a claim
of an empty daemon. The terminal source measurement matched the in-run tree across all 208 covered files
at digest `dbd7ee8515737e4c8391a9337a1815eb7db8de2d6dc28a4893e0b099b669b83e`.

#### Remaining Work

None.

### Sprint 27.5: The NVIDIA acceptance against the current tree [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: nvidia
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

This phase's evidence covers the host-portable tree, so ordinary source change expires its claim —
which § G names as the expected state for an acceptance phase between runs rather than as an unclosed
phase. The claim is re-established by running the gate on an NVIDIA Linux host, not by re-recording a digest
over a tree nothing re-tested. That machine also carries the x86_64 Linux gate host.

#### Deliverables

- The phase's declared gate is re-run in full on the hardware it declares.
- A gate-evidence row records the date, the gate host, the command as run, and the result.
- The row names which program ran where two share a name, and prefers an invocation against the tree over a separately installed one.
- The covers digest is re-measured over this phase's own paths and recorded.
- Every cell and gate-host run this hardware can produce is recorded on that one machine, so no second machine is
  owed one.

#### Validation

The phase's own gate, on its own hardware. Re-recording the digest without the run is the one thing
this sprint may not do.

#### Remaining Work

None. On 2026-09-14 the matrix reported `10/10 passed` and exited 0 in 51m27s (02:57:44Z to 03:49:11Z),
from a pristine demo state, on `matt-junction` (native x86_64 Ubuntu 24.04.4 LTS, Linux 7.0.0-28-generic,
NVIDIA GeForce RTX 5090 on driver 595.84, Docker 29.7.1). Both variants passed all five cases:
`pristine-bootstrap`, `web-build`, `e2e-tabs`, `registry-persistence` and `durable-readback`.

Accelerator placement was observed rather than inferred: each of the four bring-ups reported
`cluster reconcile: NVIDIA device plugin and allocatable GPU are ready` before the workload was
released.

The terminal audit is clean. `kind get clusters` reports none, `incus list` is empty, no
hostbootstrap-named container survives, `.build/hostbootstrap-demo.dhall` is gone while
`.build/hostbootstrap-demo.test.dhall` remains, and `.test_data` exists with zero entries.

This run is the second of the day on this hardware. The first also reported `10/10` in 53m25s, against
the tree before the base image's compiler was pinned; it is not recorded as this phase's evidence,
because pinning the compiler touched `hostbootstrap/` and expired its digest in the same session. The
two durations are the before-and-after of that pin, and the near-parity is explained in
[the base-image phase](phase-23-base-image-and-warm-store.md).

### Sprint 27.6: The NVIDIA acceptance against the reconciled tree [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: nvidia
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

The documentation-reconciliation phase added drift checks to
`quality/src/HostBootstrap/Quality/Documentation.hs`, which is under this phase's
`**Evidence covers**`. The recorded run therefore names a tree that no longer exists, and § G names that
as the expected state for an acceptance phase between runs rather than as an unclosed phase. The claim
is re-established by running the gate again on an NVIDIA Linux host, not by re-recording a digest over a
tree nothing re-tested.

#### Deliverables

- The phase's declared gate is re-run in full on the hardware it declares.
- A gate-evidence row records the date, the gate host, the command as run, and the result.
- The covers digest is re-measured over this phase's own paths and recorded.
- The terminal ownership audit is re-observed, and accelerator placement is observed rather than inferred.

#### Validation

The phase's own gate, on its own hardware. Re-recording the digest without the run is the one thing
this sprint may not do.

#### Remaining Work

None. On 2026-09-14 the matrix reported `test report: 10/10 passed` and exited 0 in 3,363.60 seconds
(56 minutes 4 seconds), from 16:22:35Z to 17:18:39Z, on `matt-junction` (native x86_64 Ubuntu 24.04.4 LTS,
Linux 7.0.0-28-generic, NVIDIA GeForce RTX 5090 on driver 595.84, Docker 29.7.1). Both variants
passed all five cases: `pristine-bootstrap`, `web-build`, `e2e-tabs`, `registry-persistence` and
`durable-readback`, as `hello-world` (`run-c8d39184feb9`) and `hello-universe` (`run-c8ed0f03964d`).

The harness `test init` entry refused, because the operator-owned `.build/hostbootstrap-demo.test.dhall`
was already present at its exact hash `8a88f68edd459803fe6ffa8a60cabc4615fea91ce489842a6ba798fbab43136b`;
the matrix ran from that file. Each of the four pristine generations pulled the pinned CUDA base and
built its own derived image:
`sha256:3848bca779dd19a3d782da9e5fdd61e7b21abc798920cbb8afa62eba3a04495e`,
`sha256:911d98b8a68dd9e64a36b11a3fab72733f55fadfdd21a53877cfa8a0135e74bf`,
`sha256:c1175fa166a40f50a5c3a006add20d5ba074b67b04a2f45b489124410336d9e5`, and
`sha256:c2c3a9f7beb7dedba8cdc3a30f3d4c3aa16e36fe8f72fa01eae476133fbef777`.

Accelerator placement was observed rather than inferred: each of the four bring-ups reported
`cluster reconcile: NVIDIA device plugin and allocatable GPU are ready` before the workload was released.

The terminal audit is clean. `kind get clusters` reports none, no hostbootstrap-named container survives,
`.build/hostbootstrap-demo.dhall` is gone while `.build/hostbootstrap-demo.test.dhall` remains, and
`.test_data` exists with zero entries. Two pieces of ambient state are unrelated to this lane and were
present before it: one exited container from a previous day, and the `hb-linux-cpu` guest that is the
worked demo's own `linux-cpu` gate host on this machine.

An earlier run the same day also reported `10/10` in 3,344.77 seconds. It is not recorded as this phase's
evidence, because the recursive lifecycle command's pre-descent repair landed under this phase's
`**Evidence covers**` while that run was in flight; the run above is the one against the settled tree.

### Sprint 27.7: The NVIDIA acceptance against the settled tree [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: nvidia
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

The worked demo's live gate found two repairs after the run Sprint 27.6 records, and both landed under
this phase's `**Evidence covers**` — the consumer's provider reverse in `demo/src` and the reverse
driver's reachability step in `core/hostbootstrap-core/src`. The recorded run therefore names a tree that
no longer exists. § G names that as the expected state for an acceptance phase between runs; the claim is
re-established by running the gate again, not by re-recording a digest.

#### Deliverables

- The phase's declared gate is re-run in full on the hardware it declares.
- A gate-evidence row records the date, the gate host, the command as run, and the result.
- The covers digest is re-measured over this phase's own paths and recorded.
- Accelerator placement is observed rather than inferred, and the terminal ownership audit is re-observed.

#### Validation

The phase's own gate, on its own hardware. Re-recording the digest without the run is the one thing
this sprint may not do.

#### Remaining Work

None. On 2026-09-14 the matrix reported `test report: 10/10 passed` and exited 0 in 3,223.94 seconds
(53 minutes 44 seconds), from 17:34:58Z to 18:28:42Z, on `matt-junction` (native x86_64 Ubuntu 24.04.4 LTS,
Linux 7.0.0-28-generic, NVIDIA GeForce RTX 5090 on driver 595.84, Docker 29.7.1, Kind 0.32.0, kubectl 1.37.0,
Helm 3.16.3). This run's 2026-09-14 gate-evidence row covers
`cbbaa6b6e13052bd9e4adb981b64b0de86a34b2d10c0bd0797118b1720e1165b` over the seven-root scope of that date.
Both variants
passed all five cases — `pristine-bootstrap`, `web-build`, `e2e-tabs`, `registry-persistence` and
`durable-readback` — as `hello-world` (`run-c912c61c28b1`) and `hello-universe` (`run-c92a0baf2bf8`).

The harness `test init` entry refused because the operator-owned `.build/hostbootstrap-demo.test.dhall`
was already present at hash `8a88f68edd459803fe6ffa8a60cabc4615fea91ce489842a6ba798fbab43136b`; the
matrix ran from that file. Each of the four pristine generations pulled the pinned CUDA base and built its
own derived image: `sha256:45ba6f68b8d073dd6204d443080c0b4a764447437993892ca85d31374de034a2`,
`sha256:58896827ba5b4bc27f2b80d096635072038a0011a4e1fa42e1bf51801394e430`,
`sha256:73bca62b2014bfcd2ba57d735c5ab6413a4f5e3def3c1298a819c64b5904d3e9`, and
`sha256:763a774118d7db0350a953e5ce4cedfe6b9f3a7d3485bd8f1cfd35977f785ce4`.

Accelerator placement was observed rather than inferred: each of the four bring-ups reported
`cluster reconcile: NVIDIA device plugin and allocatable GPU are ready` before the workload was released.

The terminal audit is clean. `kind get clusters` reports none, no hostbootstrap-named container survives,
`.build/hostbootstrap-demo.dhall` is gone while `.build/hostbootstrap-demo.test.dhall` remains at its
exact hash, and `.test_data` exists with zero entries. One exited container from the previous day is
ambient state this lane neither created nor touched.

Two earlier runs the same day also reported `10/10`, in 3,344.77 and 3,363.60 seconds. Neither is recorded
as this phase's evidence: the worked demo's live gate found a repair under this phase's
`**Evidence covers**` after each of them, and § G admits only a run against the tree the row measures.
The three durations are within 4% of each other, which is the useful thing they say together.

### Sprint 27.8: NVIDIA acceptance of the current ownership rows [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: nvidia
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Confirm the complete NVIDIA matrix against the current covered tree, including the ownership rows
that compile on every supported host.

#### Deliverables

- Run the phase's complete declared gate on a native Linux/NVIDIA host.
- Observe accelerator placement and audit terminal ownership and resource cleanup.
- Record the dated host, commands, outcome, and newly measured covered-source digest.

#### Validation

The 2026-09-16 Windows visit identifies compilation defects in the shared ownership modules and a
protected short-close gap, followed by namespaced session-key enumeration and canonical resource closure
defects. Their corrections expire this phase's covered-source evidence. The corrected 211-file source
measures `a8d4c1f2c21b08381d6a4b2cd7c6c2268aea7c1ef7512435a18e0454be852e90`;
this is a source measurement, not gate evidence. The 2026-09-16 Windows visit has no native Linux/NVIDIA
connection and records no NVIDIA run; its Windows result does not substitute for this phase's gate. The
2026-09-17 native run below supplies it.

On 2026-09-17, the native visit on `matt-junction` (native x86_64 Ubuntu 24.04.4 LTS, Linux 7.0.0-28-generic,
NVIDIA GeForce RTX 5090 on driver 595.84, Docker 29.7.1, Kind 0.32.0, kubectl 1.37.0, Helm 3.16.3,
GHC 9.12.4, Cabal 3.16.1.0, Python 3.12.3, Poetry 2.4.1) begins after phase 24's complete baseline gate
passes. The run executes against the corrected 211-file source measured above at
`a8d4c1f2c21b08381d6a4b2cd7c6c2268aea7c1ef7512435a18e0454be852e90`. Preflight confirms the RTX 5090 on driver 595.84, no Docker containers, and no demo `.build`,
`.hostbootstrap`, or `.test_data` state. The pre-existing `hb-linux-cpu` gate VM is stopped after its
clean terminal audit; it is unrelated to this Direct lane and is preserved. The repository Python
bootstrapper completes `test init` from the pristine native demo state. Its operator test config measures
`8a88f68edd459803fe6ffa8a60cabc4615fea91ce489842a6ba798fbab43136b`. The complete `test run all`
starts at 04:25:40 UTC. The complete native host static gate already passed on this visit.

The first `hello-world` generation (`run-d51d791325677`) pulls published CUDA base
`sha256:e4faab53cfaf88898c4e7c5c838396daa08f82cf4cb387906b8d35d181fdfa7a` and builds image
`sha256:a45e679e1b2a4419c38d5dd1ce19c5b33f203712558d56b556aef91c4c630423`.
Direct inspection observes Running pod `accelerator-daemon-7d59c7b686-pzdr9` selecting RuntimeClass
`nvidia`, with both request and limit `nvidia.com/gpu: 1`, on
`hostbootstrap-demo-test-run-d51d791325677-worker`, which advertises one allocatable GPU.
The second generation builds
`sha256:a1cd03e33e0aa2d2f872fa40c1abfeab0013021957109530e12a98b75d79762e`, reaches its assertion
opening, and tears down the recreated cluster. The matrix then starts `hello-universe`, run
`run-d53562a514313`. Its first generation builds
`sha256:2094608bdb60a6b9b8ee4d84a92083c2745effaa9ca52e1d9fa0ce2a6f0fb507`, reaches the assertion
opening, and tears down its cluster. The fourth generation builds
`sha256:62482da52797a1e29e9a96e472c13b10553f818cff954fd564b760447afd0b16`, recreates the cluster,
and completes durable readback. Every generation passes the image quality gate, exported-runtime
verification, unmodified Kind import, registry push, and NVIDIA device-plugin/allocatable-GPU checks.

The complete matrix exits 0 with `test report: 10/10 passed` in 3,202.744 seconds
(53 minutes 22.744 seconds). Both variants pass `pristine-bootstrap`, `web-build`, `e2e-tabs`,
`registry-persistence`, and `durable-readback`.

The terminal audit at 05:19:23 UTC finds no Docker container and no Kind cluster. Both leases encode
`closed` at generations 4 and 8, and both profiles encode `available` at generations 3 and 7. No mode,
generated-config ownership, or data-root ownership record remains. The generated project config is
absent, `.test_data` is empty, and the operator test config retains its exact hash. The unrelated
pre-existing `hb-linux-cpu` VM remains stopped. All 211 covered files remeasure to
`a8d4c1f2c21b08381d6a4b2cd7c6c2268aea7c1ef7512435a18e0454be852e90` after the run, and the
2026-09-17 gate-evidence row records that digest.
The post-closure `DocValidatorSpec` check passes 11/11 in 2.64 seconds.

#### Remaining Work

None.

### Sprint 27.9: Revalidate NVIDIA after shared guest bootstrap stabilization [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs` `demo/docker/wsl2-daemon.json`
**Substrates**: nvidia
**Contracts checked**: `documents/engineering/wsl2.md`

#### Objective

The Windows acceptance investigation requires an explicit WSL-only Docker image store
selection in the shared demo bootstrap source. That source lies in this deferred phase's
`Evidence covers` set, so the earlier native NVIDIA acceptance no longer proves the
resulting tree. Re-run this phase's complete NVIDIA gate after the change settles.

#### Deliverables

- The WSL-only guest setup is implemented and host static checks pass.
- The declared native NVIDIA matrix and terminal ownership audit pass against the
  resulting tree.
- This phase's covered-source digest and gate evidence are refreshed.

#### Validation

The WSL-only guest setup is implemented. Windows host-static verification of
the changed tree passes `cabal build all` and `cabal test all` from `core/`
(2,547 tests), `cabal build all` from `demo/`, and the repository Python code
check and test suite (251 tests); the demo's own suite passes 151 tests.

On 2026-09-30, the native Linux/NVIDIA visit to `matt-junction` runs this phase's gate after the
worked-demo phase closes on the same source; the 212 covered files measure
`6882a9eda28dbac49323d4bf8c4e406d413cee4639e26fe4df839723922f0e34`. Preflight confirms the RTX 5090 on
driver 595.91.07, `doctor` reporting `substrate: linux-gpu (amd64)`, a satisfied nvkind runtime probe,
no hostbootstrap container, and no demo `.build`, `.hostbootstrap`, or `.test_data` state. The machine
carries unrelated ambient work throughout: another session's `jitml-linux-cpu` Kind cluster and lane
container, and the `hb-linux-cpu` gate VM, none of which the run touches. That VM is stopped except from
about 08:09 to 08:15 UTC, during the first `test init`, when it is started only to copy out the worked
demo's gate logs; it stays stopped through both recorded matrices. The repository Python
bootstrapper's `test init` writes the operator test config at
`8a88f68edd459803fe6ffa8a60cabc4615fea91ce489842a6ba798fbab43136b` in 1,177.84 seconds, most of it the
cold host-native build.

The first complete `test run all` starts at 08:28:29 UTC and exits 0 with `test report: 10/10 passed` in
4,717.15 seconds, for `hello-world` (`run-2b98812d0cff`) and `hello-universe` (`run-2dd490509a89`), and
its terminal audit is clean. Its placement watcher stopped before the first accelerator pod existed, so
that run shows placement only through rollout, which the runbook does not accept. The matrix therefore
runs again from 12:02:39 UTC on the preserved operator test config with the watcher running throughout,
and exits 0 with `test report: 10/10 passed` in 4,771.81 seconds. `hello-world` (`run-37495739f690`) and
`hello-universe` (`run-398bd945bedb`) pass `pristine-bootstrap`, `web-build`, `e2e-tabs`,
`registry-persistence`, and `durable-readback`. Every generation of both matrices reports
`ensure cuda: present (no-op)`, builds from published CUDA base
`sha256:e4faab53cfaf88898c4e7c5c838396daa08f82cf4cb387906b8d35d181fdfa7a`, reconciles the NVIDIA device
plugin to an allocatable GPU before the accelerator workload, and pushes through the S3-backed registry.
Direct inspection of each variant's cluster during the second matrix observes the placement:

| Observed (UTC) | Running pod | RuntimeClass | `nvidia.com/gpu` request / limit | Node, allocatable GPU |
|----------------|-------------|--------------|----------------------------------|-----------------------|
| 12:25:03 | `accelerator-daemon-7776d8f85b-z6cwv` | `nvidia` | 1 / 1 | `hostbootstrap-demo-test-run-37495739f690-worker`, 1 |
| 13:01:59 | `accelerator-daemon-846667858f-4jzn9` | `nvidia` | 1 / 1 | `hostbootstrap-demo-test-run-398bd945bedb-worker`, 1 |

| Variant and run | Generation | Pushed manifest digest |
|-----------------|------------|------------------------|
| `hello-world`, `run-37495739f690` | 1 | `sha256:4b74f5167299249610e86c8585ec6d4ef9ae72a3e29427ea4254c7a0d6627e11` |
| `hello-world`, `run-37495739f690` | 2 | `sha256:5e35fb50242b4084309b52c0229cedf3622fbe6bdeb804b9bf22c9a04e52adb9` |
| `hello-universe`, `run-398bd945bedb` | 1 | `sha256:6246183d889e49a2fa5439d50bf38978f761dc4e94376f23d00f012c865958cf` |
| `hello-universe`, `run-398bd945bedb` | 2 | `sha256:a2edcd4c3903a9ab15d3b280d47faf8ba17404a787bd355b54abe87f8536175b` |

The terminal audit at 13:22:11 UTC finds no hostbootstrap-named container and no demo Kind cluster; the
ambient `jitml-linux-cpu` cluster and its containers are untouched and the `hb-linux-cpu` VM remains
stopped. All four Harness leases encode `closed` at generations 4, 8, 12, and 16, and all four profiles
encode `available` at generations 3, 7, 11, and 15. No mode, generated-config ownership, or data-root
ownership record remains. The generated project config is absent, `.test_data` is empty, the operator
test config retains its exact hash, and no project process remains. The 212 covered files remeasure to
the original digest retained in this run's dated evidence.

#### Remaining Work

None.

### Sprint 27.10: Revalidate the current protected-store teardown assertions [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: nvidia
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Re-establish native NVIDIA acceptance after the shared demo's terminal ownership assertions,
assertion-frame durable-root projection, and provider reachability admission change.
The same native Linux machine also collects its x86_64 Linux host-static evidence, which is this phase's own
x86_64 Linux gate-host run (§ JJ).

#### Deliverables

- The complete declared matrix passes with observed accelerator placement and a terminal ownership audit.
- Gate evidence records the actual native Linux/NVIDIA run and refreshed covered-source digest.

#### Validation

The live gate's scope includes the core and consumer components compiled by the in-image
`check-code`, package/project and bootstrap metadata, authored chart, browser and SPA inputs, and
committed style and Docker-context contracts. A change to those inputs can change the declared gate
without changing provider code. Generated bridges, caches, runtime state, and external toolchains
remain outside this authored-source set.
The 25 roots contain 845 files and measure
`cb608a90e5ca585ddd064cfc69010e02283159d44c926bda4b273a8bb8f3e10b` on 2026-10-15.
The corrected seven-root subset previously measured
`7d460b28ebfe1bd26d84d3e276ba18bb3f6e2482737dbf67a744c2b1a258ccce`; that remains subset
provenance rather than a measurement of the expanded live gate. Neither measurement carries a native NVIDIA
pass; the 2026-10-21 run below supplies it.

On 2026-10-16, minimal formatting and lint corrections change shared covered inputs. The selected
source preflight uses compatible Fourmolu 0.19.0.1 and HLint 3.10, with a demo formatting spelling
also accepted by Fourmolu 0.21. The 25-root, 845-file scope now measures
`8f51333e732dca9ab234aaad99eec0a4856afa15b4c95835d18115381b11f582`. This measurement establishes
no native NVIDIA gate pass. The current Apple matrix and arm64 Linux static results establish
only their exercised lanes; they do not substitute for this phase's native Linux/NVIDIA gate.
The earlier measurements above retain their original source provenance.

The earlier native NVIDIA pass retains its original narrower scope: `core/hostbootstrap-core/src` `core/hostbootstrap-core/internal` `demo/src` `demo/app` `demo/test` `demo/docker` `hostbootstrap`.
Its dated result and original digest are preserved without restamping:

- 2026-09-30 ; `matt-junction`, native x86_64 Ubuntu 24.04.5 LTS,
  Linux 7.0.0-31-generic, NVIDIA GeForce RTX 5090 on driver 595.91.07, Docker 29.8.1, Kind 0.32.0,
  kubectl 1.37.0, Helm 3.16.3, GHC 9.12.4, Cabal 3.16.1.0, Python 3.12.3, Poetry 2.4.1, against the pulled published
  base `basecontainer-cuda-amd64@sha256:e4faab53cfaf88898c4e7c5c838396daa08f82cf4cb387906b8d35d181fdfa7a` ;
  repository Python bootstrapper `poetry run hostbootstrap run --project-root demo test init` then
  `poetry run hostbootstrap run --project-root demo test run all`, the second of two complete matrices with
  accelerator placement observed ; pass ;
  covers 6882a9eda28dbac49323d4bf8c4e406d413cee4639e26fe4df839723922f0e34

On 2026-10-15, changes to covered demo source expire the 2026-09-30 evidence for the current tree. The
available Windows RTX 3090 host exercises the Windows CUDA lane; it does not substitute for this native
Linux/NVIDIA gate. The 2026-09-30 result is dated evidence for its recorded tree only.

On 2026-10-16, the native Apple visit completes the worked-demo gate and then both Apple
acceptance legs before reaching this phase. This is the first gate in numerical order that the
available hardware cannot validate: `MacBookPro` has an Apple M1 Max and no native Linux/NVIDIA
host is available in the session. The successful Metal matrix and arm64 Linux static gate provide
no native NVIDIA acceptance, and that visit records no NVIDIA pass or gate evidence; the 2026-10-21 run
below supplies them. The 845-file source scope still measures
`8f51333e732dca9ab234aaad99eec0a4856afa15b4c95835d18115381b11f582` after the Apple runs.

On 2026-10-16, native NVIDIA revalidation begins on `matt-caledon-desktop`, x86_64 Ubuntu
24.04.5 LTS, Linux 7.0.0-38-generic, with an RTX 3090 on driver 595.99.02 and Docker 29.9.0.
The repository Python bootstrapper's `doctor` reports `substrate: linux-gpu (amd64)`.
The pristine demo has no `.build`, `.hostbootstrap`, `.test_data`, or `.data`; Docker has no
containers. The stopped Incus VM `hostbootstrap-demo-vm`, created on 2026-06-22 with UUID
`a62c4700-1bd7-45a1-9497-4b165a60ee91`, predates this run and is preserved as ambient state;
the Direct lane creates no VM. The before-run measurement over all 25 roots and 845 files matches
`8f51333e732dca9ab234aaad99eec0a4856afa15b4c95835d18115381b11f582`. The Poetry environment
is resolved and installed locally. The first `test init` encounters dependency-resolution refusal on the
host's selected GHC 9.14.1; selecting the required installed GHC 9.12.4 lets the complete cold
build and `test init` pass without source changes. The test config measures
`8a88f68edd459803fe6ffa8a60cabc4615fea91ce489842a6ba798fbab43136b`.
After the corrected native static checks finish, the original metal GHC 9.14.1 default is restored
at 21:05 UTC; the independent CPU gate host retains its own GHC 9.12.4 selection.
The published CUDA/amd64 tag is explicitly pulled at
`sha256:e4faab53cfaf88898c4e7c5c838396daa08f82cf4cb387906b8d35d181fdfa7a`.
The complete repository-bootstrapper `test run all` starts at 19:14:01 UTC with the direct
placement watcher already running. Its outcome and diagnostics are recorded below.

The complete matrix finishes at 20:05:51.750 UTC, exit 1, after 3,110.439 seconds
(51 minutes 50.439 seconds), reporting `test report: 8/10 passed`. Both `hello-world`
(`run-27b70329098`) and `hello-universe` (`run-3e27e69fa8e`) pass `pristine-bootstrap`,
`web-build`, `e2e-tabs`, and `registry-persistence`. Both `durable-readback` rows fail while
reading `/var/tmp/hostbootstrap-demo-data/web/marker`; that VM-only alias is absent on the
Direct host. Their diagnostics show the marker in the node's actual bind of each exact host run
root. At 20:05:39.392 UTC, independent read-only observation also confirms the second run's
regular nonsymlink host marker contains `hostbootstrap-destroy-up-v1`, while the alias remains absent.
The assertion therefore skips both same-run restarts; this run supplies no acceptance pass.

Both generated images pass in-image quality checks, runtime export verification, Kind loading,
and registry delivery. Their exact identities and observed accelerator placement are:

| Variant | Local derived image ID | Pushed manifest digest | Running/Ready accelerator pod, observed UTC |
|---|---|---|---|
| `hello-world` | `sha256:9ef51549c0503e5ee438e642ebdc26c7460a814cedd48ef7d02bfcf4340bbe10` | `sha256:931627e11960b1515d54afc61dd1d87aacdd3b3274f56eb74c1a30502c9866af` | `accelerator-daemon-d4cc67685-x4zqt`, 19:39:25 |
| `hello-universe` | `sha256:e51202b4f3020c568c3d7f33fa2a68195fe983b55043d70f0597e786121eaad0` | `sha256:b9300ef772530fc29e4101aa560f383ed9e3a61b599779c2d1c448fcece99020` | `accelerator-daemon-5cdcc8bf8d-qth7j`, 20:05:21 |

Each pod selects RuntimeClass `nvidia`, requests and limits `nvidia.com/gpu: 1`, and runs on
its exact run's worker advertising one allocatable GPU. The image supplies GHC 9.12.4,
Cabal 3.16.1.0, Fourmolu 0.19.0.1, HLint 3.10, Kind 0.33.0, kubectl 1.37.0, and Helm 4.3.0.
The authored 845-file scope still measures the run's original
`8f51333e732dca9ab234aaad99eec0a4856afa15b4c95835d18115381b11f582` during terminal teardown;
source changes begin only after the failed matrix exits.

The independent 20:06:52 UTC physical/ownership audit finds no Docker container, project mode,
generated-config ownership, or data-root ownership record. Both leases encode `closed` at record
version 4 and epochs 2/4. Both profiles retain their expected `consumed` state at version 2,
epochs 1/3, lease-version field 1: the failed-before-restart matrix has no later profile initialization.
The generated project config is absent, `.test_data` exists empty, and the operator test config
retains its exact hash. Only the ambient Xorg and GNOME GPU processes remain. The pre-existing
stopped Incus VM retains its UUID; the separately owned CPU gate VM is running for the worked-demo
validation. The read-only watchers stop cleanly at 20:07:01 UTC.

Sprint 24.38 owns the assertion-frame path projection; its source change expires this phase's covered
evidence. The corrected 25-root, 845-file scope measures
`08d45edf2e1b616834a61ccf12783a8f04c84589c9a40f4f20eeff2f9099ee96`, a source measurement with no native
NVIDIA gate pass of its own.

On 2026-10-20, Sprint 24.46 adds shared provider reachability admission: an absent provider returns
a failed teardown outcome before any start effect or guest descent. The covered core and demo
regression sources also change. The 25-root, 845-file scope now measures
`ecf6b4522ebbd983f3f702fe6b95e14c7d1c3843811b7fb0c781b3a5a094d0e7`.
This is a source measurement, with no new native Linux/NVIDIA gate pass. The available Apple M1 Max
host cannot supply this phase's native Linux/NVIDIA hardware. Earlier dated runs retain their
original scopes, measurements, and outcomes.

On 2026-10-21, native revalidation starts on `matt-caledon-desktop`, x86_64 Ubuntu 24.04.5 LTS,
Linux 7.0.0-38-generic, RTX 3090 driver 595.99.02, Docker 29.9.0. The repository Python
bootstrapper's `doctor` reports `substrate: linux-gpu (amd64)`. Preflight finds no Docker container
or demo `.build`, `.hostbootstrap`, `.test_data`, or `.data`. The ambient stopped Incus VM
`hostbootstrap-demo-vm` retains UUID `a62c4700-1bd7-45a1-9497-4b165a60ee91` and is preserved.
The 25-root, 845-file source digest matches
`ecf6b4522ebbd983f3f702fe6b95e14c7d1c3843811b7fb0c781b3a5a094d0e7` before execution.
The Poetry environment is installed, and the installed GHC 9.12.4 is temporarily selected in
place of the host's GHC 9.14.1 default. Repository-bootstrapper `test init` starts at
19:10:11 UTC. The complete native host static gate passes on the same visit; its dated
commands and result are recorded in the x86_64 Linux row of this phase's [Recorded runs](#recorded-runs).

The complete cold `test init` exits 0 by 19:28:25 UTC and writes operator config
`8a88f68edd459803fe6ffa8a60cabc4615fea91ce489842a6ba798fbab43136b`. The published CUDA/amd64
base is explicitly pulled at
`sha256:e4faab53cfaf88898c4e7c5c838396daa08f82cf4cb387906b8d35d181fdfa7a`.
The complete repository-bootstrapper `test run all` runs from 19:28:30.503 to 21:09:29.426 UTC,
with read-only placement observation spanning all four cluster generations. It exits 0 after 6,058.923 seconds
(100 minutes 58.923 seconds), reporting `test report: 10/10 passed`. Both `hello-world`
(`run-18c30882d031e`) and `hello-universe` (`run-18ee8b481bc83`) pass
`pristine-bootstrap`, `web-build`, `e2e-tabs`, `registry-persistence`, and
`durable-readback`, including both same-run destroy → up → read sequences.

All four generations pass the in-image quality gate, exported-runtime verification, unmodified
Kind import, registry delivery, and NVIDIA device-plugin/allocatable-GPU checks. The image toolchain
is directly verified as GHC 9.12.4, Cabal 3.16.1.0, Fourmolu 0.19.0.1, HLint 3.10, Kind 0.33.0,
kubectl 1.37.0, and Helm 4.3.0. Each cluster uses
`kindest/node:v1.37.0@sha256:a1ed56cfb0e7b93589bdf97c8cd566405a265939e3620fc4f5de89adff580ae5`.

| Variant and run | Generation | Local derived image ID | Pushed manifest digest |
|---|---|---|---|
| `hello-world`, `run-18c30882d031e` | 1 | `sha256:109287c62be795522bb38302305c41f501d1bc0991091721b6462d8699617da2` | `sha256:092fbd6996ef16106125eb81a536f941ce4eef0a8ceea3b21b06a7eb0cabdfb1` |
| `hello-world`, `run-18c30882d031e` | 2 | `sha256:6dae9f6b80c9d7bef0ba31f016895151c6d88ce5450f9adfbdb18e3c1526ae33` | `sha256:cd88be91e77fa2d643519658b2840c96ad60a2545f39bfae0d4f3749a8c36fe3` |
| `hello-universe`, `run-18ee8b481bc83` | 1 | `sha256:6fd296d6dccdaca40c58468ea1ea0f06638913dcfba90828b280732f1dbc5eb1` | `sha256:6b5a247053503e88fc8e24e02c64f2c02d9786826591fd954e4e3df7c2b2b651` |
| `hello-universe`, `run-18ee8b481bc83` | 2 | `sha256:b2b60fa9ed3433aea6c83da3339f3f5d475a7b287ebb1ba59475107c2c261b86` | `sha256:eb32295f2a439148599015fb88833db95cbef2a770f67d58daa8f8cd6ecb0bae` |

Direct read-only observations capture a distinct Running/Ready accelerator pod in every generation.
Each selects RuntimeClass `nvidia`, requests and limits `nvidia.com/gpu: 1`, has zero container
restarts, and runs on its exact run's worker advertising one allocatable GPU. The observer samples
every eight seconds for the first generation and every second for the remaining three, including
the short final Ready intervals of both same-run restarts.

| Run | Generation | Observed Ready (UTC) | Pod | Pod UID |
|---|---|---|---|---|
| `run-18c30882d031e` | 1 | 19:53:24 | `accelerator-daemon-58f675d4c6-gxcpw` | `71d963c9-fa24-437a-9e84-75719016ff25` |
| `run-18c30882d031e` | 2 | 20:18:34.459 | `accelerator-daemon-77957ddcf-m9xrd` | `f5745127-e3d4-4c64-92d7-43c3b39410c2` |
| `run-18ee8b481bc83` | 1 | 20:43:54.205 | `accelerator-daemon-6bcf794bdd-26xg5` | `23f8930e-71ba-4cfa-9578-fb0a0721c995` |
| `run-18ee8b481bc83` | 2 | 21:09:17.660 | `accelerator-daemon-57989c7787-dhrw8` | `8866fddc-f155-465b-b3f3-f12a6c36d4c7` |

The terminal protected-store/config/data/process audit passes at 21:09:51.753 UTC. Both leases
encode `closed` at record version 6, epochs 4 and 8. Both profiles encode `available` at
record version 3, epochs 3 and 7, with lease-version field 4. No project mode, generated-config
ownership, or data-root ownership record remains. The generated project config is absent,
`.test_data` is an empty nonsymlink directory, no Production `.data` is introduced, and the
operator test config retains its exact hash. No project process remains.

The independent physical/ambient audit passes at 21:10:08 UTC: Docker has no container, neither
run has a Kind cluster, and no lane, node, or exposure helper survives. The GPU compute-app query
is empty; the ambient Xorg and GNOME display processes remain. The pre-existing Incus VM is still
stopped with its original UUID and creation/last-used metadata. The owned observer exits cleanly
at 21:09:47.432 UTC, after recording all four placements. No manual runtime cleanup is needed.
All 25 roots and 845 files remeasure after the gate to
`ecf6b4522ebbd983f3f702fe6b95e14c7d1c3843811b7fb0c781b3a5a094d0e7`, matching preflight.
Earlier dated runs retain their original source provenance and outcomes.

After recording closure, the native focused `DocValidatorSpec` check passes 11/11 in 3.86 seconds.

#### Remaining Work

None.

### Sprint 27.11: NVIDIA acceptance of the current source tree [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: nvidia
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Establish native Linux/NVIDIA acceptance against the source tree whose paths this phase's
`**Evidence covers**` names. The documentation-validator and digest changes in the governance phase
expire the recorded acceptance under § C; so do the one-machine standards, which revise the standards file that
every deferred phase's covers digest measures, and the wider covers set, which now names the host-portable tree
this phase's x86_64 Linux gate-host run exercises. The dated evidence retains the source digest it exercised.
This sprint runs the live matrix on the one machine this phase declares; Sprint 27.13 records the x86_64 Linux
gate-host run on that same machine.

#### Deliverables

- The complete declared live matrix reports `10/10 passed` with observed accelerator placement.
- A Direct Harness run observes the registry Deployment and its owned record, then observes their
  release and the new acquisition in the same run's recreation.
- The terminal ownership audit confirms the run releases its project, config, data, and process ownership.
- Dated gate evidence records the native Linux/NVIDIA host, commands, result, and measured covers digest.

#### Validation

On 2026-12-22 and 2026-12-23 the declared live matrix ran on matt-caledon-desktop, native x86_64 Ubuntu 24.04.5 LTS (Linux 7.0.0-44-generic), with an NVIDIA GeForce RTX 3090 on driver 595.112.07, Docker 29.10.1, GHC 9.12.4 and Cabal 3.16.1.0, at its default soft open-file limit of 524,288. It ran from a demo state with no generated configuration, no protected store and an empty test-data directory, through the repository Python bootstrapper: test init, then test run with the nvidia-gpu gate and the all selection.

The live runs found two product defects before they passed, and each fix is held by a unit case and a reviewed mutation. The fixes landed in core/hostbootstrap-core/src/HostBootstrap/Cluster/Backend.hs and demo/src/HostBootstrapDemo/Commands.hs, with their cases in core/hostbootstrap-core/test/ClusterBackendSpec.hs and demo/test/CommandsSpec.hs, the two pins in core/hostbootstrap-core/test/SealedExportInventory.hs and demo/test/JourneySpec.hs, and the scope in quality/scopes/27.yaml. The first run reported 3 of 12: the Direct lane's e2e-tabs and durable-readback assertions read a durable file with a local cat in the outer host's own frame, and the interpreter refuses an unregistered local executable, so each failed with "local executable is not a registered host tool: cat". The assertion leaf now reads a plain cat of one file natively in the outer host frame and sends every other leaf, and every read in a crossed frame, through the interpreter unchanged; the unit case reads a real file, reports a missing file as a failed read, and shows a crossed frame is not read natively. Mutations: the guard widened to every frame, and the CUDA and allocation cases named in the scope each failed their own case and were reverted. The next runs then reached the engine-owned destroy and recreate and failed with "release retained cluster: the cluster ownership record is absent": the core's retained-cluster release resolved every cluster as the kind driver, so a Linux GPU cluster was looked up under its kind state directory while its records live under the nvkind one. The release now resolves the host's own driver through the substrate, and the unit case pins both state directories and both node sets; the mutation that stops selecting the accelerator driver fails it. Two guards pinned the changed surfaces and were updated deliberately: the sealed export pin of the cluster backend now lists the pure resolver, and the journey pin now names the assertion leaf. A readability finding in the lazy-read guard of the documentation reconciliation phase was split into named steps so the core roster scans clean.

Failed bring-ups leave state the next run refuses: after the image-build failure the harness reported its ownership records malformed and refused all ten rows. The state was archived outside the repository and the run directory, the leaked nvkind containers and their anonymous volumes were removed, and the matrix was rerun; the harness's own recovery did not settle a failed bring-up, which this sprint records rather than closes.

The matrix on the final candidate, whose covers digest measured 1ca3788ac4801583b67689722963705ba61de0935cc8e8844e12a0f85bd06ca9 before the run and after it, reported 10 of 10 passed with the full-run verdict that gate nvidia-gpu passed all 10 expected rows, from 21:22:52Z to 02:11:58Z, 4 hours 49 minutes (contended by the guest runs of the same session); the same matrix on the earlier candidate passed 10 of 10 in 4 hours 4 minutes. The generated run configurations were run-40ab76da0305c for hello-world and run-412af3d2eddba for hello-universe. Every row passed in both variants: pristine-bootstrap, web-build, e2e-tabs, registry-persistence and durable-readback.

Accelerator placement was observed rather than inferred: each of the four bring-ups reported "cluster reconcile: NVIDIA device plugin and allocatable GPU are ready" before the workload was released, and the daemon runs as an in-cluster pod that dials the web ClusterIP ingress. The browser journeys printed 48 receipts, 24 per variant run, all under the one deployment 3b504885043a660972e4998c3e38ca7ff6faca12055b55f544a25dbc28da7877. The direct registry Deployment and its owned record were observed across the engine's same-run destroy and recreate by the registry-persistence and durable-readback rows, each of which passed in both variants.

The terminal ownership audit is clean: both run leases encode closed and both profiles available, no mode or data-root record remains, the generated Production configuration is gone while the operator's test configuration remains, the test-data directory exists and is empty, no container of the run survives, incus lists no instance, and the kind cluster and volumes that remain belong to another project's workload and were left untouched.

#### Remaining Work

None.

### Sprint 27.12: Platform journey evidence [Done]

**Status**: Done
**Substrates**: nvidia
**Contracts checked**: [mutation and gate evidence](../documents/engineering/gate_evidence.md), [web service testing](../documents/engineering/web_service_testing.md).

#### Objective

Admit the exact engine, variant and backend receipts for native Ubuntu/NVIDIA from the unmodified release candidate.

#### Deliverables

A native Ubuntu run with NVIDIA device and backend identity, required browser results and observed cleanup tied to this candidate.

#### Validation

The roster was reconciled against the receipts of the final matrix on native Ubuntu with the NVIDIA GPU, run under the one deployment 3b504885043a660972e4998c3e38ca7ff6faca12055b55f544a25dbc28da7877. Each variant run closed 24 receipts and the two runs closed 48: accelerator-add on linux-gpu in Chromium, Firefox and WebKit, accelerator-refusal for an invalid number, budget-api for the variant, budget-content, status-content and tabs-navigation in all three browsers, overview-content for the variant in all three browsers, bundle-served, marker-lifecycle, marker-method-refusal for delete and put, and unknown-route for the not-found, nested-api and private-daemon paths. The accelerator-add receipts carry the linux-gpu backend and the CUDA worker's own hits from the daemon, and the device was a real RTX 3090 with allocatable GPU observed before each workload. The browser, variant and backend identity of every receipt names its run and deployment, and the observed cleanup is the terminal audit recorded by Sprint 27.11. A CPU-only or wrong-host receipt cannot appear in this roster: the host classified as the Linux GPU substrate before the matrix was admitted.

#### Remaining Work

None.

### Sprint 27.13: Gate-host acceptance on x86_64 Linux [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: nvidia
**Contracts checked**: [platform testing](../documents/engineering/testing.md), [code checks](../documents/engineering/code_check_doctrine.md)

#### Objective

Record the x86_64 Linux gate-host run on the machine this phase declares: the host static gate (§ JJ) and the
standalone documentation and structural tools, natively on that machine's x86_64 Ubuntu. The run fills the
`linux-cpu` on x86_64 cell of § JJ's coverage matrix and makes no substrate claim; Sprint 27.11 runs the live matrix
on the same machine. It is evidence for an x86_64 Linux gate host and for no other: the arm64 Linux and macOS gate
hosts belong to the [Apple Silicon acceptance phase](phase-26-apple-silicon-substrate.md), and the Windows gate host to
the [Windows and WSL2 acceptance phase](phase-28-windows-and-wsl2-substrate.md), each on its own machine.

The run is made at the host's default open-file limit and records the soft limit it ran under.
[Sprint 25.31](phase-25-documentation-reconciliation.md) makes the test sources read strictly and hold at each host's
default descriptor limit; this sprint records the run. The default is the reason: on 2026-12-15 the first complete
`cabal test all` from `core/` in an x86_64 Ubuntu 24.04.5 CPU guest, whose soft limit is the Ubuntu default of 1,024,
failed 95 of 6,123 cases with “Too many open files” before that sweep, and the same suite passed all 6,123 with the
soft limit at 1,048,576.

#### Deliverables

- `cabal build all` from `core/` and all four commands of the
  [host static gate](development_plan_standards.md#jj-host-portable-static-gate-and-test-harness) pass natively on
  the x86_64 Linux gate host at its default open-file limit, with the soft limit recorded beside each run.
- The standalone documentation and structural tools run as ordinary native processes on x86_64 Ubuntu, and one
  quality-tool receipt records the actual compiler, source selection, platform branches, checker and policy identity.
- Every difference from another family's totals is enumerated against the suites' own platform conditions, and the
  § JJ absence guards are shown to have run on this family rather than passed vacuously.
- A dated `**Gate evidence**` row names the family, architecture, machine and toolchain, each command with its totals,
  and the covers digest measured before and after the run, so the row names the tree it tested.

#### Validation

On 2026-12-23 the host static gate ran natively on matt-caledon-desktop at its default soft open-file limit of 524,288, recorded beside each run, against the final candidate whose covers digest measured 1ca3788ac4801583b67689722963705ba61de0935cc8e8844e12a0f85bd06ca9 before and after: cabal build all from core passed, cabal test all from core passed 6,345 of 6,345 in 4,905.91 seconds with its isolated prefix control and source-inventory controls passing, cabal test all from demo passed the 408 demo cases in 48.46 seconds beside the same 6,345 core cases in 5,742.94 seconds, poetry run python -m hostbootstrap.check_code passed over 13 source files, and poetry run python -m hostbootstrap.test_all passed with in-process coverage at 100%. An earlier sweep of the previous candidate failed two source guards that pin the changed surfaces; they were updated, rerun alone, and the complete sweep above is the confirming run on the final candidate.

The standalone tools ran as ordinary native processes: the documentation gate passed, the source inventory census merged to 1,163 inputs and the verifier accepted all 1,163 against the checkout and against a fresh copy of exactly those files, the demo census accepted 60, the source-inventory and source-parser controls passed 3 and 50 cases, the isolated core-prefix and cluster-ownership controls passed, and the structural readability scan of the quality package, the core roster and the demo roster each exited 0 with no failed coverage and no outstanding hard finding. The tool receipt names GHC 9.12.4, Cabal 3.16.1.0, Fourmolu 0.19.0.1, HLint 3.10, the readability catalog under the quality policy directory and the platform branches of x86_64 Linux. The Windows-only and macOS-only source branches are compiled out on this family; the portability and platform-absence guards in the core suite ran and passed on it, and the Windows and Apple families' own totals belong to their acceptance phases.

#### Remaining Work

None.

## Recorded runs

These dated rows cover the commands and inputs recorded at the time. The current gate additionally
requires the open qualifications above.

**Gate evidence**: 2026-10-21 ; `matt-caledon-desktop`, native x86_64 Ubuntu 24.04.5 LTS,
Linux 7.0.0-38-generic, NVIDIA GeForce RTX 3090 on driver 595.99.02, Docker 29.9.0,
GHC 9.12.4, Cabal 3.16.1.0, Poetry 1.8.2, repository-venv Python 3.12.3 ;
repository Python-bootstrapper `poetry run hostbootstrap run --project-root demo test init` then
`poetry run hostbootstrap run --project-root demo test run all` reporting `10/10 passed`,
followed by the terminal ownership audit and ambient-state audit ; pass ;
covers ecf6b4522ebbd983f3f702fe6b95e14c7d1c3843811b7fb0c781b3a5a094d0e7

The next row records the x86_64 Linux gate-host run of 2026-10-21. It establishes only its own run, for the covered
source and the machine it names; it does not stand in for the run Sprint 27.13 records.

**Gate evidence**: 2026-10-21 ; `matt-caledon-desktop`, native x86_64 Ubuntu 24.04.5 LTS,
Linux 7.0.0-38-generic, GHC 9.12.4, Cabal 3.16.1.0, Poetry 1.8.2,
repository-venv Python 3.12.3 ; `cabal build all` and plain `cabal test all` from `core/`,
`cabal build all` and plain `cabal test all` from `demo/`,
`poetry run python -m hostbootstrap.check_code` and
`poetry run python -m hostbootstrap.test_all` from the repository root ; pass ;
covers b53b1dffdc3ba5a75abfe5c000f1a6766e3dda0328ad34f40ed62fb290314328

## Remaining Work

None.

## Documentation Requirements

**Architecture contracts:**
- `documents/architecture/build_and_run_model.md` — GPU classification and the driver selection.

**Engineering contracts:**
- `documents/engineering/testing.md` — the gate kinds this phase closes on and the run it records.
- `documents/engineering/code_check_doctrine.md` — the standalone documentation and structural tools run natively on
  x86_64 Ubuntu.
- `documents/engineering/cluster_lifecycle.md` — the accelerator-capable cluster driver.
- `documents/engineering/accelerator_daemon.md` — the CUDA worker and in-cluster placement.

**Cross-references to verify:**
- `documents/operations/demo_runbook.md` — the GPU sequence and its device-request expectation.
