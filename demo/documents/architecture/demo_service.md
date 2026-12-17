# Demo Service Architecture

**Status**: Authoritative source
**Supersedes**: N/A
**Referenced by**: [documents index](../README.md), [demo quality](../engineering/demo_quality.md), [demo operations](../operations/demo_operations.md)

> **Purpose**: Describe what the demo contains, how its extension streams connect it to `hostbootstrap-core`, which
> routes its web service serves and which state survives a restart.

## TL;DR

- `hostbootstrap-demo` is one executable that calls `runHostBootstrapCLI` with the demo's project spec. It adds no
  command: the surface is the core's fixed tree of `project`, `test`, `service`, `context` and `check-code`.
- The demo reaches the core only through the extension streams it threads into that spec: an ordered chain of steps,
  a typed service registry, a test suite, schema artifacts, the common quality selection and a `check-code`
  extension.
- The service is a `wai` application served by `warp`. Its public routes are `/api/budget`, `/api/accelerator/add`,
  `/api/durable/marker`, `/app.js` and the single-page shell at `/`. The accelerator daemon dials a separate private
  listener, never the public one.
- The durable marker and the registry's data survive a restart. The budget view, the served message and the
  application bundle are rebuilt from configuration and source.

## Components

| Component | Location | Role |
|---|---|---|
| Executable | `app/Main.hs` | Detects the host substrate once, builds the project spec and hands it to `runHostBootstrapCLI "hostbootstrap-demo"`. |
| Extension streams | `src/HostBootstrapDemo/Commands.hs` | The chain, the service registry, the test suite, the schema artifacts and the code-check extension. |
| Configuration | `src/HostBootstrapDemo/Config.hs` | The project config records and the builders that initialize and assemble them, including the test matrix. |
| Cluster configuration | `src/HostBootstrapDemo/ClusterConfig.hs` | Pure, canonical Kind and nvkind cluster configuration. |
| Image build | `src/HostBootstrapDemo/Container.hs` | The argument builders for the project image build. |
| Web service | `src/HostBootstrapDemo/Web/Api.hs`, `src/HostBootstrapDemo/Web/Server.hs`, `src/HostBootstrapDemo/Web/Bridge.hs` | The API types, the `wai` application and the PureScript bridge generator. |
| Accelerator | `src/HostBootstrapDemo/Accelerator.hs`, `src/HostBootstrapDemo/Accelerator/Daemon.hs`, `src/HostBootstrapDemo/Accelerator/Protocol.hs` | The worker sources, the daemon runtime and the CBOR wire protocol. |
| Front end | `web/src/Main.purs`, `web/src/index.js`, `web/spago.yaml` | A Halogen single-page application bundled by `esbuild`. |
| Deployment | `chart/`, `docker/Dockerfile`, `kind.yaml`, `nvkind-in-cluster.yaml` | The chart, the derived image and the reference cluster configurations. |
| Journeys | `playwright/`, `src/HostBootstrapDemo/Journeys.hs` | The browser and request specs run against the deployed service, and the roster they are closed against. |

## Extension Streams

The command surface is fixed, so the demo changes behavior only through values the executable threads into
`projectSpec` and the builders around it.

| Stream | Entries | Defined in | What it supplies |
|---|---|---|---|
| Steps | `demoChainFor`, `demoForwardChildPlan` | `src/HostBootstrapDemo/Commands.hs` | The lift chain `project up` interprets recursively, chosen from the root's substrate. A nested frame recovers the shape the root chose, and `demoForwardChildPlan` projects the next child's plan. |
| Services | `demoServices` | `src/HostBootstrapDemo/Commands.hs` | Each leaf-context role bound to its typed field projection, wire codec and handler. |
| Test suite | `demoTestSuite` | `src/HostBootstrapDemo/Commands.hs` | Assertions over the live stack that the command boundary creates and destroys. The suite owns no lifecycle path. |
| Schema artifacts | `demoArtifacts` | `src/HostBootstrapDemo/Commands.hs` | What `context render` and `context schema` receive in addition to the core's own. |
| Configuration | `demoTestInit`, `demoAssemble`, `testConfigCodec` | `src/HostBootstrapDemo/Config.hs` | The one place defaults live, and the codec of the test config. |
| Quality | `demoCommonQuality`, `demoCheckCode` | `app/Main.hs`, `src/HostBootstrapDemo/Quality.hs` | The common release `0.1.0.0` over the source roots `app`, `src`, `test`, `web/src` and `playwright/tests`, and the project's addition to `check-code`. |

## Public Routes

The public application answers on the configured service port, which the chart publishes as a NodePort. Every
other path answers `404` with `not found`.

| Route | Behavior |
|---|---|
| `/api/budget` | The budget view as JSON: the served message, the demo's 6 cpu, 10 GiB memory and 80 GiB storage budget, the web pod's footprint and whether the pods fit. It mirrors the fit verdict and does not decide admission. |
| `/api/accelerator/add` | Adds two `Float` values on the connected accelerator daemon. A malformed request answers `400`. Every failure of the daemon path answers `503`: no daemon, a busy daemon, a transport error, a failure the daemon reports, an undecodable or mis-correlated reply and a timeout. The web service never computes the sum itself. |
| `/api/durable/marker` | `POST` writes the fixed marker token to the one file the engine's durable root names and answers it. `GET` reads it back, and answers `404` before the first write. Any other method answers `405` with `Allow: GET, POST`. |
| `/app.js` | The bundled single-page application, served from `web/public/app.js`. |
| `/` | The HTML shell that loads that bundle. |

Every response carries `x-routed-deployment`, the lowercase SHA-256 digest of the serving binary. The service also
writes one JSON line per request to its standard output, naming the route template, the status, the host, the user
agent, the case token the caller sent in `x-routed-token` (empty when none) and that digest, and it writes the route
templates it serves, `demoServedRoutes`, to `routes.txt` beside the marker before it reports ready. These three
records are what the test supervisor reconciles each journey against; it never trusts the exit of the browser run
alone.

## The Accelerator

The accelerator is a private channel from a worker to the web pod. The web pod runs a second listener in the same
process, a different `wai` application on a different port from the public one, so the public NodePort can never
upgrade a request into the trusted channel. It accepts one WebSocket path, `/api/accelerator/daemon`, rejects a
request that carries a browser `Origin` header and rejects every other path. Frames are CBOR maps with text keys
and text or double values.

The worker is generated from source the demo owns and is addressed by the hash of that source. Four lanes exist:
a Swift and Metal worker on `apple-metal`, a C++ worker on `linux-cpu`, and a CUDA worker on `linux-gpu` and on
`windows-gpu`. A `windows-cpu` host has no worker lane, and its add route reports the daemon unavailable. The
daemon loop owns reconnection, timeouts, shutdown and worker supervision, and expresses its transport as a value so
the protocol path is testable without opening a socket.

## Cluster And Image

The chart installs one web deployment that replaces its pod on a rollout instead of running two together, because
each pod keeps its own accelerator hub. A NodePort service publishes the public port, and a second service carries
the accelerator ingress with a type that follows where the daemon runs. A configuration map holds the service
config, and a service account may read pods. The durable path inside the Kind node is
`/var/lib/hostbootstrap-demo-data`, which the reference cluster configurations mount from
`/var/tmp/hostbootstrap-demo-data` on the node's host. The Linux GPU lane applies `nvkind-in-cluster.yaml` instead
of `kind.yaml`, which adds a worker labeled for one NVIDIA GPU.

The derived image starts from the published base, runs the authenticated `check-code` gate, compiles the project
warning-clean, builds the web bundle with `spago` and `esbuild` from the PureScript the bridge generated before the
build, and materializes the runtime binary. It is built by the demo's own build step and not by a bare
`docker build`, which lacks the named context and the secrets the Dockerfile requires and fails by design.

## State That Survives A Restart

- The durable marker lives in the plan-owned durable root. The `durable-readback` case writes it through the web
  `POST`, lets the engine reverse the stack and bring it up again within the same run, and reads the exact token
  back.
- The registry's images live in the in-cluster object store, so the `registry-persistence` case finds a pushed image
  after the registry pod is recreated.
- The served message follows the configured test variant, `hello-world` or `hello-universe`, and is read from
  configuration on every start, so it is not state.

## Validation

Each claim above is held by an observation made from outside the code that states it.

- The routes are observed through the application itself. `WebServerSpec` asserts the marker's `404` before a
  write, its `405` for a method it refuses, the `503` of an accelerator add with no daemon, and that the daemon
  ingress rejects a browser `Origin` and any other path and registers no peer. The Playwright specs under
  `playwright/tests` fetch `/api/budget`, render the four tabs and assert the fit verdict, the configured message
  and either the real worker's sum or, on a host with no worker lane, the unavailable report, and a request client
  holds the marker, method-refusal and unknown-route behavior. `JourneySpec` enumerates that roster apart from the
  specs, holds it against the real service over a socket, runs the supervisor against that service with every cluster
  command scripted, and holds the specs against the listings the runner recorded. A live run closes into one receipt per journey, variant
  and engine only when the runner's report and the service's own request journal agree.
- The reference cluster configurations are held equal to the bytes the renderer produces: the `ClusterConfigSpec`
  case "the checked-in topology templates agree with the rendered bytes" reads `kind.yaml` and
  `nvkind-in-cluster.yaml` and compares them.
- The accelerator protocol is observed through round trips: `AcceleratorRuntimeSpec` encodes and decodes request,
  result and failure messages and refuses a mismatched response identity.
- The state that survives a restart is observed live, by the cases `registry-persistence` and `durable-readback`
  that [the operations page](../operations/demo_operations.md) runs.
- This page's own governance is observed by the demo suite's group "demo governance": it checks the tree that holds
  this page at the demo root, and a case removes this section to show the local rule refuses a page without it.
