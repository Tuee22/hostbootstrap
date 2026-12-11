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
owned by the lowest phase at which every file it touches exists (§ A).

| Shape | Location | Why the architecture does not want it | Deleted by |
|---|---|---|---|
| One-sided module-enumeration case 'one reader enumerates the main library, and the package declares every module' in SpecIndexSpec | core/hostbootstrap-core/test/SpecIndexSpec.hs | Duplicates the two-sided enumeration that phase 2 places in PortabilitySpec, a second representation of one check (section W). | [The recursive lifecycle command](phase-17-recursive-lifecycle-command.md), Sprint 17.26 |
| Raw-channel export `withReceivedHandoffEdge`, whose only caller is the isolated wrapper | core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff/Receiver.hs | A public raw-channel entry on an exposed module that the receiver's no-raw-channel contract forbids (sections EE/HH public producer). | [The recursive lifecycle command](phase-17-recursive-lifecycle-command.md), Sprint 17.39 |
| Local `sha256Hex` and `frameWire` (with its `word64BigEndian`) in `Lifecycle.ResourceRecord` duplicating `HostBootstrap.Digest` | core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/ResourceRecord.hs | They duplicate the hash and framing helpers HostBootstrap.Digest exports, and the hash relies on Show (Digest SHA256) producing the same hex (section W). | [The recursive lifecycle command](phase-17-recursive-lifecycle-command.md), Sprint 17.67 |
| Rooted forward grants publish Unknown rows without the common per-grant live mode/lease/snapshot and fresh dependency admission | core/hostbootstrap-core/src/HostBootstrap/Command/LifecycleEntry.hs; core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Rooted/Node.hs | The retained child plan and attached session checks do not establish that the broker, lease, revision or dependency observations remain current before the next effect. | [The recursive lifecycle command](phase-17-recursive-lifecycle-command.md), Sprint 17.42 |
| Exported record field label `harnessPreconditionProbe`, which lets any caller replace the assembled safety probe by record update | core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs (export list) | A public producer of a value the Haddock declares private and caller-uninjectable (standards sections EE and HH). | [Test harness and exclusive run ownership](phase-19-test-harness-and-run-ownership.md), Sprint 19.12 |
| Local `sha256Hex` in `RoleLifecycle` duplicating `HostBootstrap.Digest.sha256Hex` | core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/RoleLifecycle.hs | It duplicates HostBootstrap.Digest.sha256Hex, a second representation of the same hash (section W). | [Composition and network algebra](phase-21-composition-and-network-algebra.md), Sprint 21.13 |
| `serviceDurablePath` taking a `CanonicalProjectRoot` and caller-chosen root segments at a free service index | core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service/Program.hs | A public producer of the DurablePath capability over a caller-chosen root (§ EE/HH), so a handler can name a sibling role's paths or the project's. | [Service runtime](phase-22-service-runtime.md), Sprint 22.6 |
| `withFinalizedServiceRegistry`'s free `ScopeKind` term parameter beside the codec's scope index | core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service.hs | Two independent sources for one fact (§ W/HH), so a Production codec can be finalized and stamped as Harness. | [Service runtime](phase-22-service-runtime.md), Sprint 22.9 |
| Local `sha256Hex` in `Service` duplicating `HostBootstrap.Digest.sha256Hex` | core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service.hs | It duplicates HostBootstrap.Digest.sha256Hex through Show (Digest SHA256), a second representation of the same hash (section W). | [Service runtime](phase-22-service-runtime.md), Sprint 22.14 |
| Demo-local `Port`, `mkPort`, and `validPort` range predicate | demo/src/HostBootstrapDemo/Config.hs | A second representation of the 1..65535 port that core HostBootstrap.Network.Port owns as the sole mint (section W). | [The worked demo](phase-24-worked-demo.md), Sprint 24.51 |
| `bash -lc` scripts in the demo's case assertions and guest probes | demo/src/HostBootstrapDemo/Commands.hs | Section KK: interpreter-invocation text appears only in the core guest-bootstrap module. | [The worked demo](phase-24-worked-demo.md), Sprint 24.52 |
| Core PowerShell quoter `powerShellQuoteArg` re-exported from `HostBootstrap.Effect` | core/hostbootstrap-core/internal/effect/HostBootstrap/Effect/Quote.hs, core/hostbootstrap-core/src/HostBootstrap/Effect.hs | Section KK keeps interpreter text out of everything but the guest-bootstrap module, and the quoter's remaining consumer is the demo's Windows PowerShell daemon text. | [The worked demo](phase-24-worked-demo.md), Sprint 24.79 |
| Hand-built PowerShell script text (`hostAcceleratorDaemonPowerShellScript`, Stop-Process, Get-CimInstance identity probe) | demo/src/HostBootstrapDemo/Commands.hs | Section KK: interpreter-invocation text appears only in the core guest-bootstrap module. | [The worked demo](phase-24-worked-demo.md), Sprint 24.78 |
| `bash -lc` and `/bin/sh -ec` scripts in the demo's image build, image probes, and published-base pull | demo/src/HostBootstrapDemo/Commands.hs | Section KK: interpreter-invocation text appears only in the core guest-bootstrap module. | [The worked demo](phase-24-worked-demo.md), Sprint 24.53 |
| Duplicate registry and object-store NodePort literals in the semantic exposure target list | demo/src/HostBootstrapDemo/Config.hs, demo/src/HostBootstrapDemo/Commands.hs | Section W: two sources for one port (Config.hs literals beside registryNodePort and objectStoreNodePort), so changing the Service constant leaves the relay targeting a dead NodePort. | [The worked demo](phase-24-worked-demo.md), Sprint 24.54 |
| Second mint of the object-store endpoint literal `objectStoreClusterEndpoint` | demo/src/HostBootstrapDemo/Commands.hs | Section W and section GG: the registry regionendpoint must be a projection of registryPlanStore, not a second independent source. | [The worked demo](phase-24-worked-demo.md), Sprint 24.54 |
| Temporary push-failure diagnostic `dumpPushDiagnostics` running kubectl with no `--kubeconfig` | demo/src/HostBootstrapDemo/Commands.hs | Section KK: a host command is a value that names its own target, but this diagnostic branch in the production push path addresses the operator's ambient default kubeconfig rather than the run's cluster. | [The worked demo](phase-24-worked-demo.md), Sprint 24.54 |
| Raw source lines passed to the numbered-phase prose-citation rule | core/hostbootstrap-core/src/HostBootstrap/DocValidator.hs | A source documentation rule also rejects legal term applications and runtime literals, conflating code with the prose whose citations it owns. | [Documentation reconciliation](phase-25-documentation-reconciliation.md), Sprint 25.28 |

## Related

- [development_plan_standards.md](development_plan_standards.md) § I defines this ledger and its limits,
  § D the rule that keeps these shapes out of phase narrative.
- [rationale.md](rationale.md) is where a *rejected* alternative is explained; this file is only for one
  that is still present.
