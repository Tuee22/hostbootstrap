# Common development plan policy

The plan constructs the project in numerical order. Each phase names only earlier dependencies and
its gate uses only inputs available in its completed prefix. The plan index and phase file agree on
status. Active work names its owning sprint. A completed sprint records the precise run and clears
its remaining work.

Each phase declares the source inputs, expected observations, prerequisites and gate that establish
closure. Gate evidence records the actual candidate and each completed leg. Changes to a covered
input expire any corresponding deferred proof. Status, remaining work and evidence are progress
records. Changes to the rule, gate, selector, fixtures or oracle carry independent evidence
obligations.

The standalone documentation gate verifies the authored plan and the format and agreement of
progress records. Each implementation gate validates its own resolved inputs and observes its own
effects.

A phase scope is stored as `quality/scopes/<number>.yaml`. It names the phase and release, the
ordered commands as working-directory and argument-vector pairs, the case selectors, mutation
IDs, tool pins, source inputs and oracle files. For example:

```yaml
phase: 1
release: "0.1.0.0"
commands:
  - directory: .
    argv: [cabal, test, initial-controls]
cases: [public-entry-refusal]
mutations: [drop-public-entry-refusal]
tools: [[cabal, "3.16.1.0"]]
inputs: [src]
oracles: [test/PublicEntrySpec.hs]
```

The declared owner, both local standards and the profile participate in the measurement. A source
directory contributes all its authored files, including untracked files. The identity includes the
canonical manifest fields and the file contents at their repository-relative names.
