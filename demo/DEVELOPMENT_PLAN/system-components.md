# Demo System Components

**Status**: Authoritative source
**Supersedes**: N/A
**Referenced by**: [README.md](README.md), [00-overview.md](00-overview.md),
[development_plan_standards.md](development_plan_standards.md)

> **Purpose**: Inventory what the demo contains, where each part lives and which phase owns it.

Paths are relative to the demo root, which is the directory that holds `hostbootstrap-demo.cabal`. A part
named here exists today, and a part no phase owns does not belong in the inventory. Behavior is described in
[the service contract](../documents/architecture/demo_service.md) and the gates in
[the quality contract](../documents/engineering/demo_quality.md); this file only locates and assigns.

## Governed tree

| Part | Location | Owner |
|---|---|---|
| Entry documents | `README.md`, `AGENTS.md`, `CLAUDE.md` | [Local governance](phase-0-local-governance.md) |
| Documents | `documents/` with the `architecture`, `engineering` and `operations` categories | [Local governance](phase-0-local-governance.md) |
| Development plan | `DEVELOPMENT_PLAN/` | [Local governance](phase-0-local-governance.md) |
| Profile | `quality/profile.yaml` | [Local governance](phase-0-local-governance.md) |
| Governance controls | `test/GovernanceSpec.hs`, `test/NestedLayout.hs` | [Local governance](phase-0-local-governance.md) |

## Package and source

| Part | Location | Owner |
|---|---|---|
| Package description | `hostbootstrap-demo.cabal`, with the warning policy in its `common warnings` stanza | [Package and source gate](phase-1-package-and-source-gate.md) |
| Build configuration | `cabal.project`, which selects the sibling foundation packages, and `hie.yaml` | [Package and source gate](phase-1-package-and-source-gate.md) |
| Executable entry | `app/Main.hs`, which calls `runHostBootstrapCLI` | [Package and source gate](phase-1-package-and-source-gate.md) |
| Configuration records | `src/HostBootstrapDemo/Config.hs` | [Package and source gate](phase-1-package-and-source-gate.md) |
| Front end | `web/spago.yaml`, `web/src/Main.purs`, `web/src/index.js` | [Package and source gate](phase-1-package-and-source-gate.md) |
| Suite entry and shared fixtures | `test/Spec.hs`, `test/RootSelection.hs`, `test/SourceGuard.hs`, `test/PackageSpec.hs`, `test/RootSelectionSpec.hs`, `test/QualityRouteSpec.hs` | [Package and source gate](phase-1-package-and-source-gate.md) |
| Quality route | `src/HostBootstrapDemo/Quality.hs` and the two rosters `quality/scopes/demo-components.txt` and `quality/scopes/demo-readability.txt` | [Package and source gate](phase-1-package-and-source-gate.md) |
| Compile-fail fixtures | `test/compile-fail/` | [Package and source gate](phase-1-package-and-source-gate.md) |

## Service and cluster

| Part | Location | Owner |
|---|---|---|
| Project extension streams | `src/HostBootstrapDemo/Commands.hs` | [Cluster, service and journeys](phase-2-cluster-service-and-journeys.md) |
| Cluster configuration | `src/HostBootstrapDemo/ClusterConfig.hs`, `kind.yaml`, `nvkind-in-cluster.yaml` | [Cluster, service and journeys](phase-2-cluster-service-and-journeys.md) |
| Image build arguments | `src/HostBootstrapDemo/Container.hs`, `docker/Dockerfile`, `docker/wsl2-daemon.json` | [Cluster, service and journeys](phase-2-cluster-service-and-journeys.md) |
| Web service | `src/HostBootstrapDemo/Web/Api.hs`, `src/HostBootstrapDemo/Web/Server.hs`, `src/HostBootstrapDemo/Web/Bridge.hs` | [Cluster, service and journeys](phase-2-cluster-service-and-journeys.md) |
| Accelerator | `src/HostBootstrapDemo/Accelerator.hs`, `src/HostBootstrapDemo/Accelerator/Daemon.hs`, `src/HostBootstrapDemo/Accelerator/Protocol.hs` | [Cluster, service and journeys](phase-2-cluster-service-and-journeys.md) |
| Chart | `chart/Chart.yaml`, `chart/values.yaml` and the `configmap`, `deployment`, `runtime-rbac` and `service` templates | [Cluster, service and journeys](phase-2-cluster-service-and-journeys.md) |
| Browser journeys | `playwright/package.json`, `playwright/playwright.config.ts`, `playwright/routed.ts`, `playwright/tests/browser.spec.ts`, `playwright/tests/request.spec.ts` | [Cluster, service and journeys](phase-2-cluster-service-and-journeys.md) |
| Journey roster and evidence | `src/HostBootstrapDemo/Journeys.hs`, the recorded listings and their capture under `test/golden/journeys/`, and the reviewed mutants in `test/mutations/mutations.tsv` | [Cluster, service and journeys](phase-2-cluster-service-and-journeys.md) |
| Suites of the service | `test/AcceleratorSpec.hs`, `test/AcceleratorRuntimeSpec.hs`, `test/ClusterConfigSpec.hs`, `test/CommandsSpec.hs`, `test/ConfigSpec.hs`, `test/JourneySpec.hs`, `test/WebServerSpec.hs` | [Cluster, service and journeys](phase-2-cluster-service-and-journeys.md) |
