# Demo Development Plan

**Status**: Governed orientation document
**Supersedes**: N/A
**Canonical homes**: [development_plan_standards.md](development_plan_standards.md), [00-overview.md](00-overview.md),
[system-components.md](system-components.md), [rationale.md](rationale.md)

> **Purpose**: Name the demo's phases in execution order and carry the single status table for them.

## How to read this plan

The plan is a **build recipe** for what the demo owns beside its application: its governed documents, its
package and source gate, and the service it runs in a cluster. The numbers are the order of construction, so at
phase *n* only the artifacts of phases up to *n* exist, and nothing later contradicts or reverses anything
earlier. Following the numbers in order and validating each phase as you go is the supported way to read it.

`linux-cpu` is the baseline substrate. The first phase needs no substrate at all: the common documentation
release validates this tree from the demo's root with no binary, no service and no build. The later phases need
the demo's application and, for the last, a host that can run the whole matrix.

[development_plan_standards.md](development_plan_standards.md) adopts the common planning rules and states the
three contracts that belong to the demo alone. [rationale.md](rationale.md) explains why the demo carries a plan
of its own.

## Current Phase Status

This table is the **sole status source of truth**. Each phase file's own `**Status**` must match its row here,
and the entry documents at the demo root summarize it without restating it.

| # | Phase | Status | Substrate | Open |
|---|-------|--------|-----------|------|
| 0 | [Local governance](phase-0-local-governance.md) | Done | — | — |
| 1 | [Package and source gate](phase-1-package-and-source-gate.md) | Planned | linux-cpu | — |
| 2 | [Cluster, service and journeys](phase-2-cluster-service-and-journeys.md) | Planned | linux-cpu | — |

## The current frontier

Start with the lowest open phase in the table. Inside a phase, the Active sprints come before the Planned ones,
and a sprint closes by recording what actually ran in its own validation. A phase closes by running its own
declared gate, and a Done phase whose gate names several legs records a row that names every one of them.

The governance phase's checker reads authored documents and nothing else, so it needs no application, and the
suite leg that holds the same verdict builds the package first. The package and source gate and the service phase
read the application, so each closes on its own gate.

[The deletion ledger](legacy_tracking_for_deletion.md) lists any code still standing that the architecture does
not want. It schedules nothing, and an empty table is the healthy end state.

## Contents

- [development_plan_standards.md](development_plan_standards.md): the adopted planning rules and the demo-specific
  contracts.
- [00-overview.md](00-overview.md): what each phase is responsible for and why it sits where it does.
- [system-components.md](system-components.md): the inventory of what the demo contains and the phase that owns
  each part.
- [rationale.md](rationale.md): why the demo carries its own governance and the shapes it avoids.
