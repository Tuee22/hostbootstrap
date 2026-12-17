# Cross-project policy survey

**Status**: Supporting reference
**Supersedes**: The standalone refactor proposal
**Referenced by**: [migration guide](project_migration.md), [documentation standards](../documentation_standards.md)

> **Purpose**: Preserve the source-inspection observations behind the common governance policy.

The survey covered the live working trees of the foundation and seven prospective consumers. It compared entry
documents, both standards where present, phase gates, Cabal or other package layouts, checker source, test entry
points, and representative fixtures or browser cases. All eight have `documents/documentation_standards.md`.
Seven have `DEVELOPMENT_PLAN/development_plan_standards.md` and tracked Haskell source. The eighth has a single
root development plan and a Python/TypeScript application. Its browser and migration experience is relevant even
without a Cabal package. These are source-inspection findings. A documented target or a dated receipt was not
counted as a fresh execution.

| Surveyed implementation | Practice worth adopting | Design implication |
| --- | --- | --- |
| Foundation with a separate Cabal core, Python bootstrapper and worked consumer | The documentation validator checks status harmony, backward dependencies, identifiers, links, evidence coverage and deliberately broken miniature repositories. Style checks already enter through the builder. | Extract its reusable rules. Supply its hard-coded package roots, host contracts and identifier exceptions through an explicit foundation profile. |
| Haskell infrastructure CLI with a reviewed mutation catalog | A mutation is bound to a source change, a test path and the assertion expected to fail. The classifier distinguishes build failure, isolation and test outcomes. | Require a green original and an independently observed intended failure in an isolated, built variant. Keep live acceptance on the unmodified application. |
| Python launcher with native Haskell components | The gate design assigns cases and mutants to owners, compares collected and executed identities, and reserves the verdict for a supervising process. Its testing-cost method repairs one failing node before continuing. | Take the identity checks and repair procedure. Make the selection for closure depend on the phase contract, so a routine check never becomes implicit permission to run everything. |
| Haskell infrastructure library with a document linter and mutation driver | A positive documentation tree plus declarative edits tests individual rule IDs. The native mutation driver distinguishes timeouts, invalid builds and surviving variants. The doctrine separates closure sets from the full inventory. | Require both accepting and refusing fixtures per rule, bounded runs and explicit closure selection. Platform-specific process supervision belongs behind a native adapter. |
| Routed service with multiple accelerator environments | Its browser tests exercise login, user isolation, WebSocket errors, uploads and real service outcomes. Its validation doctrine assigns independently failing groups to the phase that introduced them. | Use a service and journey inventory with explicit dependencies. A broken later browser group cannot suppress an earlier producer's verdict. |
| Multi-backend workload with a browser result reporter | A CommonMark-based checker resolves headings and canonical owners. The browser reporter binds results to catalog rows, workload identity and run identity. Its validation doctrine distinguishes target campaign behavior from implemented capabilities. | Compare planned, collected and finished rows. Keep large reports and generated attestations outside Git. Publish narrow, human-authored closure summaries. |
| Multi-language Haskell CLI with native backends | Its check-code entry delegates to a lint aggregate. Its testing policy uses semantic parity and temporary test data so a clean checkout can run without generated transcripts. It also illustrates the cost of a separate, copied CLI doctrine. | Keep semantic oracles and native-backend extensions. Depend on a released policy and typed extension surface for shared behavior. |
| Web application with a single plan and several language runners | End-to-end cases exercise operator tutorials, user roles, session expiry, multi-tab updates and cleanup. Its general code checker also invokes formatters that can edit files. | Admit a single-plan starting point for migration. Require read-only checks and an explicit edit/format action. Keep browser assertions at the user boundary. |

The adopted rules live in the [documentation standard](../documentation_standards.md), [plan standard](../../DEVELOPMENT_PLAN/development_plan_standards.md), [Haskell quality policy](haskell_quality.md) and [evidence standard](gate_evidence.md).
