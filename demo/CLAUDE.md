# Claude Instructions

**Status**: Governed entry document
**Supersedes**: N/A
**Canonical homes**: [documents/documentation_standards.md](documents/documentation_standards.md), [DEVELOPMENT_PLAN/development_plan_standards.md](DEVELOPMENT_PLAN/development_plan_standards.md), [documents/README.md](documents/README.md)

> **Purpose**: Thin entry document that points Claude-style agents at the demo's documentation and development-plan
> rules and states the git-history boundary and the two-root rule for this directory.

Instructions for Claude and other LLM-based coding assistants working in this repository.

## Non-negotiable rules

Git history is **exclusively a user-controlled domain**. Assistants must never perform any of the
following:

- never run `git add`
- never run `git commit`
- never run `git push`

Staging, committing, and pushing are reserved for the human user. An assistant may edit files, run
read-only Git commands (`git status`, `git diff`, `git log`, `git blame`), and propose commit
messages or PR descriptions in chat, but it must not perform the staging or commit itself. If a
workflow step appears to require a commit, stop and ask the user to perform it.

## Hygiene

- Do not create manual log files, and never create a file with a `.log` extension. Rely on the
  harness's own output capture instead of redirecting or teeing command output into this tree.
- Write every `rm` and `rmdir` so its target resolves before the shell expands it: an absolute path,
  no `cd` in the command, and at most one globbed path segment.
- The canonical line ending for every text file here is **LF**. Do not change line endings, and
  investigate a file that appears changed only by line-ending conversion before it is committed.
- Do not add a script file to this tree. The tooling is Cabal and the project's own binary.

## The two roots

The demo suite runs inside the consumer package, and the consumer sits inside a checkout that holds the
foundation. It names the two roots separately and never infers one from the other:

- The consumer root is the directory that holds `hostbootstrap-demo.cabal`. A check of the demo's own
  sources, documents or plan takes this root.
- The outer checkout is the consumer's parent directory, when it holds
  `core/hostbootstrap-core/hostbootstrap-core.cabal`. A check of the foundation takes this root.

Never select a root by walking toward a `documents/` directory and a `DEVELOPMENT_PLAN/` directory. The
demo carries both, so the walk stops inside the demo. The selectors live in `test/RootSelection.hs`, and
[the quality contract](documents/engineering/demo_quality.md) states the rule.

## Governed documents

- Pages under `documents/` follow [the documentation standard](documents/documentation_standards.md). A page
  links only to another governed file, never to the application and never out of this directory, and it never
  cites a phase or a sprint by number.
- The plan under `DEVELOPMENT_PLAN/` follows [the plan standard](DEVELOPMENT_PLAN/development_plan_standards.md).
  Its status table is the only place a status is stated, so an entry document summarizes a status and never
  restates it.
- The two assistant entry documents are one document with two audiences. They agree line for line apart from
  the words that name the audience, so change both together and keep them the same length.

## Gates

Check the governed tree with the common release, from the outer checkout's `quality/` directory (`../quality`
from here), handing it this directory as the root:

```text
cd ../quality && cabal run hostbootstrap-quality -- docs --root <absolute path of this directory>
```

Run the demo's package, root and governance cases from this directory:

```text
cabal test hostbootstrap-demo-test
```

Run the demo suite only when the work calls for it. After a failure, rerun only the failing case, then the
cases left unrun, and confirm once on the final candidate.
