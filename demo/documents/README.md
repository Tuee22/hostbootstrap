# Demo Documentation Index

**Status**: Supporting reference
**Supersedes**: N/A
**Referenced by**: [demo README](../README.md), [AGENTS.md](../AGENTS.md), [CLAUDE.md](../CLAUDE.md)

> **Purpose**: Index the demo's governed documents and name the canonical home of each category.

The demo's documents describe the demo and nothing around it. The foundation's own documentation suite lives in
the checkout that holds the demo, and the demo's pages name it in prose and never link to it, so this suite
validates from the demo's root alone.

## Standard

- [Documentation standard](documentation_standards.md) adopts the common documentation release, fixes the metadata
  block, the three categories, the local Validation rule and the link policy.

## Architecture

- [Demo service](architecture/demo_service.md) is the canonical home for what the demo contains: its executable,
  the extension streams that connect it to the core, the web service and its routes, the accelerator, the cluster
  and the state that survives a restart.

## Engineering

- [Demo quality](engineering/demo_quality.md) is the canonical home for the contracts the sources, the package and
  the suite are held to: the two roots, the warning policy, the governance controls and the gates.

## Operations

- [Demo operations](operations/demo_operations.md) is the canonical home for what an operator runs, in order, and
  what each command leaves behind.

## The development plan

The plan that orders the demo's own work, with its status table and its standards, is
[the demo's development plan](../DEVELOPMENT_PLAN/README.md). A document here never cites a phase or a sprint by
number, so the plan is where a reader finds which work is closed.
