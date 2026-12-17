# Adopting hostbootstrap in an existing project

**Status**: Authoritative source
**Supersedes**: N/A
**Referenced by**: [engineering index](../README.md)

> **Purpose**: Guide a Haskell application, library or multi-package workspace through adoption.

## TL;DR

Keep the project's domain, source roots, local standards and acceptance cases. Pin hostbootstrap's release
in the project's Cabal workspace. A library-only project supplies one thin selected executable alongside
its existing components. Foreign backends retain their own checks as additive project extensions.

## Current Status

The [derived project contract](derived_project_standards.md) describes the working Cabal and runtime
integration. The standalone policy package and the consumer-shaped fixture are owned by
[governance](../../DEVELOPMENT_PLAN/phase-0-governance-and-documentation-standards.md).
[Worked adoption](../../DEVELOPMENT_PLAN/phase-24-worked-demo.md) owns the demo's integration.

## Local layout

| Project path | What belongs there |
| --- | --- |
| `README.md`, `AGENTS.md`, `CLAUDE.md` | Root orientation and thin agent entries that link to the two local standards. |
| `documents/README.md`, `documents/documentation_standards.md` | Topic index and local policy adoption. Use architecture, engineering and operations pages for the project's public contracts, implementation rules and operating procedures. |
| `DEVELOPMENT_PLAN/README.md`, `DEVELOPMENT_PLAN/development_plan_standards.md` | Sole cross-phase status table and local planning rules. |
| `quality/profile.yaml` | Policy release, taxonomy, owned topics, source scope and additive rules. |
| `DEVELOPMENT_PLAN/` | A numbered phase file per phase from zero, an overview, component inventory, rationale and deletion ledger. |
| `src/`, `app/Main.hs`, `test/` | Domain library, thin executable adapter and authored tests. In a multi-package project these live in their owning Cabal components. |
| `cabal.project` and package descriptions | Workspace selection, dependencies, compiler settings and component source roots. |
| `docker/` and `playwright/` | Authored image inputs when used and browser journeys for each web service. Register their actual paths when adopting an existing layout. |

Hostbootstrap itself declares its core workspace, the standalone quality workspace, the worked demo
workspace and the root Poetry project separately. The governance package is a target of its first phase.
The scope of a consumer comes from the consumer's own declaration.

## Adoption sequence

1. **Inventory the existing contract.** Identify public commands and libraries, Cabal components, foreign
   backends, services, supported platforms, data and upgrade semantics, documentation owners, checkers, test
   IDs, mutation obligations and generated or tracked artifacts. Map each item to “preserve”, “adapt” or an
   explicitly owned removal. Capture current behavior with independent examples. Existing completion labels do
   not carry across as proof.
2. **Write the complete local governance phase.** Keep the two familiar standards paths and `src/` convention. Adopt the
   common release, publish the final architecture and gate contracts locally, and turn a single-file plan or
   competing queues into the ordered plan and one status index. Run the complete standalone doc gate before
   introducing a dependency on the project executable. Validate documents from the consumer root in a clean
   workspace.
3. **Adopt the foundation through Cabal.** Select the adapter executable and compatible GHC, declare the core
   and quality dependencies at the same immutable hostbootstrap revision, and supply the local domain
   implementation through the project spec. Independent consumers use an immutable remote package reference.
   Only the in-repository demo uses sibling source. Use one host-compatible `cabal.project` inside and outside
   containers, the published native base where applicable, and hostbootstrap's supported bootstrap/configuration
   flow. Preserve existing library APIs and user-visible behavior at their declared adapters.
   [Cabal adoption example](../../documents/engineering/derived_project_standards.md#worked-compliant-dockerfile-and-cabalproject)
4. **Migrate checks by behavior.** Put shared docs, code and source hygiene under the common gate. Register
   remaining domain and language checks explicitly. Compare positive and deliberately failing cases through old
   and new entries before retiring duplicated validators. Map each public invariant to a test and relevant
   mutant. Introduce browser journeys for every web service. Replace generated Git inputs with authored
   generators and clean-build verification.
5. **Prove the conversion.** Validate a clean source-only build, selected domain and integration tests, expected
   mutations and native host behavior. Exercise all declared services from an actual client. Run a full suite
   only in the phase that names it, using the [repair protocol](gate_evidence.md#full-suite-execution-and-repair). Update phase records and rerun fast static
   checks. Remove legacy implementations in their owning migration slice after parity is proven. Downstream
   services, business logic and project-specific policies remain project-owned.

## Validation

Exercise the local documentation suite against its own root before building application code. Qualify
the public library and binary interfaces, compare behavior on real supported hosts, and test a deliberately
broken consumer with the same checker. Record the declared migration gate in the consumer's own plan.
