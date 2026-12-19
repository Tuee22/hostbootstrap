# Development Plan

**Status**: Governed orientation document
**Supersedes**: N/A
**Canonical homes**: [development_plan_standards.md](development_plan_standards.md),
[00-overview.md](00-overview.md), [system-components.md](system-components.md),
[rationale.md](rationale.md)

> **Purpose**: Name the phases in execution order and carry the single cross-phase status table.

## How to read this plan

The plan is a **build recipe**. Phases 0 through 28 construct `hostbootstrap` from nothing, and the numbers
*are* the order: at phase *n* only the artifacts of phases ≤ *n* exist. Nothing later contradicts or reverses
anything earlier, so following the numbers in order and validating each phase as you go is the supported way
to develop the project.

`linux-cpu` is the universal baseline substrate, not a requirement that the outer host be Linux and not the
only context an application may target. `hostbootstrap` lifts an arbitrary application into its declared
hardware context: native
Linux realizes it directly, Apple Silicon through Lima/Colima, and Windows through WSL2. The host-native
bootstrap selects and owns that realization, then runs project work and baseline gates inside the resulting
Linux/container environment. A selected Metal, NVIDIA, or Windows CUDA context adds genuine typed
capabilities and placement beyond that floor. Phases 0–25 close on a `linux-cpu` substrate gate or a
pure-static gate, as each phase's own `**Gate**` says. Phases 26–28 are **acceptance phases** for
Apple/Metal, NVIDIA-accelerated, and Windows/WSL2/CUDA contexts: each confirms the universal floor through
its provider and the behavior unique to that context, and runs the host static gate on the gate hosts its own
machine produces — macOS and arm64 Linux for the Apple Silicon Mac, x86_64 Linux for the NVIDIA machine,
Windows for the Windows machine. Nothing depends on an acceptance phase (§ II).

**A phase's gate needs one machine.** A gate requires at most one gate hardware set — `macos/arm` (an Apple
Silicon Mac), `linux/cuda` (an x86_64 Linux machine with an NVIDIA GPU), or `windows/cuda` (an x86_64 Windows
machine with an NVIDIA GPU) — so no phase is interrupted by a change of hardware (§ A, § II). Work that
needs another machine is a sprint of that machine's acceptance phase, not a condition the phase waits on
(§ C). The portability claim is the three acceptance gates holding against the same covered source.

[development_plan_standards.md](development_plan_standards.md) § A states the doctrine and § II the substrate
rule. [rationale.md](rationale.md) explains why the architecture has the shape these phases build, including
the shapes it deliberately does not have.

## Current Phase Status

This table is the **sole cross-phase status source of truth**. Each phase file's own `**Status**` must match
its row here.

| # | Phase | Status | Substrate | Open |
|---|-------|--------|-----------|------|
| 0 | [Governance and documentation standards](phase-0-governance-and-documentation-standards.md) | Done | — | — |
| 1 | [Python pre-binary floor](phase-1-python-pre-binary-floor.md) | Done | linux-cpu | — |
| 2 | [Haskell core scaffolding](phase-2-haskell-core-scaffolding.md) | Done | — | — |
| 3 | [Host tools and substrate detection](phase-3-host-tools-and-substrate-detection.md) | Done | linux-cpu | — |
| 4 | [Protected store](phase-4-protected-store.md) | Done | linux-cpu | — |
| 5 | [Installed identity, operator verification, and authority kernels](phase-5-installed-identity-and-authority-kernels.md) | Done | — | — |
| 6 | [Canonical quantities and reconcile results](phase-6-canonical-quantities-and-reconcile-results.md) | Done | — | — |
| 7 | [Dhall configuration and the generic project model](phase-7-dhall-configuration-and-project-model.md) | Done | — | — |
| 8 | [Ensure reconcilers](phase-8-ensure-reconcilers.md) | Done | linux-cpu | — |
| 9 | [Lifecycle modes and run leases](phase-9-lifecycle-modes-and-run-leases.md) | Done | linux-cpu | — |
| 10 | [Sessions, journal, and fences](phase-10-sessions-journal-and-fences.md) | Done | linux-cpu | — |
| 11 | [Prepared operations](phase-11-prepared-operations.md) | Done | linux-cpu | — |
| 12 | [Step algebra and the project plan](phase-12-step-algebra-and-project-plan.md) | Done | linux-cpu | — |
| 13 | [Authenticated handoff and child admission](phase-13-authenticated-handoff-and-child-admission.md) | Done | linux-cpu | — |
| 14 | [Ownership clauses and reservations](phase-14-ownership-clauses-and-reservations.md) | Done | linux-cpu | — |
| 15 | [Host providers and the lift](phase-15-host-providers-and-the-lift.md) | Active | linux-cpu | Sprint 15.74; 1 Active |
| 16 | [Cluster lifecycle, budgets, and cordoning](phase-16-cluster-lifecycle-and-cordoning.md) | Active | linux-cpu | Sprint 16.126; 1 Active |
| 17 | [Recursive lifecycle command](phase-17-recursive-lifecycle-command.md) | Done | linux-cpu | — |
| 18 | [Recovery and migration](phase-18-recovery-and-migration.md) | Done | linux-cpu | — |
| 19 | [Test harness and run ownership](phase-19-test-harness-and-run-ownership.md) | Done | linux-cpu | — |
| 20 | [`test` and `context` commands](phase-20-test-and-context-commands.md) | Done | linux-cpu | — |
| 21 | [Composition and network algebra](phase-21-composition-and-network-algebra.md) | Done | linux-cpu | — |
| 22 | [Service runtime](phase-22-service-runtime.md) | Done | linux-cpu | — |
| 23 | [Base image and warm store](phase-23-base-image-and-warm-store.md) | Done | linux-cpu | — |
| 24 | [The worked demo](phase-24-worked-demo.md) | Active | linux-cpu | Sprint 24.93; 1 Active, 2 Planned |
| 25 | [Documentation reconciliation](phase-25-documentation-reconciliation.md) | Active | — | Sprint 25.25; 1 Active, 2 Planned |
| 26 | [Apple Silicon substrate](phase-26-apple-silicon-substrate.md) | Active | **apple-silicon** | Sprint 26.8; 1 Active, 3 Planned |
| 27 | [NVIDIA GPU substrate](phase-27-nvidia-gpu-substrate.md) | Active | **nvidia** | Sprint 27.11; 1 Active, 2 Planned |
| 28 | [Windows and WSL2 substrate](phase-28-windows-and-wsl2-substrate.md) | Active | **windows** | Sprint 28.5; 1 Active, 7 Planned |

## The current frontier

Start with the lowest open phase in the table. Each Active phase has an outstanding qualification
specific to its contract. Previous runs remain in their phase as dated evidence for their
original scope. The new gate must include the named adverse candidate or platform observation and the
applicable static source selection. Earlier phases use their own bounded controls before the general
harness exists. Changing a progress field alone does not reopen governance.
A `Done` phase whose covered source a later sprint edits expires its evidence (§ C) and owes its gate again,
so a phase 17 sprint that edits provider code reopens phase 15 and names the phase 15 sprint that re-runs it.
Each Active baseline phase owes either code changes and behavioural tests that its own contracts name or, when only
its recorded evidence expired (§ C), one run of its declared gate. Its `## Remaining Work` lists the owing sprints;
each owing sprint's `#### Remaining Work` names the change or the run and the case or gate that proves it, and its
`#### Validation` names what closes it. Work resumes at the lowest Active phase and proceeds in numerical order. A
phase whose `**Gate**` names a gate hardware the session lacks is worked up to its gate, the gate run is left to a
session on that machine, and the next Active phase is taken. Inside a phase, the Active sprints come before the
Planned ones, except that a sprint whose own `#### Remaining Work` names sprints that must land first is worked after
them.

The Python floor validates with its own fixtures. Core gates test core sources and owned fixtures.
The base publisher uses those inputs and its own compatibility consumer. The worked demo owns
consumer adoption and runs the complete-checkout host static gate. The
[well-ordering rule](development_plan_standards.md#a-well-ordered-construction) applies to every
transitive gate input. The table names the lowest open phase.

A covered-source edit can re-owe an earlier run. The [Incus gate](phase-15-host-providers-and-the-lift.md)
remains a proof of the provider on its declared Linux/x86_64 KVM host. The amd64 publication of the
[base image and warm store phase](phase-23-base-image-and-warm-store.md) remains a proof of the native rolling
image and the publisher's fixture on an x86_64 machine, and the arm64 rolling tag is published on the Apple
Silicon machine by the [Apple Silicon acceptance phase](phase-26-apple-silicon-substrate.md). Each runs with
its own prefix.

Phases 26 and 28 each owe the live accelerator-daemon kill-and-restart that the worked demo hands to
hardware it cannot reach, on the Apple Silicon machine and on the native Windows machine respectively. Phase 28
also owes Sprint 28.7, which routes the demo's WSL2 `copy-source` through the exact provider-share route alone,
and Sprints 28.11 to 28.13, the Windows-only code the worked demo cannot build or run on its own machine.
Sprints 26.10, 27.13, and 28.10 are the three machines' host static gate runs, and Sprint 26.11 is the native
arm64 base publication. Sprints 28.7, 28.8, and 28.11 to 28.13 edit covered source, so recording the Apple Silicon
and NVIDIA runs after they land spares a re-run (§ JJ); a run recorded earlier stands for the tree it measured and is
re-owed by the later edit. The governance phase's documentation-validator and digest changes expire the
covered-source evidence of phase 27; Sprint 27.11 owns its complete acceptance run. Each phase's dated
`**Gate evidence**` rows retain the source digest they covered and establish only those runs.

**The acceptance phases close last.** Phases 26 to 28 cover the host-portable tree, so a source change in a
lower phase expires their evidence: a `Done` acceptance phase whose digest stops matching is `Active` (§ C)
and owes its run again on the machine it declares. Running them before the baseline phases settle records
evidence the next sprint expires.

The governance phase owns the complete documentation rules and their independent fixtures. The last
baseline phase audits implementation conformance, including the foundation's own Haskell, governance
tooling and demo. It records actual closure against the declared inventories. Terminal acceptances
then qualify the same candidate on native hardware.

[The legacy ledger](legacy_tracking_for_deletion.md) lists the code still standing that the architecture
does not want. Each row names the phase, and the Active or Planned sprint within it, whose completion
deletes the shape. The ledger schedules nothing: the deleting phase's own `Remaining Work` states the
deletion.

## Validation policy

`Done` requires the phase's own declared gate to pass, aligned governed documentation, and no remaining work
in its scope. A phase closes on **its own** gate, on one machine; it never carries a closure obligation that
needs a substrate or accelerator it does not declare, or a second gate hardware set (§ C, § II).

Governance closes on its standalone documentation suite and controls. A product phase names its
required static selections, mutation controls and host or substrate observations (§ II). The **host static gate** —
all four commands in [§ JJ](development_plan_standards.md#jj-host-portable-static-gate-and-test-harness) — runs as an
ordinary process of the gate host and proves the pure, typed, and lexical contracts. Because every binary
is built host-native (§ N), it must pass host-native on macOS, Linux, and Windows alike (§ JJ); running it
natively on Windows is a gate-host realization, not a substrate declaration. A **`linux-cpu` substrate
gate** is one whose gated process and POSIX/container effects execute inside the realized Linux
substrate, and a native Windows or macOS process is not one of those merely because its assertions are
otherwise static. Neither gate substitutes for the other.
[The testing page](../documents/engineering/testing.md#gate-kinds) is canonical for the gate kinds,
including the live demo gate that the worked-demo and hardware acceptance phases run and the derived
image's `check-code`, a build-time guardrail that closes no phase.

A dated run validates only the behaviour and substrate it exercised. It cannot stand in for a different
provider, architecture, concurrency race, negative parser path, or newly introduced type boundary — which is
why each acceptance phase lists what it confirms, and why a change to a behaviour a lane exercises makes that
lane's acceptance owed again.

Exact test counts are dated evidence recorded against the gate that produced them, never a repository-wide
"current count".

Three limits worth stating rather than assuming. `fourmolu` and `hlint` are not part of the host static
gate: they run in the repository source gate that `base build` and `base build-and-push` run on the host
before Docker, in a derived image's `check-code`, and in the base image's tool smoke, and
[the code-check doctrine](../documents/engineering/code_check_doctrine.md) is canonical for where. A host
static gate run is evidence for the one gate host (§ JJ) that ran it, so its dated evidence names that host
and a pass on one gate host is not a claim about another. And the long demo gate brings up real provider
VMs, Docker state, and clusters on the host it runs on: a harness run's cluster identity, removable state,
durable root, and runtime-selected host exposures belong to that exact run, and because the gate mutates
real host infrastructure, a disposable host remains the supported way to run it.

## Governance

- [development_plan_standards.md](development_plan_standards.md) — the doctrine (§ A–§ J, § II) and the
  normative technical contracts (§ K–§ NN).
- [00-overview.md](00-overview.md) — phase responsibilities and the dependency flow, without status.
- [system-components.md](system-components.md) — the implementation surface inventory.
- [rationale.md](rationale.md) — why the design is what it is, and what it is not.
- [legacy_tracking_for_deletion.md](legacy_tracking_for_deletion.md) — code still standing that the
  architecture does not want, each row naming the phase whose completion deletes it (§ I).
- Each phase file owns its objective, sprints, validation, and remaining work.

## Authority

This directory is authoritative for development sequencing and completion state. Governed architecture and
engineering documents describe supported behaviour; where a contract is not yet fully built, the owning phase
is `Active`, its `Remaining Work` names the owed change, and the document's `## Current Status` states the
gap and links the phase. That pairing is a review rule: no validator check compares a page's gap with the
phase's Remaining Work.
