# hostbootstrap-demo

**Status**: Governed orientation document
**Supersedes**: N/A
**Canonical homes**: [documents/README.md](documents/README.md), [DEVELOPMENT_PLAN/README.md](DEVELOPMENT_PLAN/README.md), [AGENTS.md](AGENTS.md)

> **Purpose**: Orient a reader to the worked consumer of `hostbootstrap-core`: what it is, how its directory is
> laid out, and how its documents and plan are checked on their own.

## What it is

`hostbootstrap-demo` is the worked consumer of `hostbootstrap-core`. It is one Cabal package with one executable,
which calls `runHostBootstrapCLI` and adds no command to the core's fixed surface of `project`, `test`, `service`,
`context` and `check-code`, and one test suite, `hostbootstrap-demo-test`. The application is a small web service
with a single-page front end. A chart deploys it into a Kind cluster, a derived image carries it, and Playwright
specs drive it from a browser.

The demo is also the reference adopter of the common quality release. Its documents, its development plan and its
profile live in this directory, and the common documentation checker validates them from here, with no demo binary,
no service and no build.

## Layout

| Path | Holds |
|---|---|
| `app/`, `src/` | The executable entry and the modules the executable and the suite both compile. |
| `test/` | The suite `hostbootstrap-demo-test`, its fixtures and the compile-fail examples. |
| `web/` | The PureScript front end. |
| `chart/` | The Helm chart for the web service. |
| `docker/` | The derived image and the WSL2 daemon settings. |
| `kind.yaml`, `nvkind-in-cluster.yaml` | Reference copies of the Kind and nvkind cluster configurations. |
| `playwright/` | The browser specs. |
| `documents/` | The governed documentation. Start at [documents/README.md](documents/README.md). |
| `DEVELOPMENT_PLAN/` | The demo's development plan and its sole status table. Start at [DEVELOPMENT_PLAN/README.md](DEVELOPMENT_PLAN/README.md). |
| `quality/profile.yaml` | The profile that the common documentation release reads at this root. |

## Checking

The governed tree is checked from the outer checkout's `quality/` directory, which holds the foundation's quality
workspace and is handed this directory as the root. From here that directory is `../quality`:

```text
cd ../quality && cabal run hostbootstrap-quality -- docs --root <absolute path of this directory>
```

The package and the controls that hold the checker's verdict run from this directory:

```text
cabal test hostbootstrap-demo-test
```

[AGENTS.md](AGENTS.md) states the rules a coding agent follows here. The live gate that builds the cluster and runs
the matrix is described in [the operations page](documents/operations/demo_operations.md).
