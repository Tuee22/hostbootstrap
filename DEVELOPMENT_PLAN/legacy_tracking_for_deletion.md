# Legacy Code Tracked For Deletion

**Status**: Non-normative
**Supersedes**: N/A
**Referenced by**: [development_plan_standards.md](development_plan_standards.md)

> **Purpose**: Name the code that is still standing in the tree which the architecture does not want, and
> the phase whose completion deletes each piece.

This document is **not normative** and it is **not a work queue**. It schedules nothing: the deleting
phase's own `Remaining Work` is where that work is stated, and this table only records what is still
present in the meantime. It exists because § I distinguishes two different things:

- an **absence guard** asserts that a wrong shape is *gone* and cannot return — a test or validator
  check, never a document;
- this ledger records a shape that is *still here*, together with who removes it.

A phase's Objective and Deliverables never describe any of these shapes: under § D a phase says what it
builds, in present tense, and a surface the architecture does not want is one no phase builds. The deleting
phase's `Remaining Work` is the one place in a phase file that names the shape, as the deletion it owes.
Keeping the two apart is what stops this file from becoming the repair log § A forbids.

Every row names a **deleting phase** in its `Deleted by` cell, and the documentation validator refuses a
row whose cell does not hold exactly one link to a phase document that exists — an unowned row is exactly
how a ledger rots. The cell also names the Active or Planned sprint whose `Remaining Work` states the
deletion. A row is removed when its shape is. **An empty table is the healthy end state**, not a document
to keep populated.

## Tracked shapes

Rows are grouped by deleting phase, in phase order. A deletion that must also edit later-phase files is
owned by the lowest phase at which every file it touches exists (§ A). A deletion whose edits would expire
Done phases' recorded evidence is owned instead by the baseline's final sweep sprint, so the expiry lands
once, after the lower phases have closed (§ C), unless it can be built or run only on hardware the lowest
such phase does not declare. A deletion that can be built or run only on hardware the lowest such phase does
not declare is owned instead by the acceptance phase of that hardware (§ C, § II), so that no baseline phase
waits on a machine it does not name; that acceptance phase's sprint sets each Done phase the deletion expires
Active, naming the re-run it owes.

| Shape | Location | Why the architecture does not want it | Deleted by |
|---|---|---|---|
| Lazy file reads in the core and demo test sources (about 430 uses in 52 sources) | core/hostbootstrap-core/test, demo/test | A lazily read file keeps its descriptor until a major collection, so a suite that holds many at once fails at a host's default open-file limit: 95 of 6,123 cases at the Ubuntu default of 1,024 on 2026-12-15. The host static gate must hold at every host's default limit. | [Documentation reconciliation](phase-25-documentation-reconciliation.md), Sprint 25.31 |
| Windows branches of the installed-identity secret handling that protect nothing (`restrictToOwner` and `retainedSecretAccess` do nothing in the Windows build) | core/hostbootstrap-core/src/HostBootstrap/Identity/Install.hs | A signing seed another account can read is no longer a secret. On Windows a new seed keeps its inherited access and a retained seed's access is never inspected; the POSIX branches do both. Only a Windows machine can build and run the replacement. | [The Windows and WSL2 substrate](phase-28-windows-and-wsl2-substrate.md), Sprint 28.11 |
| Hand-built PowerShell script text (`hostAcceleratorDaemonPowerShellScript`, Stop-Process, Get-CimInstance identity probe) | demo/src/HostBootstrapDemo/Commands.hs | Section KK: interpreter-invocation text appears only in the core guest-bootstrap module. Its replacement is a Windows-only branch of the detached launch that only a Windows machine can build and run. | [The Windows and WSL2 substrate](phase-28-windows-and-wsl2-substrate.md), Sprint 28.12 |
| Core PowerShell quoter `powerShellQuoteArg` re-exported from `HostBootstrap.Effect` | core/hostbootstrap-core/internal/effect/HostBootstrap/Effect/Quote.hs, core/hostbootstrap-core/src/HostBootstrap/Effect.hs | Section KK keeps interpreter text out of everything but the guest-bootstrap module, and the quoter's remaining consumer is the demo's Windows PowerShell daemon text. | [The Windows and WSL2 substrate](phase-28-windows-and-wsl2-substrate.md), Sprint 28.13 |

## Related

- [development_plan_standards.md](development_plan_standards.md) § I defines this ledger and its limits,
  § D the rule that keeps these shapes out of phase narrative.
- [rationale.md](rationale.md) is where a *rejected* alternative is explained; this file is only for one
  that is still present.
