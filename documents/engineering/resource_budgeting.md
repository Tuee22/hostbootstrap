# Resource Budgeting

**Status**: Authoritative source
**Supersedes**: N/A
**Referenced by**: [documents index](../README.md), [schema](schema.md), [applied cordon](applied_cordon.md), [cluster lifecycle](cluster_lifecycle.md), [development plan standards](../../DEVELOPMENT_PLAN/development_plan_standards.md)

> **Purpose**: Explain the project resource ceiling, exact plan/provider admission, workload partition,
> applied controls, and explicit limits of the supported storage policies.

## TL;DR

The project supplies one `resources` value. Core provides canonical quantities and exact admission, not a
runtime default. Inside the `Cluster.Budget` admission chain, plan-indexed budget, provider capability,
workload fit, partition, slice, reservation, and live wall evidence retain one lineage, and equal numbers
from another plan are not interchangeable authority. Within that chain a positive caller-supplied number
cannot reserve a wall, and a successful raw observation cannot mint live wall authority.

No production lifecycle path runs that chain yet. Production sizes provider walls from the project envelope
through the canonical renderers, caps cluster nodes from the cluster slice, and preflights host capacity.
[What runs today](#what-runs-today) is the canonical statement of which controls apply; the
[applied cordon guide](applied_cordon.md) describes the same controls at the operation boundary.

## Current Status

[Cluster.Cordon.Foundation](../../core/hostbootstrap-core/internal/cluster-ownership/HostBootstrap/Cluster/Cordon/Foundation.hs)
owns opaque canonical-unit `ResourceBudget`, `parseQuantity`, capacity reads, exact sizing renderers, and
storage policy. [Cluster.Cordon](../../core/hostbootstrap-core/internal/cluster-ownership/HostBootstrap/Cluster/Cordon.hs) adapts
project configuration and supplies descriptive helpers such as `fitsBudget`.
[Cluster.Budget](../../core/hostbootstrap-core/src/HostBootstrap/Cluster/Budget.hs) owns exact plan-indexed
admission. These are distinct layers: a static helper result is not the capability for applying a wall.

Budget-capable configuration families implement the optional `BudgetCfg` class, whose pure
`budgetResourceEnvelope` projection describes their resource declaration. `withValidatedBudget` takes
only the admitted plan and a continuation, and reads that projection from the validated configuration
the plan retains. Repeated admissions therefore yield the same canonical budget value. The universal
`ProjectCfg` codec/context interface gains no resource method, and configuration families that do not
use budget admission need no instance. No public plan-config getter or independent admission envelope
participates in this route.

`ResourceBudget` has a private positional constructor. Its `budgetCpu`, `budgetMemoryBytes`, and
`budgetStorageBytes` readers are ordinary functions, so callers cannot replace a dimension by record
update. CPU is positive and bounded by `maxBound :: Int`; memory and storage are positive byte counts
bounded by `maxBound :: Int64`. Its `Show` instance preserves the record-shaped diagnostic text, field
order, and parentheses used by nested values.

No production lifecycle path mints a validated budget or runs workload fit, partition, or journal-derived
wall reservation; see [What runs today](#what-runs-today). Production adoption of that chain is owed by
[the worked demo phase](../../DEVELOPMENT_PLAN/phase-24-worked-demo.md), as
[standards ? O](../../DEVELOPMENT_PLAN/development_plan_standards.md#o-resource-budget-and-cordoning) records.

A canonical quantity or budget refuses with a **closed answer**, not a sentence. `QuantityError` has six
constructors in two groups:

| Group | Constructor | Refusal |
|---|---|---|
| quantity text | `QuantityNotANumber` | the text does not begin with a number |
| quantity text | `QuantityMalformedNumber` | the numeric part is not a decimal number |
| quantity text | `QuantityUnknownUnit` | the unit suffix is not an accepted one |
| quantity text | `QuantityNotWholeBytes` | the value scales to a fraction of a byte |
| budget dimension | `DimensionNotPositive` | the named `BudgetDimension` (cpu, memory, or storage) is zero or negative |
| budget dimension | `DimensionAboveBound` | the named `BudgetDimension` is above the supported bound |

`renderQuantityError` is the one place that
turns a refusal into the operator-facing sentence, so a caller can ask which dimension failed without
matching on rendered text and the diagnostic cannot drift from the answer. The cluster's plan-indexed
admission carries that value as `InvalidQuantity` rather than interpolating it into a string.

Core's `PlanOwnedClusterConfig`
([Cluster.Lifecycle](../../core/hostbootstrap-core/src/HostBootstrap/Cluster/Lifecycle.hs)) retains the
selected Kind/nvkind driver, canonical config bytes and digest, state/config paths, exposure intents, node
mapping, and declared workload. The demo builds it from its own cluster-config rendering through
`withExactPlanOwnedClusterConfig`; a derived project does not redefine the type. Cluster preparation consumes
that package, the matching Running provider dependency, and a prepared gate. It does not reconstruct a second
config file or accept an unrelated envelope.

The closed driver is part of the cluster declaration at the initial plan-side or execution-side
join, beside the exact resource and budget-slice checks. Rendered-config binding derives it from
the joined package's resolved plan. It cannot change the selected driver, node identities, resource
placement or owner; the demo renderer and binder read the same retained driver.

## What runs today

This section is the canonical statement of the resource controls production applies;
[standards § O](../../DEVELOPMENT_PLAN/development_plan_standards.md#o-resource-budget-and-cordoning) states
the same boundary for the plan.

| Control | Where it runs | What it enforces |
|---|---|---|
| Metal host preflight | `preflightHostBudget`, called by the demo's lifecycle preflight on the metal frame | CPU, memory, and storage each fit host totals; memory additionally keeps the fixed `hostMemoryReserveBytes` (4 GiB) for the host OS, Docker, and the orchestrator. CPU and storage carry no reserve. On Windows the storage figure includes swap. |
| Provider VM walls | the Lima provider backend and the demo's provider bring-up render the project envelope through `planProviderProvision` and the canonical sizing renderers when a Lima, Incus, or WSL2 provider is created | whole-gibibyte sizing; a value the renderer cannot express exactly is refused rather than rounded |
| WSL2 global wall | `HostBootstrap.Wsl2.GlobalWall` | the shared utility-VM CPU/memory wall under its ownership clauses (see [WSL2](wsl2.md#resource-wall-and-global-effect)) |
| Kind/nvkind node cap | the demo and the Bare route take their cluster slice from the execution-bound partition (`withExecutionClusterBudget`); the owned-cluster backend's `cordonOwnedCluster` applies it | `docker update` CPU, memory, and memory-swap on each bound node container. Each node receives its floored share of the cluster slice. |

A `ResourceSlice` proves its budget belongs to one planned resource and, because it comes only from a partition,
that the concurrent slices fit one budget. Both the descriptive `clusterNodeCordonArgs` path and
the owned-cluster backend divide the cluster slice through `clusterNodeBudgetShare`. Every dimension is
floored by the exact declared node count, and a dimension smaller than that count refuses before updates.

A step action holds a `StepExecution` and never a plan. Core therefore projects the one fact the chain needs from
the retained configuration, its resource envelope (`cfgResourceEnvelope`), into the execution when it mints it from
the exact admitted plan, and `withExecutionClusterBudget` derives the whole chain from that execution: the plan's
`ValidatedBudget`, the provider's admission, the verified `PlannedWorkloadSet`, the `BudgetPartition`, and the
executing cluster's own slice through `withResourceSliceFor`. The cluster's slice is what the effective budget leaves
after the declared provider overhead, and every digest is computed from plain `WorkloadShape` data by the same
functions (`workloadSetIdentity`, `budgetPartitionIdentity`, `chartDeclarationIdentity`, `clusterBudgetPlan`), so a
chart declaration authored before any plan exists and the set derived from the admitted plan are one computation.
The demo's cluster step takes its slice this way, and the chart preparer additionally requires the
`ChartWorkloadBinding` that `withMatchingChartWorkloadDeclaration` yields for the declaration, set, and partition.

The provider overhead is a typed value. `providerKeepsBack` takes a positive `ResourceBudget` (a zero quantity is not
representable), and `providerKeepsNothing` is the explicit declaration that the provider has no guest to keep anything
back. The chain admits `providerKeepsNothing` only for a backend that runs the cluster's nodes directly on a host
daemon with no guest (`DockerNodeBackend`, `BareLinuxBackend`) and refuses it for Colima, Lima, Incus, and WSL2, so a
VM provider cannot be sized as if it kept nothing. The Bare route declares `providerKeepsNothing` over
`DockerNodeBackend`, so its cluster takes its whole configured envelope, as it did before the chain, while the same
validated budget, provider admission, workload fit, and partition run first. The partition identity encodes the two
overhead forms apart.

Production applies `withProviderWallReservation` nowhere, and the direct-Colima consumer that requires the full
wall chain (`prepareColimaWallCall`) has no production caller. The core suites exercise the rest.

## The Budget Field

`resources` is project-owned configuration. Quantity syntax is decoded through the canonical parser;
private smart constructors validate the demo's resource floors, replica counts, ports, and timeouts.
Canonical admission rejects non-positive and above-bound dimensions. Provider admission also rejects
unsupported whole-gibibyte precision. Docker admission uses the canonical node renderer to check minimum
memory, signed CPU/swap bounds, and exact CLI byte parsing while retaining normal byte-granular budgets.
Context carries no independent duplicate budget.

The demo assembler supplies its concrete lifecycle resources for both Production and Harness. Examples
and tests may use smaller values; those values are not a core default or evidence that the complete demo
fits them. Dated capacity and duration measurements belong in the owning development-plan records.

## The One Ceiling

This section states the target contract the `Cluster.Budget` kernels implement; no production path runs it
yet (see [What runs today](#what-runs-today)). The effective budget and its partition are produced from one
admitted plan:

1. Select the exact planned provider and matching topology/resource evidence.
2. Verify the requested quantities against that provider's supported units and capabilities.
3. Admit the complete declared concurrent workload and its minimum requirements.
4. Construct a partition whose positive slices plus explicit provider overhead fit the effective budget.
5. Derive the provider-wall reservation from the exact durable `PreparedGate`.
6. Apply through the owning backend and settle only its opaque exact observation.

`withProviderWallReservation` retains the gate's plan digest, provider operation key, session, fence,
attempt and physical journal version. Its constructor is hidden and all eight indices are nominal.
It names no workload partition, because a provider node precedes its cluster; a running step mints the same reservation
with `withStepProviderWallReservation` from its execution's plan digest.
`preparePlanOwnedProviderWallCall` compares the retained plan digest and operation key again at the
consumer join. A reservation journaled for another provider operation returns
`InvalidProviderPackage "the reservation was journaled for another provider operation"`, even when
both providers use the same fence. Sharing budget or partition lineage does not replace that check.

Only the hidden owning-adapter bridge can mint a `ProviderWallSettlementPermit` for the exact prepared
call and its journal lineage. The mint admits only positive-epoch applied, already-exact and migrated
observations, storing them as the private closed `SettledWallObservation` sum. Settlement consumes
that success-only value: applied becomes `Created`, already exact `Unchanged`, and migrated
`Repaired` with its receipt. Refused, failed, uncertain and zero-epoch observations cannot reach
settlement. WSL success also produces its global-wall lease; every other provider takes the ordinary
live-wall continuation. Each provider constructor is named at that decision.

A source guard enumerates all `src/`, `internal/` and `app/` imports of the private budget kernel.
Only the budget facade and Colima settlement bridge import it; the bridge imports neither reservation
nor prepared-call constructors. Static runtime controls link the actual built private kernel in a
temporary test executable while the public hidden-module and permit-forging fixtures remain enforced.

A `ResourceSlice` comes only from its partition through `withBudgetPartition` and `withResourceSliceFor`; applying
the full parent budget to several concurrent children would duplicate the allowance and cannot be represented by that
partition, and no public function mints a slice outside one. Workload declaration
must include service resources and overhead; a static web-only API example does not replace it.

## Verify Capacity

Host and cluster capacity checks classify unsupported information explicitly. The metal host check adds the
fixed `hostMemoryReserveBytes` (4 GiB) to the memory budget before comparing it with total host memory; CPU
and storage have no reserve, and the reserve is not configurable. Provider sizing then renders the exact
quantities. Capacity observation
alone does not establish ownership or authorize changing a running VM.

Host capacity is read independently of provider mutation. `CapacityReadPlan` uses separate `CpuSource`,
`MemorySource`, and `StorageSource` types, so a memory reader cannot occupy the CPU slot. Each dimension
has a total reader for its declared sources.

| Native host | CPU | Memory | Free storage |
|---|---|---|---|
| Linux | processor entries in `/proc/cpuinfo` | MemAvailable in `/proc/meminfo`, scaled from kB to bytes | `df -P -k /`, scaled from 1K blocks to bytes |
| macOS | `sysctl -n hw.ncpu` | `sysctl -n hw.memsize` | `df -P -k /` |
| Windows | Win32 GetSystemInfo logical processors | GlobalMemoryStatusEx total physical bytes | GetDiskFreeSpaceExW available bytes on the Windows system volume |

The Windows bindings live in a private capacity library built on every host. Off Windows they return
`WindowsCapacityUnsupported`; native API failures and nonpositive results retain typed reasons. The
Foundation renders those reasons at its descriptive boundary. No PowerShell tool is required for a
Windows read. POSIX commands are `HostCommand` values run by `interpretHostCommand`, retaining the selected
absolute tool and its exact argument vector. Missing tools are explicit refusals.

Procfs reads consume strict text before leaving their IO failure boundary. `parseCpuinfoProcessors`,
`parseMemAvailableBytes`, and `parsePositiveInteger` own the pure parsing; the last strips surrounding
whitespace before validating a positive integer. Tests drive the same capacity entry point and command
interpreter as production, and native capacity must resolve positive CPU, memory, and storage on a supported
gate host.

The Dhall `fitsWithin` and `split` functions operate on numeric artifact values and are pinned by evaluation
tests. The configuration-facing `fitsBudget` agrees with `fitsWithin`: total replicated CPU and memory
limits must fit the budget, and every pod's CPU and memory request must fit its own limit, including when
its replica count is zero. A request above its limit returns `Overflow "cpuRequest" request limit` or
`Overflow "memoryRequest" request limit`. Neither predicate compares storage.
Runtime project configs carry typed text quantities and no independent resolved pod set, so they do
not gain a universal fit proof by attaching that Dhall assertion. The authoritative workload/partition join
occurs in `Cluster.Budget`.

## Provider Identity Before Budget Admission

Provider identity is derived from the exact plan resource and topology, not a conventional step name or the
current frame alone. VM-backed topology identifies its declared provider frame; the Direct path retains a
plan-local reservation and canonical host-root share. Direct admission does not authorize physical-host
stop/delete or claim an outer VM wall.

Provider readiness is a fresh probe of the exact managed generation. Cluster preparation reruns that probe
through its complete operation preconditions. Wrong backend, plan, frame, resource, generation, or journal
lineage refuses before the backend effect.

## Cordoning Per Substrate

| Realization | Applied contract and limits |
|---|---|
| Incus | Exact VM creation sizing and managed provider/share identity; retained owned CPU, memory and root-disk limits are compared canonically, and drift returns Conflict with destroy-and-reprovision as the remedy |
| Lima | Owned provisioning compares native numeric CPU/memory/disk quantities with the declaration and refuses drift without mutation; retained native identity and writable share observation stay under the recorded transaction |
| Direct Colima | Isolated managed profile/home/context; CPU and memory plus canonical 20-GiB root and `total-20`-GiB data disks; exact force cleanup |
| WSL2 | Owned global utility-VM CPU/memory wall plus the original requested distro storage cap, recorded before installation; changed storage and conflicting concurrent global declarations refuse |
| Direct Linux | Plan-local provider admission and cluster-node CPU/memory controls; no claim of an outer provider wall |
| Kind/nvkind nodes | Identity-checked Docker updates using immutable container IDs and floored per-node shares of one cluster slice |

The kind-node limit renderer and its named-container wrapper return a refusal when Docker cannot express
the CPU/memory ceiling exactly. Whole CPU counts must fit the signed 64-bit nanocore field; doubled memory
must fit the signed 64-bit swap field. Memory must meet the Linux daemon's 6291456-byte minimum. Those are
Docker representation/admission limits, separate from observing whether a budget fits the host.
[Moby resource fields](https://github.com/moby/moby/blob/v28.0.0/api/types/container/hostconfig.go#L341-L369),
[daemon minimum](https://github.com/moby/moby/blob/v28.0.0/daemon/daemon_unix.go#L385-L390).

Docker CLI byte parsing passes decimal byte counts through binary64. The renderer therefore requires an
exact integer round trip; doubling an exact value preserves that precision within the signed range. It
accepts representable values above 2^53 rather than imposing a blanket magnitude cap. The largest accepted
memory under the doubled-swap bound is 4611686018427387392 bytes.
[Docker CLI byte parser](https://github.com/docker/go-units/blob/v0.5.0/size.go#L101-L111).

`kindNodeCordonLimits` and the named wrappers share this one rendering. `cordonOwnedCluster` checks the
result before ownership observation or a backend command; invalid limits return `ClusterOwnershipBudget`
with the canonical reason. A valid rendering still grants no authority to apply a wall.

`admitProviderBudget` uses that same canonical renderer for Docker and returns its refusal as
`InvalidBudget` before producing an effective budget. Byte-granular memory remains admissible whenever
the renderer can express it exactly. This numeric admission is separate from Docker's unsupported
storage-wall policy below.

`storageCordonPolicy` in `Cluster.Cordon.Foundation` is the storage-wall vocabulary: it maps each
`StorageCordonTarget` to the wall mechanism a provider builder applies or to a typed unsupported reason.

| Target | Policy answer |
|---|---|
| `ColimaVmStorage` | `StorageCordonSupported ColimaDiskFlag` |
| `LimaVmStorage` | `StorageCordonSupported LimaDiskFlag` |
| `IncusVmStorage` | `StorageCordonSupported IncusRootDiskLimit` |
| `Wsl2DistroStorage` | `StorageCordonSupported Wsl2VhdSize` |
| `DockerNodeStorage` | `StorageCordonUnsupported DockerUpdateStorageUnavailable` |
| `BareLinuxStorage` | `StorageCordonUnsupported BareLinuxQuotaAndImageGcUnavailable` |

`Cluster.Budget` maps each provider to its target and takes the mechanism or unsupported reason from
this policy. Its prepared storage-wall call carries that same `StorageCordonMechanism`; argument rendering
uses the selected mechanism. Bare Linux refuses during provider-budget admission before a prepared call
exists, retaining the policy's unsupported reason. The pure policy answer grants no authority to apply a wall.
[Storage ceilings have one policy](../../DEVELOPMENT_PLAN/rationale.md#storage-ceilings-have-one-policy)
explains why the decision has one owner.

Bare Linux has no storage wall. Its storage accounting is not a runtime quota or image-GC controller, and
preflighted free space must not be described as an enforced storage ceiling. Docker's node-update interface does not enforce the declared storage share.
See [applied cordon](applied_cordon.md) for the same limit at the operation boundary.

## Validation

Run `cabal test all` from `core/`. Quantity, budget, provider, cluster, and compile-fail
cases cover exact parsing, complete partitions, rejected cross-plan evidence, raw-observation refusal,
prepared settlement, and identity substitution. `CordonSpec` pins constructor bounds, reader values, and
the preserved `Show` rendering. [RecordUpdateBudget.hs](../../core/hostbootstrap-core/test/compile-fail/RecordUpdateBudget.hs)
probes record-update refusal with the real reader in scope. `BudgetSpec` compares prepared mechanisms and
unsupported reasons with the canonical policy. The demo's cluster-config cases check that rendered driver,
node mapping, workload, and exposure data remain bound to the same package.

Static host tests establish those program contracts. The [cluster lifecycle phase](../../DEVELOPMENT_PLAN/phase-16-cluster-lifecycle-and-cordoning.md),
[worked demo phase](../../DEVELOPMENT_PLAN/phase-24-worked-demo.md), and terminal substrate acceptance phases
record live provider and workload evidence. [Testing](testing.md) defines the distinction.

The generic provider-start result, projection capability and fresh-managed-phase capability share
a declaration home in the private provider-start-internal leaf. That library depends only on base.
The public lifecycle imports those same types without exposing their module or constructors;
closed owning bridges and generic lifecycle code can share them without a dependency on the
public authority implementation.

Colima owner tokens, origin filenames, acquisition and invocation digests, and namespace/toolchain
owner binding share one private pure identity algebra. The public adapter projects its actual plan,
prepared wall, journal gate and retained backend into that algebra. Domain tags, canonical UTF-8/NUL
framing, field order and the four owner-binding digest groups are fixed protocol data; the resulting
strings carry no authority until the owning backend and exact settlement joins admit them.

The static owned Colima settlement cases feed an actual native fixture-resolved toolchain and
shared private identity inputs to `settleColimaWallCall`. Applied settlement joins a created wall
to a `Created` provider; exact settlement joins an unchanged wall to a `Repaired` provider.
An unowned conflict, failed acquisition or unsupported observation retains its declared refusal
category. CoverageManifest declares the POSIX native fixture requirement and checks the actual
unsupported result on its other branch; these static checks establish no live provider run.

Storage-wall settlement requires a private permit joined to the prepared call, journal gate, and
live provider wall. Its resulting proof retains that wall's epoch; a refusal, failure, uncertainty,
or mismatched ceiling cannot produce the proof.

Storage-wall preparation reuses the Lima and Incus production sizing renderers and the shared WSL2
VHD-size renderer used by installation, so the evidence describes the same tokens the provider
launches.


The direct Linux GPU provider's provision plan retains the requested resource envelope and reports
CPU, memory, and storage walls as unsupported for the direct host. The demo reports that the outer
image build and project container run uncapped; this decision does not claim that the later nvkind
node cordons have been applied. The prepared provider reservation still governs the lifecycle.
