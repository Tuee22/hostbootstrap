# Demo Operations

**Status**: Authoritative source
**Supersedes**: N/A
**Referenced by**: [documents index](../README.md), [demo quality](../engineering/demo_quality.md)

> **Purpose**: State the commands an operator runs for the demo, in order, what each one leaves behind and how to
> run the demo safely.

## Commands

The demo binary exposes the core's fixed command surface and nothing else, so an operator runs the same verbs the
core documents. The foundation's runbook, `documents/operations/demo_runbook.md` in the checkout that holds the demo,
is the canonical account of the lift chain, the substrates and each acceptance lane. This page states the commands
and their effects and does not restate that runbook.

From the foundation checkout the operator brings the demo up with `poetry run hostbootstrap run --project-root demo project up`, and the live gate runs `poetry run hostbootstrap run --project-root demo test init` followed by `poetry run hostbootstrap run --project-root demo test run --gate worked-demo all`.

The Python bootstrapper builds the binary host-native and runs it. Once the binary is built, the same verbs are
`hostbootstrap-demo project up`, `hostbootstrap-demo test init` and `hostbootstrap-demo test run --gate worked-demo all`.

The whole matrix runs only under a phase gate that the demo declares, and the command line names it. The demo
declares four: `worked-demo`, the baseline on any supported outer host, and `apple-silicon`, `nvidia-gpu` and
`windows-wsl2`, which the acceptance lanes in the foundation's runbook name. Each carries the five compiled cases
below as its roster and prints that roster, its prerequisites and its cost before anything is acquired.

| Command | What it does | What it leaves behind |
|---|---|---|
| `project init` | Writes the root configuration beside the built executable. | The generated `hostbootstrap-demo.dhall` under `.build`, which is the operator's. `project destroy` does not remove it. |
| `project up` | Interprets the lift chain recursively and creates real host infrastructure. It refuses without a preceding `project init`. | The provider guest or direct cluster, the registry and its object store, the chart release, the web service and, where the substrate has a lane, the accelerator daemon. The retained plan that `down` and `destroy` reverse. |
| `project up --dry-run` | Renders the selected step chain without executing a step. | Nothing. It opens no protected authority store and takes no Production mode. |
| `project down` | Runs the retained plan's reverse, child first. | The provider's durable share, the guest alias and its ownership row, and the durable marker. On the VM-backed Apple Silicon and Linux CPU lanes it returns the provider VM's CPU and memory to the host. |
| `project destroy` | Runs the same reverse and, on a VM-backed lane, deletes the provider VM and its disk. | The host durable root and the marker, which live outside that disk, and the operator's configuration. |
| `test init` | Writes the test configuration: the resource budget of the test stack and two message variants. | The operator-owned `.build/hostbootstrap-demo.test.dhall`. |
| `test run <case-id>` | Runs one compiled case under every declared message variant. | A report row for each variant. Each run owns a root `.test_data/<runId>`. |
| `test run --gate <gate-id> all` | Runs every compiled case under every variant, under the named phase gate the demo declares. | A report row for each case and variant. A clean matrix leaves `.test_data` in place and empty. |
| `context inspect`, `context path`, `context show`, `context schema`, `context render` | The read-only context surface: shows the retained context and the schema artifacts. | Nothing. |

## Cases

The compiled case ids are `pristine-bootstrap`, `web-build`, `e2e-tabs`, `registry-persistence` and
`durable-readback`. They are Haskell code and are not defined by the test configuration, which declares only the
resource budget and the message variants. The first four assert once. `durable-readback` asserts across a restart:
its first half writes and reads the marker, the engine reverses the stack and brings it up again within the same
run, and its second half reads the same bytes.

| Case id | Observes |
|---|---|
| `pristine-bootstrap` | the provider, bootstrap and build path |
| `web-build` | the image's code check and the web bundle |
| `e2e-tabs` | the single-page application, the API and the accelerator behavior, closed into one receipt per journey, variant and engine against the service's own request journal |
| `registry-persistence` | the registry's data across the recreation of its pod |
| `durable-readback` | the web write and read of the exact marker through the plan-owned durable root, across the engine's reverse and second bring-up within one run |

The routes and the state these cases observe are listed in [the service contract](../architecture/demo_service.md).
A run reports one row for each selected case and variant. The generated configuration declares two variants, so
`test run --gate <gate-id> all` reports ten rows with four bring-ups and four destroys, and a clean matrix reports `10/10 passed`.

## Safe Operation

- Run the live gate on a disposable host. It creates real host infrastructure, and the pristine run starts from a
  demo directory that holds no `.build`, no `.hostbootstrap`, no generated `hostbootstrap-demo.dhall` and no
  `.test_data`.
- Two refusals in the sequence are the design working. `project up` refuses when no `project init` preceded it,
  because it has no sibling configuration to admit. The test harness refuses every case while the generated
  production configuration is still on disk, so that file is removed between the production sequence and
  `test init`.
- A failed `project up` unwinds the work it reached, in child-first order, and reports anything it left unsettled.
  It keeps its consumed reservation, so a second `project up` refuses. Correct the reported mismatch, run
  `project down` or `project destroy`, and then start a fresh `project up`.
- Write every removal as an absolute path in a command with no `cd`, and glob at most one path segment, so the
  target resolves before any shell expands it.
- Leave the durable root to the engine. The marker and the registry's data are state the cases read back, and a
  hand edit makes a later read observe the operator rather than the service.
