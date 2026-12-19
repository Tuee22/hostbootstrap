# hostbootstrap-demo Runbook

**Status**: Authoritative source
**Supersedes**: the earlier demo narrative that described validation, recursive teardown, and test scoping without separating built behavior from intended behavior
**Referenced by**: [documents index](../README.md), [testing](../engineering/testing.md), [binary context](../architecture/binary_context_config.md), [WSL2](../engineering/wsl2.md)

> **Purpose**: Give operators an honest guide to the demo's current command surface, lift chain,
> durable path, harness behavior, and validation limitations.


## Consumer quality contract

The demo is the reference adopter. Its own source-only governance prefix carries an authored README,
agent entry, documents index and standards, engineering and operations contracts, and an ordered
development plan with its local standard and sole status index. Its Cabal workspace selects the
sibling foundation revision. The standalone checker uses the supplied project root. Foundation tests
that inspect the outer checkout must select that outer root explicitly even when launched inside the demo.

## Consumer acceptance

| Subject | Evidence on the selected candidate |
|---|---|
| Isolated governance | A clean consumer prefix validates with an incomplete application. A broken local link or weaker overlay fails the demo gate alone. |
| Sources and artifacts | The normal check-code route covers native, test and web components. The demo's extension runs the shared source audit and structural check, and a structural violation fails the route. A clean source build regenerates its bridge, bundle and host binary without tracked output. |
| Public service | Observe the contents of Overview, Budget and Status, both configured messages, daemon-backed accelerator success on capable hardware and real refusal on CPU. Assert marker absent, write, read, method refusal and unknown-route behavior at the public service. Keep the private daemon route private. Each case closes only with a receipt per journey, variant and engine. |
| Verdict | Reconcile each selected service, engine, variant and journey against independent terminal observations. Kill a route or budget mutant at the prescribed public assertion. Exercise failed-only repair, resume and final authorized confirmation. |

The [worked demo phase](../../DEVELOPMENT_PLAN/phase-24-worked-demo.md) owns the independent suite,
consumer check-code adoption and case-level browser receipts. Existing Playwright cases and deployment
commands are described below. The [browser contract](../engineering/web_service_testing.md) defines coverage,
and the [migration guide](../engineering/project_migration.md) applies the same procedure to other projects.

## TL;DR

- `hostbootstrap-demo` is a project binary that depends on `hostbootstrap-core` and contributes one
  substrate-selected
  `demoChainFor :: Substrate -> CanonicalProjectRoot scope rootId -> ProjectConfig scope -> [Step]`,
  installed through `addSteps`. There is no base-image LABEL/ENTRYPOINT
  integration mode.
- `project up` executes the exact recursive Chain, while `project down`/`destroy` execute the retained
  plan's child-first reverse projection. Every child invocation is admitted only through the root-signed
  handoff, at every depth; the operator sequence remains root-only, with no nested form to type. The
  [authenticated handoff and child admission phase](../../DEVELOPMENT_PLAN/phase-13-authenticated-handoff-and-child-admission.md)
  owns the handoff and child-plan authority, and the
  [recursive-lifecycle-command phase](../../DEVELOPMENT_PLAN/phase-17-recursive-lifecycle-command.md) owns
  Production descent, child acquisition integration, and recursive forward/reverse traversal.
- At a chart reverse node, the shared command projects the exact chart from the retained plan, reads only its
  plan/frame/resource-keyed ownership record, verifies those coordinates, and derives Helm cleanup identity
  from that chart. Missing records are foreign, mismatches fail before mutation, and released tombstones retry
  as an already-converged result.
- Before chart apply, the demo measures the exact image and in-image binary, builds the narrowed Production
  role manifest, relays it to the root-only activation signer, installs the signed immutable revision under the
  durable data root, and gives Helm only that revision basename. The pod verifies the revision with the
  independently installed public key before selecting or acquiring its closed service program.
- The chain includes the S3 store before the registry and, on every substrate except `windows-cpu`, places
  the accelerator daemon after the workload (see [accelerator placement](#accelerator-placement)).
- Before lifecycle adapters consume that chain, the pure exact-slice projection classifies its typed operations
  into provider, cluster, workload, service, and assertion roles. VM and Direct plans retain distinct provider
  prefixes but both require one immediate provider-to-cluster edge and cluster-local workload suffix. The
  projection refuses unknown identities, missing or duplicate singleton roles, wrong-frame workloads, broken
  dependency prefixes, or a config whose canonical digest differs from the admitted plan.
- On the `linux-cpu` Incus lane, the VM deployment action receives its exact `StepExecution`. Before
  share attachment, cluster work, or descent, it resolves only that node's plan-owned provider resource,
  prepares and settles provision, prepares and settles a live Ready probe, records the settled provider
  identity, and registers the invocation-local pending provider dependency package. A failed, foreign, or
  provisional path registers no package. The worked-demo acceptance exercises this path through fresh Incus
  guests and terminal retained-record deletion.
- The Direct Linux GPU lane applies the same exact producer discipline to its current-metal-frame provider
  reservation without inventing a VM. After Docker discovery and before CUDA, image construction, cluster
  work, or descent, the build action settles the plan-owned Direct reservation and verifies the canonical
  project root plus the configured base-image egress probe. Only its managed Ready result records the
  `reserved` reverse identity and registers the Direct invocation-local dependency package. Direct reverse
  remains journal terminalization only; this does not claim a physical host-provider release.
- The VM chain has an explicit `copy-source` node between provider settlement and VM descent. On Incus it
  freshly opens the invocation-local provider dependency, resolves only its own durable-share resource, and
  keeps both provider and managed share handles inside one continuation while attaching the canonical host
  durable root at the provider-selected absolute guest target. Mount validation and exact guest-alias
  reconciliation finish before the continuation returns. No share handle is carried into the later descent node, and the
  Direct chain declares no copy-source action.
- VM-backed lanes carry host `.data` through the stable `/var/tmp/hostbootstrap-demo-data` guest alias
  into kind and the pod; the Direct Linux GPU lane binds the canonical absolute host `.data` path into
  nvkind and creates no alias (see [Durable Data](#durable-data)). The durable-readback case writes before and reads after an engine-owned fresh
  same-run lifecycle generation.
- `test run <case-id>` selects one compiled case, and `test run --gate <gate-id> all` runs the whole matrix
  under a phase gate the demo declares. Each variant is admitted under an exact Harness plan and
  owns `.test_data/<runId>`. The long gate
  still creates real provider, Docker, and cluster state, so use a disposable host with no production demo
  state.

## Current Status

The host-native binary, frame handoff, provider folds, project-image build, kind/nvkind lifecycle, S3 store
and registry deployment, chart, web/accelerator services, and compiled harness cases exist. Static tests
cover many pure builders and failure paths. Current native-hardware closure, exact test totals, and dated
evidence belong only in [the development-plan index](../../DEVELOPMENT_PLAN/README.md).

Both VM-backed and Direct project-image builds pull and resolve the published base to a repository digest,
measure a clean Docker context and the selected builder, and sign a fresh `hostbootstrap/build/v1` binding with
the separately provisioned `<executable>.build.key`. After every stable binary copy, the Python builder invokes
one exact private entry in that binary; Haskell installs or validates the handoff secret/public pair, distinct
build secret, and distinct activation secret/public pair without creating config. Existing valid material is
retained, missing public halves are reconstructed only from their retained secret, and orphaned, malformed, or
mismatched material refuses. Python never reads or creates key bytes. Build authority, its public key, coordinator identity,
and image-build config are transient BuildKit secrets; the measured builder is supplied through the read-only
`hostbootstrap-builder` named build context. The Dockerfile runs authenticated, no-cache
`check-code` before compiling the final binary. The final Cabal invocation keeps the same `-Werror`
configuration as that gate and refuses an empty selected executable. After the web build, the Dockerfile
copies the source-built, digest-bound authenticated builder bytes from its build-only libexec path into a new
regular bin-path runtime file, final-materializes the config, both public keys, and web bundle, removes the
build-only authority, and refuses empty runtime artifacts. The coordinator repeats those checks against an
exported probe container before it reports build #3 complete.
Runtime therefore does not depend on BuildKit snapshotting either the in-container linked Cabal product or a
direct large-file named-context copy. The
Dockerfile does not mint an image-build config from its own arguments.

Cluster creation has one closed backend selected by the plan-owned cluster package. A Kind plan requires the
resolved Kind, Docker, Kubectl, and Helm identities; an nvkind plan requires nvkind instead of Kind and never
falls back to it. Discovery mints no backend when a required tool is absent, and later operations refuse a
changed driver, config bytes/digest, or ownership identity before mutation. Operators therefore repair the
declared host-tool installation or regenerate the exact admitted plan; substituting a similarly named binary
or editing the rendered cluster config in place is not a recovery path.

Automatic local exposure is runtime-owned. Host-port numbers are absent from Dhall and canonical Kind/nvkind
config. After cluster readiness, an identity-bound relay built from the exact derived project image joins the
cluster network, Docker atomically selects and binds its loopback publications, and authenticated inspection
produces the opaque service endpoints carried to fixed successors. Every application-facing local client
selects its semantic service only inside that lexical resolved-endpoint continuation. Reverse authenticates
and removes the exact relay before cluster deletion, retaining the exposure record on any mismatch.

The `deploy-kind`/nvkind node consumes the authenticated provider package carried into its child frame.
It fresh-probes that exact parent-owned generation, derives its cluster package from the node's opaque admitted
execution projection, writes the canonical config, reconciles ownership, applies the budget cordon, verifies
fresh readiness, settles the runtime exposure, and publishes only the pending cluster dependency package for
fixed successors. A refusal
at any stage leaves no readiness/package to consume.

A failed `project up` handles its own failure in this order:

1. The same command runs the failed-Up unwind. It attempts the admitted reverse work for the operations the
   forward run reached but did not settle, in child-first order, and reports any resource it leaves unsettled.
   The forward failure stays the command's error; a cleanup failure is reported beside it and never replaces it.
2. The failed invocation keeps its consumed Up reservation, so a second `project up` refuses rather than
   replaying it. The reverse entry is that invocation's only continuation.
3. After correcting the reported provider, tool, ownership, or config mismatch, run `project down` or
   `project destroy`. It advances the failed invocation through its exact reverse path, which re-attempts any
   work the unwind left unsettled.
4. Start a fresh `project up`.

On the Linux CPU Incus lane, when `project up` refuses the retained VM's owner claim after a completed
`project down`, verify the VM's exact identity and ownership before restoring its original claim. After
restoring the claim, run `project destroy` first. In this state, `project down` can leave a durable reverse
intent when it cannot enter the stopped guest or finds a cluster that was already released. That intent
prevents the subsequent `project destroy` from starting.

The unwind's authority and records are defined in
[composition methodology](../architecture/composition_methodology.md) and
[lifecycle state model](../architecture/lifecycle_state_model.md).

The VM placement witness under `/run/hostbootstrap` is recreated after the
provider share transaction settles. This ordering matters on Incus because
attaching the exact virtiofs device stops and starts the VM, clearing `/run`;
the child context never relies on the earlier bootstrap-time witness.

Operator-significant boundaries are:

- a callback-free non-core reverse node is foreign-retained; it is never reported as released without a
  resource-specific callback;
- Direct provider reverse terminalizes its journal reservation and reports physical host stop/delete as
  `Unsupported`;
- the Direct lane releases its retained nvkind cluster through a demo-owned pre-parser entry that standards
  § P forbids, and the [worked-demo phase](../../DEVELOPMENT_PLAN/phase-24-worked-demo.md) owes its deletion
  (see [Down and Destroy](#down-and-destroy));
- bare Linux has no runtime storage quota or image-GC wall;
- terminal hardware acceptance follows each substrate's declared gate; current completion and dated
  evidence are recorded in the [development-plan index](../../DEVELOPMENT_PLAN/README.md).

## Build and Config

The Python entry point builds the sole Cabal executable host-native into `.build/<executable>` and hands
off its arguments. It selects the project root's sole top-level Cabal file (or the one `--cabal-file`
names when the root holds more than one) and runs `cabal update` only when the cached package index is
missing or stale. `--offline` builds from the existing cached index and store, runs no index update, and
refuses when no index is cached. See
[Python/Haskell boundary](../architecture/python_haskell_boundary.md#network-and-offline-behavior).

The demo host build and later Linux image build both use `demo/cabal.project`. It contains no
base-owned absolute import; the container inherits the warm store opportunistically and may compile
cache misses. Published-base pull behavior is documented in
[build and run model](../architecture/build_and_run_model.md).

Initialize the executable-sibling root config with:

```text
hostbootstrap-demo project init
```

Normal commands load that sibling `hostbootstrap-demo.dhall`. Child configs adjust context but retain the
full demo project record and raw parent envelope (`projectConfigFromContext`); they are not least-privilege
parameter types. Their ownership is also split: the composite pristine-bootstrap derives/streams the VM config,
the descent the `context-init` step declares carries the container payload that the handoff streams, and
the chart transaction renders the service ConfigMap while the daemon action renders its own ConfigMap. The
context-init step's action body only announces the
container handoff and anchors the frame. VM/container payloads are written at the child's executable-sibling path before
dispatch; there is no config bind-mount. Before any remote effect, the root coordinator projects every
reachable child config and admits its canonical bytes and digests into one `RootedPlanCatalog`; each child
rebuilds its config and plan and exact-matches them against that catalog (see
[generic project model](../architecture/generic_project_model.md)).

The metal frame's VM segment has three plan nodes after the provider launch: the host-native binary build in the guest
(`build-pb`), the guest Docker install and daemon wait (`ensure-docker`), and the project image build (`build-image`). The
in-VM daemon is a resource of the plan, and the image build mints its plan-indexed readiness by polling `docker info` through
the plan's own Docker resource before it builds, so the build cannot run before the install node or against another plan's
daemon. The Direct lane has no in-VM daemon: its host Docker is the project's tool, not a planned resource, and its image
build takes no Docker readiness witness.

## Inspect Before Mutating

The read-only context surface is:

```text
hostbootstrap-demo context inspect
hostbootstrap-demo context path
hostbootstrap-demo context show [FILE]
hostbootstrap-demo context schema
hostbootstrap-demo context render [--artifact NAME]
```

Use `project up --dry-run` to render the selected step chain without executing any step. It is read-only: it
opens no protected authority store and takes no Production mode, so it neither refuses while a Harness run holds
the mode nor blocks a later `test run`, `project down`, or `project destroy`.

## Bring-up Chain

VM-backed lanes descend host → provider VM → project container. Their exact plan authors the provider at the
descended VM frame. Native Linux GPU authors a distinct Direct reservation provider at the metal frame and uses a direct
host → GPU-enabled project-container path and nvkind. The provider abstraction is
`SubstrateProvider`/`LiftLayer`, with no parallel target dispatcher.

The workload segment is ordered:

```text
deploy-kind or nvkind
  -> deploy-object-store
  -> deploy-registry
  -> push-image
  -> deploy-chart
  -> expose-port
  -> accelerator-daemon placement (absent on windows-cpu)
```

Before backend selection, the command projects the singular cluster operation from the admitted plan and
renders canonical config bytes. VM-backed lanes select Kind and preserve their provider-visible writable
durable target. The Direct Linux GPU lane selects nvkind, adds its GPU worker, and contains no VM/share/alias
fiction. The renderer carries only the semantic exposure intents of its lane. It keeps the accelerator
ingress intent only for Kind with a host-resident daemon placement, which the demo selects for every
Lima or WSL2 provider on a lane that runs a daemon (`acceleratorPlacementForContext`, which takes the lane's
substrate and answers no placement for `windows-cpu`):

| Lane | Driver | Runtime-exposed services |
|---|---|---|
| Apple Silicon (Lima), Windows GPU (WSL2) | Kind | registry, web, accelerator ingress, S3 store |
| Windows CPU (WSL2) | Kind | registry, web, S3 store |
| Linux CPU (Incus) | Kind | registry, web, S3 store |
| Linux GPU (Direct) | nvkind | registry, web, S3 store |

The Windows CPU lane starts no accelerator daemon and publishes no accelerator ingress: its chart renders the
accelerator Service as `ClusterIP` with no node port (see [accelerator placement](#accelerator-placement)).

The cluster action accepts neither a selected executable nor a cluster name. VM/container lanes open the
carried `core:deploy-vm` provider through `runtime://provider/demo-vm-readiness`; Direct opens its admitted
`core:deploy-vm` host reservation through `runtime://provider/demo-direct-readiness`, independently of its
preceding `core:build-image` action. Both then follow the same
reconcile → ownership carry → cordon → fresh readiness → runtime exposure → cluster-package registration
sequence. On Direct Linux GPU, fresh node readiness is followed by the Docker NVIDIA-runtime smoke, pinned
exact `nvidia` RuntimeClass observation, device-plugin reconciliation, DaemonSet readiness, and a positive
`nvidia.com/gpu` allocatable observation before runtime exposure and package registration. The later
accelerator Deployment selects that RuntimeClass and requests one `nvidia.com/gpu`; acceptance must observe
that request on a Running pod rather than infer GPU placement from a successful rollout alone.
The following `deploy-chart` node carries an exact stable chart declaration. It opens that acknowledged
cluster package, performs a nonce-bound fresh readiness probe, and sends canonical values to the
producer-owned Helm/Kubectl service. The chart owns the service ConfigMap, image identity, Deployment rollout,
release, and namespace as one transaction; no separate `kubectl apply` or compatibility chart mutator runs.
Helm is invoked with `--rollback-on-failure` and an explicit `--wait`; a successful command that writes a
warning to standard error is refused rather than silently classified as a settled chart. Helm 4 first-install
output must also carry the matching release name, deployed status, revision 1, and `Install complete`
description; a zero exit alone is not accepted.
Immediately before preparation, the child computes the exact image/binary measurements and narrowed role wire,
then relays the canonical activation-signing request. The root signs only an exact admitted-plan plus a
chart- or step-declared service/effect placement. The chart-owned web service and separately applied accelerator
daemon therefore use distinct plan-authored activation frames under the same policy. The child adopts each grant
into the immutable revision store, and the prepared workload retains only its exact lowercase digest basename.

The Deployment mounts the selected revision read-only from the shared durable root and mounts the separate
authority store at its fixed runtime coordinate. A dedicated service account has only pod `get`; the container
uses it to read its own real restart count, combines that with its downward-API pod UID, and then executes
`service run`. A missing/malformed revision, key, instance identity, role wire, measurement, or effect grant
refuses before the service program acquires a listener.

The web role's two listeners are acquired resources. Its backend binds the public and the accelerator-ingress sockets from the
decoded role's ports when the engine acquires them, and serves each application on the socket acquired under its resource name;
neither application binds a port of its own, so a port that is already in use refuses at acquisition, before the role is Ready.

Stable Kubernetes Service/NodePort targets remain cluster-internal. They are not copied into host publication.
After cluster readiness, Docker assigns a distinct host port to every relay listener while binding it to
`127.0.0.1`; hostbootstrap inspects the exact relay identity and passes those resolved endpoints to the
registry push, web probes, S3 store setup, accelerator ingress, and harness assertions. Duplicate services,
wildcard inspection, missing/additional mappings, wrong targets, identity replacement, digest mismatch, or
noncanonical input refuses. No operator chooses a port and no retry loop scans candidates.

The Apple/Windows host-resident daemon starts after the deployment child frame has exited, so it does not use
that child's invocation-local cluster package. It crosses the selected VM provider frame with the closed
read-only exposure request; the guest opens the durable exposure record, re-observes the exact relay identity
and complete mapping set in its Docker engine, and returns only the accelerator loopback port. A missing,
pending, replaced, or changed relay fails the host-daemon step before process launch.

The root coordinator installs its admitted activation signing service into the root Chain carrier before that
descent. The same carrier survives the child close, so the host daemon's post-handoff step can submit its exact
manifest and receive a signed activation grant without retaining a child service or moving the root signing
key. Exposure observation and activation signing are therefore separate fresh checks: one returns only a
loopback port, and the other returns only a signed grant.

The object-store step creates the S3 bucket before the registry.

### Accelerator placement

The demo chain for each substrate fixes where, and whether, an accelerator daemon runs:

| Substrate | Accelerator daemon |
|---|---|
| `linux-cpu` | in-cluster pod from the CPU project image, whose `clang++` builds the C++ worker |
| `linux-gpu` | in-cluster pod from the CUDA project image, requesting one `nvidia.com/gpu` |
| `apple-silicon`, `windows-gpu` | host-resident process, started by the `accelerator-daemon` post-handoff step after the private ingress is exposed |
| `windows-cpu` | none; the chain ends at `expose-port`, and `e2e-tabs` asserts that the accelerator path reports unavailable |

An in-cluster daemon mounts
the same revision and authority directories as the web workload, reads its own pod UID and exact daemon-container
restart count, and invokes `service run`. A host daemon instead measures the copied executable, installs its
verification key and revision beside durable state, and receives a fresh invocation nonce for that process.

### Running the chain

Run:

```text
hostbootstrap-demo project up
```

What `project up` reports per node depends on the layer:

| Layer | Result |
|---|---|
| Resource reconciliation in `HostBootstrap.Reconcile` | a typed `ChangeView`: created, repaired, adopted, or unchanged |
| A step action | a `StepObservation`: unchanged, changed, conflict, unsupported, or refused |
| A demo step body | an `IO ()` lifted by the demo's `changed` wrapper, so it always reports `StepChanged`; an already-converged resource is not distinguished from a newly created one |
| A host-tool `ensure` reconciler (`runEnsure`) | `IO ()`, with no typed report |

The prepared provider, cluster, chart, and alias adapters retain their own exact settlement results, so the
untyped demo body result never mints ownership or readiness evidence.

## Durable Data

The data path on the VM-backed lanes (Incus, Lima, WSL2) is:

```text
<project-root>/.data
  -> provider-specific share/mount
  -> provider guest /var/tmp/hostbootstrap-demo-data
  -> kind node /var/lib/hostbootstrap-demo-data
  -> pod /var/lib/hostbootstrap-demo-data/web
```

The data path on the Direct Linux GPU lane is:

```text
<project-root>/.data   (canonical absolute host path)
  -> nvkind node /var/lib/hostbootstrap-demo-data
  -> pod /var/lib/hostbootstrap-demo-data/web
```

`/var/tmp/hostbootstrap-demo-data` is a provider-guest Docker-visible projection, not the canonical
store. WSL2, Incus, and Lima use it after carrying the canonical host root into their guest. Direct
Linux instead binds the canonical absolute host `.data` path; the guest alias remains a
provider-local projection for VM-backed lanes only.

On Incus, child descent waits until the declared guest target is itself a writable `virtiofs`
mountpoint. A same-named writable directory in the guest filesystem is not accepted as share
readiness, so Docker cannot retain that underlying directory while the device mount arrives. The
share ownership transaction force-restarts a newly attached Incus VM before it binds the share,
then rechecks the instance identity and Running state. This is the activation boundary for the disk
device, not a readiness-loop workaround; an exact bound retry does not restart again.

Cluster teardown omits the configured data path from its removal set. The `durable-readback` harness case
declares `AssertAcrossRestart`: its `BeforeRestart` callback writes and reads the marker, the Harness engine
performs a settled reverse, rotates to a fresh protected invocation, rebinds the exact retained plan, and
forwards again, then its `AfterRestart` callback reads the same bytes. Project-owned assertion code receives
only the phase and has no lifecycle authority. Each phase reads the marker from the exact profile root
projected into its assertion frame: the canonical host root on Direct Linux, or that root's provider share
projection inside the VM guest. The run identity and selected provider determine that path. See
[durable state](../architecture/durable_state.md).

## Down and Destroy

```text
hostbootstrap-demo project down
hostbootstrap-demo project destroy
```

Each verb is a projection of the same validated plan: cluster cleanup runs only in an owning current
frame, and every other node runs the reverse effect its own step declared. The command authenticates chart
cleanup against the exact plan/frame/resource ownership record and runs it before cluster cleanup; provider,
share, alias, and service callbacks remain authorized by their exact projected local-work nodes. Cleanup
aggregates failures and retains unsettled work for an exact retry instead of treating a partial reverse as
terminal closure.

Down retains the provider's durable share, guest alias, and exact alias ownership row. Destroy can therefore
restart the guest and reach the same durable cluster store before releasing the alias and deleting the VM.
The host `.data` root and marker survive both verbs.

On the VM-backed Apple Silicon and Linux CPU lanes, `project down` returns the provider VM's CPU and memory
to the host. The Direct Linux GPU lane has no provider VM to stop: its `down` terminalizes the journal
reservation and reports physical host stop as `Unsupported`. On Windows it
first restores the journalled `.wslconfig` origin, including an absent origin, and then invokes the
global `wsl --shutdown`. That ordering makes the next cold boot read the restored configuration; the
shutdown stops every distro and releases the shared utility VM's memory balloon. The
[Windows and WSL2 acceptance phase](../../DEVELOPMENT_PLAN/phase-28-windows-and-wsl2-substrate.md)
records dated wall-release observations, recursive teardown and durable-readback gate evidence, and the
required terminal ownership audit; its status and remaining work describe current acceptance coverage.

The managed six-hour idle timeouts are a backstop only when a run is interrupted before teardown. In
that case an operator can run `wsl --shutdown` manually, after accounting for its disclosed effect on
every WSL distro. See [wsl2](../engineering/wsl2.md) § Wall release.

On a VM-backed lane, `destroy` deletes the provider VM and its disk. The canonical host durable root lives
outside that disk and is never in either verb's cluster-teardown removal set. Same-run reattachment/readback is a required
worked-demo acceptance assertion on every lane.

On Direct Linux GPU, the `deploy-kind` node declares no reverse of its own: `project down`, `project destroy`, and the
Harness reverse release the recorded exposure and the retained nvkind cluster through the authenticated reverse child's
core-managed reverse in the Direct container frame, and the demo's `main` passes every argument vector to
`runHostBootstrapCLI`. The Direct `direct-data-root` node precedes `deploy-kind` in that frame, so its reverse runs after the
cluster release and restores removability of a Harness run's root-created descendants in place; Production data
permissions are never normalized by this route. The canonical inventory of pre-parser entries
is [hostbootstrap_core_library § Entries before the parser](../architecture/hostbootstrap_core_library.md#entries-before-the-parser).

## Demo Harness

Initialize and run:

```text
hostbootstrap-demo test init
hostbootstrap-demo test run <case-id>
hostbootstrap-demo test run --gate worked-demo all
```

The whole matrix runs only under a phase gate the demo declares, and the command line names it: `worked-demo` is
the baseline gate, and `apple-silicon`, `nvidia-gpu` and `windows-wsl2` are the acceptance gates the lane
sections below name. Every gate carries the roster `pristine-bootstrap`, `web-build`, `e2e-tabs`,
`registry-persistence` and `durable-readback`, written out beside the declaration in `HostBootstrapDemo.Config`
and never read from the case registry, so a registry that gains, loses or reorders a case is refused before
anything is acquired until the roster is edited. The command prints the gate's roster, variants, prerequisites
and cost first. `test run <case-id>` and `test run --variant <variant-id> <case-id>` stay available for repair;
each prints a diagnostic line and never a full-run verdict.

The compiled case ids are `pristine-bootstrap`, `web-build`, `e2e-tabs`,
`registry-persistence`, and `durable-readback`. They are Haskell code, not dynamically defined by
`<project>.test.dhall`. The demo test file decodes into `TestConfig`
(`HostBootstrapDemo.Config` (`demo/src/HostBootstrapDemo/Config.hs`)), whose two fields are
`testResources`, the resource budget of the test stack, and `testVariants`, the declared message variants.

Case selection uses opaque compiled `CaseId`s and a validated total `TestMatrix`; `all` is only a parser
selector. `testVariants` declares the message variants (`test init` generates two, `hello-world` and
`hello-universe`), and `demoTestMatrix` projects every compiled case across them before the run acquires
anything. The command retains one exact Harness plan and
drives the common recursive forward and reverse interpreters. Four cases use `AssertOnce`.
`durable-readback` uses `AssertAcrossRestart`, so its before/after callbacks merge into one report row while
the engine alone owns settled teardown, protected generation rotation, exact snapshot rebind, and the second
forward.

The run's size follows from the selection and the declared variants:

- report rows = selected cases × variants;
- bring-ups = variants × 2 when `durable-readback` is selected (one forward per variant plus the
  engine-owned rotation, which runs only after its `BeforeRestart` phase passes), else variants × 1;
- terminal destroys = bring-ups.

`test run --gate <gate-id> all` under the generated two-variant test config therefore produces exactly ten rows, four
bring-ups, and four destroys. The pristine acceptances below run that unedited generated config, and their
counts assume it.

The command is admitted only at the rooted Harness entry. Its independent Harness authority cannot admit a
Production plan, and each owned run root is `.test_data/<runId>`.
Existing-config and production-cluster preconditions reduce collision risk; the long gate still belongs on
a disposable host because it creates real host infrastructure.

The case intentions are:

| Case id | Assertion scope |
|---|---|
| `pristine-bootstrap` | provider/bootstrap/build path |
| `web-build` | image check-code and web artifact path |
| `e2e-tabs` | SPA/API/accelerator behavior; one receipt line per journey, variant and engine, 24 per variant on `linux-cpu` |
| `registry-persistence` | registry data across registry-pod recreation |
| `durable-readback` | web POST → GET of the exact marker through the plan-owned `.test_data/<runId>` durable root across engine-owned same-run destroy/recreate |

Those case assertions do not replace the recursive end-state audit, receipt-bound ownership checks, or
native-substrate acceptance gates.

### Linux/CPU pristine acceptance

This is the baseline lane every other one is measured against, and it is the one the
[worked-demo phase](../../DEVELOPMENT_PLAN/phase-24-worked-demo.md) closes on. Run it only from a
disposable demo state with no `.build`, `.hostbootstrap`, generated `hostbootstrap-demo.dhall`, or
`.test_data`, on a host the substrate classifier calls `linux-cpu` — a Linux host with neither
`/proc/driver/nvidia/version` nor `/dev/nvidiactl` present and no `nvidia-smi -L` listing a GPU (the full
rule is under [Linux/NVIDIA pristine acceptance](#linuxnvidia-pristine-acceptance)). A workstation with a visible accelerator classifies
as `linux-gpu` and takes the Direct chain instead, so on one of those the `linux-cpu` gate host is a
guest VM of its own. That guest needs nested virtualization, because this lane creates a provider VM.

The phase's gate is the Production sequence followed by the complete matrix. From the repository root:

```text
poetry run hostbootstrap run --project-root demo project init
poetry run hostbootstrap run --project-root demo project up
poetry run hostbootstrap run --project-root demo project down
poetry run hostbootstrap run --project-root demo project destroy
rm demo/.build/hostbootstrap-demo.dhall
poetry run hostbootstrap run --project-root demo test init
poetry run hostbootstrap run --project-root demo test run --gate worked-demo all
```

Two refusals in that sequence are the design working rather than faults to route around. `project up`
without a preceding `project init` refuses, because it has no sibling config to admit. And the harness
refuses every case with `a production config already exists … refusing to overwrite it` while the
generated Production config is still on disk — that file is the operator's, written by `project init`
and not removed by `project destroy`, which tears down state rather than the operator's configuration.
Removing it is the pristine precondition this section already states, and it is why the `rm` above sits
between the two halves.

This lane takes the Incus VM path. `project up` provisions the guest at the declared budget, attaches
the durable share, builds the project binary host-native *inside* the guest, pulls the published CPU
base and builds the derived image there, then descends into that image for the cluster, registry,
workload, and web service. Budget hours rather than minutes for a cold host: the guest's own GHC and
dependency closure are built from nothing before the image build begins. Under the generated two-variant
test config the matrix then performs four pristine generations, one per fresh guest. Success is exactly
`10/10 passed`.

After success, audit the end state: no provider VM remains, no kind cluster and no
hostbootstrap-named container survive, `.build/hostbootstrap-demo.dhall` is gone while the
operator-owned `.build/hostbootstrap-demo.test.dhall` remains, and `.test_data` exists and is empty. The
dated host, versions, run IDs, durations, and image digests belong in
[the worked-demo phase](../../DEVELOPMENT_PLAN/phase-24-worked-demo.md).

### Apple Silicon pristine acceptance

Run the standalone Apple acceptance from a disposable demo state with no `.build`, `.hostbootstrap`, generated
`hostbootstrap-demo.dhall`, `.test_data`, or Lima instance. Preserve tracked sources and any unrelated ambient
Colima profile. From the repository root:

```text
poetry run hostbootstrap run --project-root demo test init
poetry run hostbootstrap run --project-root demo test run --gate apple-silicon all
```

For a combined worked-demo and Apple run, begin the whole run pristine and use the Production-to-Harness
sequence above. After Production destroy and its terminal audit, preserve the installed binary and identities,
terminal ownership records, and Production `.data`; remove only the verified generated Production sibling
config before test init. The same complete Apple matrix supplies the worked-demo phase's universal floor and
the Apple phase's matrix leg against unchanged inputs. Validate the worked-demo phase first, then record the
shared run under the Apple phase's own evidence scope and complete its separate Colima leg below.

Before starting the matrix, verify that free storage on the canonical host root's filesystem satisfies
`testResources.storage` in the generated test config. The metal-host budget preflight raises a safety refusal
before anything is acquired: each variant reports `REFUSED`, no reverse runs, no guest is entered or started,
and the run's lease and Harness mode close. Any other forward failure before creating the provider still runs
the reverse, where reachability reports the absent frame as a failure and leaves its children outstanding
without starting a default guest or attempting guest cleanup. Preserve the protected store whenever a report
says a close did not complete. Harness recovery runs at the next selected `test run`; `project destroy` is a
Production command.

Under the generated two-variant test config, the complete matrix performs four fresh Lima bring-ups and
four terminal destroys. Allow at least two hours
for the matrix, plus the initial cold host-native build; the acceptance phase records measured durations.
Every bring-up installs/builds inside a pristine guest, pulls the published base, and
runs the image's `check-code`/export verification before workloads start. Success is exactly `10/10 passed`.

After success, verify both run leases encode `closed`; no project mode, generated-config, or data-root record
remains; `.build/hostbootstrap-demo.dhall` is gone while `.build/hostbootstrap-demo.test.dhall` remains;
`.test_data` exists and is empty; no accelerator daemon is live; and `limactl list` reports no demo instance.
The shared Docker context and any pre-existing Colima `default` profile are ambient state and must remain
unchanged. In a combined run, compare the full retained Production `.data` tree with its post-Production
audit fingerprint as well.

After the worked-demo phase validates, complete the Apple phase's focused native direct-Colima leg from `core/`:

```text
HOSTBOOTSTRAP_COLIMA_LIVE=1 cabal test hostbootstrap-core-test --test-options='--pattern Colima' --test-show-details=direct
```

The opted-in lane must acquire its exact native profile, refuse the conflicting plan, and clean up its owned
profile, context, and data while preserving ambient state. A no-request `Unsupported` result does not satisfy
this live leg. The dated host, versions, run IDs, durations, image digests, both gate legs, and audits belong in
[Apple Silicon substrate acceptance](../../DEVELOPMENT_PLAN/phase-26-apple-silicon-substrate.md).

### Linux/NVIDIA pristine acceptance

Run the NVIDIA acceptance only from a disposable demo state with no `.build`, `.hostbootstrap`, generated
`hostbootstrap-demo.dhall`, or `.test_data`. Preserve tracked sources and any unrelated ambient Docker or
Incus workload. The substrate classifier (`hasNvidiaGpu` in `HostBootstrap.Substrate`, mirrored by the
Python bootstrapper, which states the result to the binary) classifies a Linux host as `linux-gpu` when
`/proc/driver/nvidia/version` or `/dev/nvidiactl` exists, or, failing both, when `nvidia-smi -L` succeeds
and lists a GPU. A host where all three checks fail classifies as `linux-cpu` and runs a different lane.
From the repository root:

```text
poetry run hostbootstrap run --project-root demo test init
poetry run hostbootstrap run --project-root demo test run --gate nvidia-gpu all
```

This lane takes the Direct host-provider path, so the four bring-ups of the generated two-variant test
config create no VM: each builds the project
image, descends into it, and creates an nvkind cluster in a frame the metal host cannot see directly. Allow
about an hour for the matrix, plus the initial cold host-native build. Every bring-up pulls the published
CUDA base, runs the image's `check-code`/export verification, and reconciles the pinned NVIDIA device plugin
before the accelerator workload is released. Success is exactly `10/10 passed`.

Accelerator placement must be **observed, not inferred**: confirm a Running accelerator pod selecting
RuntimeClass `nvidia` with request and limit `nvidia.com/gpu: 1` on a worker advertising positive allocatable
GPU. A successful rollout alone does not establish the device request.

After success, verify both run leases encode `closed` and both profiles `available`; no project mode,
generated-config, or data-root record remains; `.build/hostbootstrap-demo.dhall` is gone while
`.build/hostbootstrap-demo.test.dhall` remains; `.test_data` exists and is empty; no hostbootstrap-named
container survives; and `incus list` reports no instance. Any unrelated ambient container or GPU process is
ambient state and must remain untouched, so the audit is "no container of this run" rather than "no
container".

Before leaving the machine, also record the complete host static gate on it. A Linux/NVIDIA host is an
x86_64 Linux gate host, and the NVIDIA phase runs the host static gate on the gate hosts its own machine
produces, so the x86_64 Linux gate-host run is recorded on this machine rather than by convening a second
one. The dated host, versions, run IDs, duration, image digests, audit, and the gate-host row belong in
[NVIDIA GPU substrate acceptance](../../DEVELOPMENT_PLAN/phase-27-nvidia-gpu-substrate.md).

### Windows pristine acceptance

Run the Windows acceptance only from a disposable demo state with no `.build`, `.hostbootstrap`, generated
`hostbootstrap-demo.dhall`, `.test_data`, or installed `hostbootstrap-demo-vm` distribution. Record the
`.wslconfig` origin's bytes first; the wall audit at the end compares against them, and an absent origin is
itself a valid origin to restore. From the repository root:

```text
poetry run hostbootstrap run --project-root demo test init
poetry run hostbootstrap run --project-root demo test run --gate windows-wsl2 all
```

Launch the second command through [durable Windows runs](../engineering/durable_windows_runs.md) rather
than directly, because the matrix outlives any agent-driven shell. Under the generated two-variant test
config, the complete matrix performs four fresh
WSL2 guest installations and four terminal destroys, taking the per-user global wall at four successive
fences. Each bring-up warns before applying the wall ceiling, because doing so runs a global cross-distro
`wsl --shutdown`. Allow at least three hours on a four-core-class host, plus the initial cold host-native
build. Success is exactly `10/10 passed`.

After success, verify both run leases encode `closed` and both profiles `available`; no project mode,
generated-config, or data-root record remains; `.build/hostbootstrap-demo.dhall` is gone while
`.build/hostbootstrap-demo.test.dhall` remains; `.test_data` exists and is empty; `wsl -l -v` reports no
installed distribution; no accelerator daemon is live; and `.wslconfig` holds its exact origin bytes with
no active wall record. An idle utility VM left by post-run observation is settled with `wsl --shutdown`,
which is safe once no distribution remains. The dated host, versions, run IDs, duration, image digests, and
audit belong in
[Windows and WSL2 substrate acceptance](../../DEVELOPMENT_PLAN/phase-28-windows-and-wsl2-substrate.md).

## Safe Operating Guidance

- Do not run the long harness on a machine carrying production demo state.
- Treat every runtime-resolved web, registry, S3 store, and accelerator endpoint as a development-only listener.
  The relay binds only `127.0.0.1`; do not publish it on a wildcard address, persist its selected port in
  Dhall, or construct a localhost URL independently. The registry is still anonymous HTTP, and the store uses
  fixed source credentials rendered into a Kubernetes Secret.
- Treat a wrong or occupied durable alias as a conflict; do not delete it by pathname alone.
- Do not point a derived build at a locally rebuilt base. Pull the published tag; the host-native lane
  requires its repository digest and refuses an image with no registry digest.
- On Windows, follow [durable Windows runs](../engineering/durable_windows_runs.md) for the long gate.
- Follow explicit recovery guidance when a command emits it. A core reconcile `Failure` carries a
  `RecoveryDisposition` (reprobe before retry, retry the same operation key after fencing, operator
  resolution required, or do not retry); a failure raised from a demo step body or a host-tool `ensure`
  reconciler carries only its message. Do not manually unregister/delete a provider unless you have
  separately established ownership.

## Validation

Each lane's acceptance is a declared phase gate; whether it has passed, on which host, and with which run
IDs and digests is recorded in the phase file and summarized in
[the development-plan index](../../DEVELOPMENT_PLAN/README.md), not here.

| Lane | Owning phase |
|---|---|
| Linux CPU pristine acceptance | [the worked demo](../../DEVELOPMENT_PLAN/phase-24-worked-demo.md) |
| Apple Silicon pristine acceptance and the direct-Colima leg | [Apple Silicon substrate](../../DEVELOPMENT_PLAN/phase-26-apple-silicon-substrate.md) |
| Linux/NVIDIA pristine acceptance | [NVIDIA GPU substrate](../../DEVELOPMENT_PLAN/phase-27-nvidia-gpu-substrate.md) |
| Windows pristine acceptance | [Windows and WSL2 substrate](../../DEVELOPMENT_PLAN/phase-28-windows-and-wsl2-substrate.md) |
| Host static gate on each gate host | the acceptance phase of the machine that produces it: [Apple Silicon substrate](../../DEVELOPMENT_PLAN/phase-26-apple-silicon-substrate.md) for macOS and arm64 Linux, [NVIDIA GPU substrate](../../DEVELOPMENT_PLAN/phase-27-nvidia-gpu-substrate.md) for x86_64 Linux, and [Windows and WSL2 substrate](../../DEVELOPMENT_PLAN/phase-28-windows-and-wsl2-substrate.md) for Windows |

## Related

- [harness workflow](../architecture/harness_workflow.md) — exact Harness plan, profile, and run-root ownership.
- [lifecycle state model](../architecture/lifecycle_state_model.md) — typed transition and ownership
  contract.
- [cluster lifecycle](../engineering/cluster_lifecycle.md) — current kind/nvkind operations.
- [accelerator daemon](../engineering/accelerator_daemon.md) — service placement and substrate live gates.
