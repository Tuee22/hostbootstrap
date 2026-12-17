# Phase 0 — Local governance

**Status**: Done
**Depends on**: nothing
**Substrates**: none (static)
**Gate**: From the quality workspace run `cd quality && cabal run hostbootstrap-quality -- docs --root <demo-root>`,
and from the demo workspace run `cd demo && cabal test hostbootstrap-demo-test --test-options='-p "demo governance"'`.
The controls validate the governed tree, a relocated copy beside an unbuildable application, a broken demo
link, three refused overlays, the local Validation rule, the overlay's strengthening and a link that leaves
the demo.
**Gate kind**: self-verifying
**Gate evidence**: 2026-12-16 ; matt-caledon-desktop, native Ubuntu 24.04.5 x86_64, GHC 9.12.4, Cabal 3.16.1.0 ; `cabal run hostbootstrap-quality -- docs --root ../demo` from `quality/` and `cabal test hostbootstrap-demo-test --test-options='-p "demo governance"'` from `demo/` ; pass ; covers in-gate

> **Purpose**: Give the demo its own governed documentation, development plan and profile, so the common
> documentation release validates them at the demo's root without building the application.

## Phase Objective

The demo carries a documentation tree, a development plan and a profile of its own. The common documentation
release reads them from the demo's root and decides on them alone: it needs no demo binary, no service and no
build, and it ignores an application that does not compile. The same release judges the checkout around the
demo, and the two verdicts are independent. Breaking one input of the demo fails the demo and leaves the
checkout's verdict as it was, and breaking the same input in the checkout does the converse.

The governed prefix is `README.md`, `AGENTS.md`, `CLAUDE.md`, `documents/`, `DEVELOPMENT_PLAN/` and
`quality/profile.yaml`. The standalone checker validates it from the quality workspace by being handed the
demo's root. The demo suite holds the same verdict as a case, with the controls that pair a healthy copy with
one controlled bad input.

## Sprints

### Sprint 0.1: The governed tree and its profile [Done]

**Status**: Done
**Implementation**: `README.md`, `AGENTS.md`, `CLAUDE.md`, `documents`, `DEVELOPMENT_PLAN`, `quality/profile.yaml`
**Substrates**: none (static)
**Contracts checked**: [documentation standard](../documents/documentation_standards.md), [plan standard](development_plan_standards.md)

#### Objective

Give the demo one complete governed tree that the common release validates at the demo's root.

#### Deliverables

- The entry documents: an orientation README and the agent entries, which differ only in the words that name
  their audience.
- The documents index, the documentation standard, and one architecture page, one engineering page and one
  operations page, each with the metadata block the standard requires.
- This plan: the status table, the plan standard with its demo-specific contracts, the overview, the component
  inventory, the rationale, the deletion ledger and the three phases from zero.
- The profile `quality/profile.yaml`, which names the release, the three categories, the source the demo
  governs, the eight topics with their governing page and owning phase, and the additive Validation rule.

#### Validation

The standalone checker passes at the demo root without the demo binary or a service, and it passes at the
foundation's root as it did before this tree was added. The suite case "the demo's governed tree passes the
common release at the consumer root" holds the same verdict from the demo suite.

#### Remaining Work

None. The controls that break the tree one input at a time are the next sprint's.

### Sprint 0.2: Controls that break one input at a time [Done]

**Status**: Done
**Implementation**: `test/GovernanceSpec.hs`, `test/NestedLayout.hs`, `test/Spec.hs`, `hostbootstrap-demo.cabal`
**Substrates**: none (static)
**Contracts checked**: [documentation standard](../documents/documentation_standards.md), [quality contract](../documents/engineering/demo_quality.md)

#### Objective

Show that each governance verdict belongs to the root that carries the broken input, and that no case passes
for want of an input to check.

#### Deliverables

- `GovernanceSpec`, a group named "demo governance" in the demo suite, registered after the configuration
  cases.
- Layouts that copy the governed tree: one with a governed stand-in for the checkout around the demo, and one
  relocated copy with nothing around it.
- Text edits that read and write strict UTF-8 whatever the locale and refuse an edit that does not find the
  one place it names, with a case that holds the refusal.
- A guard that the overlay still requires the Validation section and that every path the profile declares
  exists, because the common release accepts an overlay that silently stops requiring a rule it added.

#### Validation

The group "demo governance" in `GovernanceSpec` holds ten cases: nine controls and one case for the edit
helpers. Each control that breaks an input first asserts that the unbroken copy reports nothing, so a finding
can only come from the edit. The cases are "the demo's governed tree passes the common release at the consumer
root", "the governed prefix validates alone in a clean workspace and ignores an unbuildable component", "a broken
demo link fails at the demo owner and leaves the outer checkout green", "an overlay that drops the architecture
broad category is refused at the demo owner", "an overlay with an unknown key is refused at the demo owner", "an
overlay enabling a non-additive rule is refused at the demo owner", "the local Validation-section rule is
enforced by the demo's overlay", "the demo's overlay keeps its strengthening and its declared scopes exist", "a
link that leaves the consumer passes in place and fails in a relocated copy" and "an edit that does not find
exactly one place refuses and leaves the file as it was".

#### Remaining Work

None.

## Remaining Work

None.

## Documentation Requirements

**Architecture contracts:**
- [Demo service](../documents/architecture/demo_service.md) names the components and ends with the Validation
  section the local overlay requires.

**Engineering contracts:**
- [Documentation standard](../documents/documentation_standards.md) states the adopted release, the taxonomy and
  the link policy.
- [Demo quality](../documents/engineering/demo_quality.md) states the isolated-governance contract and the
  controls that hold it.

**Cross-references to verify:**
- `README.md`, `AGENTS.md` and `CLAUDE.md` point at the canonical governance homes, and the two agent entries
  agree line for line under the audience mapping.
- [README.md](README.md) carries the only status table, and no entry document restates a status.
