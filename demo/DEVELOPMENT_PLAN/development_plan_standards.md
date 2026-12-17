# Demo Development Plan Standards

**Status**: Authoritative source
**Supersedes**: N/A
**Referenced by**: [README.md](README.md), [00-overview.md](00-overview.md), [rationale.md](rationale.md)
**Policy release**: 0.1.0.0

> **Purpose**: Define how the demo's development plan is written and kept aligned with the demo's
> documents and source, by adopting the common planning rules and stating the three contracts that
> belong to the demo alone.

This file is the demo's local plan standard. It names the same immutable policy release as the
[documentation standard](../documents/documentation_standards.md), so one release judges both trees from
this directory's root. The common release owns the rules for every plan. This file adds nothing to them
and relaxes none of them.

## Adopted Rules

The common checker applies these rules to this plan exactly as it applies them to any adopting project:

- Phase documents are named `phase-N-<name>.md`, are numbered contiguously from zero, and the number is
  the order of construction. A phase depends only on strictly lower-numbered phases.
- [README.md](README.md) holds the sole status table. A phase header and its row agree, and the status
  word is `Done`, `Active` or `Planned` and nothing else.
- A phase header carries `Status`, `Depends on`, `Substrates`, `Gate`, `Gate kind` and, once it has them,
  `Gate evidence` and `Evidence covers`. It carries no other field.
- A sprint states its own status, and a Done sprint's remaining work begins with the word None. A Done
  phase's does too, and an Active phase names the sprint that owes the work.
- A Done phase records a gate evidence row that names every leg its gate names.
- Every phase ends with a Documentation Requirements section.
- The [deletion ledger](legacy_tracking_for_deletion.md) lists a shape that still stands and the one phase
  that deletes it. An empty ledger is the healthy end state.
- A title never announces a reversal. The plan is a build recipe that grows forward, and a design error
  rewrites the phase that introduced it.

## Source Of Truth

The documents under `documents/` describe the demo's behavior and never cite a phase or sprint by number.
This plan owns the numbering and the closure evidence. A status lives only in the table of
[README.md](README.md), and the files that summarize it, the entry documents at the demo root, do not
restate it.

The overlay `quality/profile.yaml` names the eight governed topics. Each topic has one governing page and
one owning phase here, and the local overlay requires every page under `documents/architecture/` to end
with a nonempty Validation section.

## Demo-Specific Contracts

### A. Root Selection

**Owning phase**: [Package and source gate](phase-1-package-and-source-gate.md)

The demo suite reads two roots and names each by the file that makes it the root. The consumer root is
the directory that holds `hostbootstrap-demo.cabal`. The outer checkout is the consumer's parent
directory, when that directory holds `core/hostbootstrap-core/hostbootstrap-core.cabal`. Each root has its
own selector and its own type, so a root of one kind cannot be handed to the path builder of the other.

A demo source never selects a root by walking toward a documentation tree and a plan tree: this directory
holds both, so the walk stops here and every read of the foundation would land inside the demo. A demo
source never reaches above its package through a relative literal either, in a call of one of the readers
the suite's guard lists. A refusal names the directory it examined and the file it found missing.

The selectors and the group "root selection" that holds them are part of the suite today. The gate of the
owning phase runs the whole suite, so it re-runs them with the rest of the package's shape.

### B. Isolated Governance

**Owning phase**: [Local governance](phase-0-local-governance.md)

The demo's documents, plan and profile validate at the demo root through the common release, with nothing
from the checkout around the demo and nothing from the application. The governed prefix is `documents/`,
`DEVELOPMENT_PLAN/`, the three entry documents and `quality/profile.yaml`. It needs no demo binary, no
service and no build, so a demo whose application does not compile still validates.

Every link in this tree points at another governed file. A copy that holds only the governed prefix has
nothing to resolve a link into the application or out of the demo root, so a page names an application
file in a code span and never links it. The checker judges a link that leaves the root by existence alone,
which is the one comparison it cannot make with the exact case, so the suite holds the rule with a
relocated copy and does not leave it to the checker. A broken demo link and a local overlay that drops a
common rule each fail at the demo's own owner and leave the checkout's governance unchanged.

### C. Component Gate

**Owning phase**: [Package and source gate](phase-1-package-and-source-gate.md)

The package's warning policy is a property of the package. The `common warnings` stanza of
`hostbootstrap-demo.cabal` carries `-Wall`, `-Wcompat`, `-Wincomplete-record-updates`,
`-Wincomplete-uni-patterns`, `-Wredundant-constraints`, `-Wpartial-fields` and `-Werror`, and both the
executable and the test suite import it, so a plain `cabal build` holds the policy the gate holds.

The package declares one executable and one test suite and no library. Every module under `src` is
declared by both components, every module under `test` is declared by the suite, and the suite entry
imports and runs each `*Spec` module. No source carries a compiler-options pragma. The suite is built with
the threaded runtime because its web server cases start Warp.
