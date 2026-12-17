# Demo Development Plan Overview

**Status**: Authoritative source
**Supersedes**: N/A
**Referenced by**: [README.md](README.md), [development_plan_standards.md](development_plan_standards.md),
[system-components.md](system-components.md)

> **Purpose**: Explain what each of the demo's phases is responsible for and why it sits where it does, without
> duplicating status.

## Status authority

The [README phase table](README.md) is the sole status source of truth. This document contains no status
roll-up and no test count. Dated evidence belongs to the phase whose gate produced it, and the planning rules
that decide what a phase may claim live in [development_plan_standards.md](development_plan_standards.md).

## What the demo is

`hostbootstrap-demo` is the worked consumer of `hostbootstrap-core`. It is one executable that calls
`runHostBootstrapCLI` with the demo's project spec and adds no command to the fixed surface, plus a test suite
named `hostbootstrap-demo-test`. Its application is a small web service with a single-page front end, a chart
that deploys it into a Kind cluster, a derived container image, and a set of browser journeys. Beside that
application it carries what a consumer owes the common release: governed documents, a development plan and a
profile that the common checker reads at the demo's own root.

## The phases

- [Local governance](phase-0-local-governance.md) is the first phase because everything after it is judged by
  rules this tree states. It delivers the entry documents, the documents, this plan and the profile, and the
  controls that show each verdict belongs to the root that carries the broken input. The checker needs no
  application, and the controls run inside the demo suite, which builds the package.
- [Package and source gate](phase-1-package-and-source-gate.md) holds the application's package, its two roots
  and its sources to the common quality floor. It depends on the first phase because the plan standard it is
  judged by is the one the first phase delivers.
- [Cluster, service and journeys](phase-2-cluster-service-and-journeys.md) runs the service in its cluster and
  holds its public behavior to independent observations. It depends on the second phase because a journey is only
  worth observing on a source that already passes the common checks.

## Dependency flow

```text
Local governance -> Package and source gate -> Cluster, service and journeys
```

Each phase depends only on the one before it, and no phase waits on a later one. The checkout around the demo
has a plan of its own. This one validates alone, and a change to the checkout's plan does not move this plan's
verdict.
