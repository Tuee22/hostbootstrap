# Phase 2 — Cluster, service and journeys

**Status**: Planned
**Depends on**: Phase 1
**Substrates**: linux-cpu
**Gate**: From the foundation checkout run `poetry run hostbootstrap run --project-root demo test init`, then
`poetry run hostbootstrap run --project-root demo test run --gate worked-demo all` on a `linux-cpu` host. The complete matrix reports
every selected case under every declared message variant, and the run leaves no run-owned resource behind.
**Gate kind**: deferred

> **Purpose**: Run the demo's service in its cluster and hold its public behavior to independent observations on
> the baseline substrate.

## Phase Objective

The demo's web service runs in a Kind cluster that the fixed `project up` command builds, behind a chart that
publishes the public application on a NodePort and keeps the accelerator ingress a private listener of the same
pod. Its public behavior is the budget view, the config-driven message, the durable marker and the accelerator add, and the
single-page application renders the Overview, Budget, Status and Accelerator tabs from those routes. This phase
holds that behavior to observations made from outside the service: a browser journey for each tab, an HTTP
assertion for each route, the registry's data across the recreation of its pod, and the marker read back through
a destroy and a second bring-up.

The complete matrix is every compiled case under every declared message variant. The generated test
configuration declares two variants, so the five compiled cases report ten rows. The phase closes through the
public bootstrapper on a disposable host. A non-baseline substrate is confirmed by the foundation's own
acceptance phases and not by this plan.

## Sprints

### Sprint 2.1: Rendered journeys and public assertions [Planned]

**Status**: Planned
**Substrates**: linux-cpu
**Contracts checked**: [demo service](../documents/architecture/demo_service.md), [demo operations](../documents/operations/demo_operations.md)

#### Objective

Register the rendered tabs, both message variants, the accelerator's success and refusal, and the marker route as
independently enumerated browser and HTTP assertions.

#### Deliverables

- A browser roster enumerated apart from the run that executes it, with an observable page assertion for each tab
  and for each configured message.
- HTTP assertions for the marker when it is absent, after a write, and under a method the route refuses, and for a
  route the service does not serve.
- An isolated route or budget mutant that the roster kills at its public assertion.

#### Validation

Cross the required journeys with the three browser engines and both message variants where they apply. Kill the
reviewed mutant at its assertion. Refuse a stale variant, a missing result and a wrong binary even when the
browser process exits with zero.

#### Remaining Work

Enumerate the roster apart from the run, and record a journey receipt and a public observation for each entry.

### Sprint 2.2: The complete linux-cpu campaign [Planned]

**Status**: Planned
**Substrates**: linux-cpu
**Contracts checked**: [demo operations](../documents/operations/demo_operations.md), [demo quality](../documents/engineering/demo_quality.md)

#### Objective

Use the public bootstrapper for case repair, resume, the complete declared matrix, the project lifecycle and
cleanup on a `linux-cpu` host.

#### Deliverables

A campaign receipt on the final candidate, the receipts of the failures repaired on the way, and the observed
deletion of every resource the run owned.

#### Validation

Run the demo's documentation gate, its static gates and the configured matrix. Reconcile every terminal identity
the matrix declares, demonstrate that a repair runs only the failed cases, close on a fresh final candidate and
record the clean teardown.

#### Remaining Work

Record the actual campaign on a disposable `linux-cpu` host.

## Documentation Requirements

**Architecture contracts:**
- [Demo service](../documents/architecture/demo_service.md) lists each public route, the private accelerator route
  and the state that survives a restart.

**Engineering contracts:**
- [Demo quality](../documents/engineering/demo_quality.md) names the gates and how a control pairs a healthy input
  with a controlled bad one.

**Cross-references to verify:**
- [Demo operations](../documents/operations/demo_operations.md) spells the operator commands the way the
  foundation's runbook does.
