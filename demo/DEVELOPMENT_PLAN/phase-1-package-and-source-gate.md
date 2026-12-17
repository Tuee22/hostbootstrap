# Phase 1 — Package and source gate

**Status**: Planned
**Depends on**: Phase 0
**Substrates**: linux-cpu
**Gate**: From the demo workspace run `cd demo && cabal test hostbootstrap-demo-test`, then run the demo's code
check, `hostbootstrap-demo check-code`, from the demo directory. A structural violation in a source, a component
left out of the check and a tracked generated file each fail that route.
**Gate kind**: self-verifying

> **Purpose**: Hold the demo's package, its two roots and its sources to the common quality floor on the host
> static gate.

## Phase Objective

The demo is one Cabal package with one executable and one test suite, and its shape is held by cases in the
suite: the warning policy lives in the package, every module is declared where it is built, and a demo source
selects the consumer root and the outer checkout through two selectors and never by walking toward
documentation markers. This phase closes the source half of the same floor. The demo's code check is the
common mandatory action over every component, with the project's own checks added to it, so a project
extension cannot pass while a common check did not run. A clean source build regenerates the web bridge, the
SPA bundle and the host binary from authored inputs, and leaves no tracked output behind.

The phase runs on the baseline substrate and needs no cluster, no browser and no accelerator. The live
service and its journeys belong to the [cluster, service and journeys phase](phase-2-cluster-service-and-journeys.md).

## Sprints

### Sprint 1.1: Mandatory checks on every component [Planned]

**Status**: Planned
**Substrates**: linux-cpu
**Contracts checked**: [demo quality](../documents/engineering/demo_quality.md), [plan standard](development_plan_standards.md)

#### Objective

Make the demo's code check the common mandatory action over the Haskell, test and web components.

#### Deliverables

- A consumer extension that registers the demo's source roots and its web inputs with the common action.
- A complete inventory of the package's Cabal and web inputs, compared with what the check reads.
- The consumer and outer-checkout selectors stay held by `RootSelectionSpec`, which this sprint's gate runs with
  the rest of the suite, so a source that selects a root another way fails the gate.

#### Validation

A hard structural violation in a source, a component missing from the inventory and a successful project
extension beside a skipped common check each fail the normal code-check route. The group "root selection" passes
with the rest of the suite.

#### Remaining Work

Register the demo's components with the common action and add the project's own checks to it.

### Sprint 1.2: Generated outputs from authored inputs [Planned]

**Status**: Planned
**Substrates**: linux-cpu
**Contracts checked**: [demo service](../documents/architecture/demo_service.md), [demo quality](../documents/engineering/demo_quality.md)

#### Objective

Regenerate the web bridge, the SPA bundle and the host binary from authored inputs alone.

#### Deliverables

A clean build from a source-only workspace that writes the bridge types, the bundle and the binary under
ignored build directories and leaves every tracked input unchanged.

#### Validation

Build from a workspace that holds only authored files, then compare the tracked inputs with their state before
the build. A generated file added to the tracked set fails the code-check route.

#### Remaining Work

Produce the bridge, the bundle and the binary in the build, under directories the repository ignores.

## Documentation Requirements

**Architecture contracts:**
- [Demo service](../documents/architecture/demo_service.md) names the web bridge and the SPA bundle as generated
  inputs of the image build.

**Engineering contracts:**
- [Demo quality](../documents/engineering/demo_quality.md) states the warning policy, the source roots and the
  component gate this phase closes.

**Cross-references to verify:**
- The demo's cabal description and `README.md` name the same fixed command surface.
