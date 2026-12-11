# Code-check doctrine

**Status**: Authoritative source
**Supersedes**: N/A
**Referenced by**: [../README.md](../README.md), [../documentation_standards.md](../documentation_standards.md), [base_image.md](base_image.md), [build_release.md](build_release.md), [derived_dockerfile.md](derived_dockerfile.md), [derived_project_standards.md](derived_project_standards.md), [../languages/haskell.md](../languages/haskell.md), [../languages/python.md](../languages/python.md), [testing.md](testing.md)

> **Purpose**: State the rule that every image build, base or derived, gates on the applicable canonical
> source checks.

## TL;DR

- Base publication requires Python checks and tests, core Haskell style checks, and core Cabal
  builds and tests before Docker. The worked demo owns its source and build checks.
- Derived images invoke the project binary's project-owned `check-code` body.
- The style contract is committed: [`fourmolu.yaml`](../../fourmolu.yaml) and
  [`.hlint.yaml`](../../.hlint.yaml) at the repository root. The host source gate, the base image's
  in-build smoke, and the demo's derived `check-code` read them.
- This page is the canonical home for where `fourmolu` and `hlint` run:
  [Where the style tools run](#where-the-style-tools-run). The host static gate runs neither.

Code quality is a **build-time guardrail**, distinct from behavioral tests. Every image this repo
produces fails its build if the applicable canonical source check fails.

This is one leg of a larger picture. The **host static gate** — the four legs spelled once in
[development_plan_standards.md § JJ](../../DEVELOPMENT_PLAN/development_plan_standards.md#jj-host-portable-static-gate-and-test-harness),
which run host-native on every supported outer host — is the complete-checkout behavioral gate.
An individual phase's gate names the inputs and checks it owns. See [testing](testing.md#gate-kinds).

## The committed style contract

Two files at the repository root fix the configurable options of the style tools. They do not fix the
tools themselves: `fourmolu` and `hlint` are installed unpinned and roll with the base image (see
[languages/haskell.md](../languages/haskell.md) and
[development_plan_standards.md § FF](../../DEVELOPMENT_PLAN/development_plan_standards.md#ff-rolling-base-selection-and-native-compatibility)), so a tool
upgrade that changes formatting or adds a default hint can still change the verdict with no repository
change.

The [Haskell core scaffolding phase](../../DEVELOPMENT_PLAN/phase-2-haskell-core-scaffolding.md)
establishes this contract. Authors can run both tools against their phase's source from the repository
root with compatible host installs. This check uses the committed configuration directly and can run
before a base image or worked consumer exists.

- [`fourmolu.yaml`](../../fourmolu.yaml) writes out every formatter setting, including the ones that
  agree with the tool's current defaults, so an upgrade that changes the default of a listed setting does
  not change that setting here. The values are the ones the existing sources already agreed with most
  closely, measured rather than chosen.
- [`.hlint.yaml`](../../.hlint.yaml) keeps hlint's default rule set and names, family by family, every
  hint the library's own conventions decline — positional elimination of a sum's fields, `data` rather
  than `newtype` for a phantom-indexed opaque value, named arguments rather than eta reduction, explicit
  ASCII ranges rather than a `Data.Char` classifier, and explicit spellings rather than combinator ones.
  A finding outside those families is a new one, and fails.

The two tools find those files from different starting points. `fourmolu` searches upward from the
directory of the first path it is given; `hlint` searches upward from its working directory and then
the home directory, and never looks at where the paths it is given sit. A run reads the committed files
only when they sit at or above both starting points. The table below says, for each place the tools
check sources, whether that holds.

## Where the style tools run

The table lists the automated image-build checks. The host static gate is not one of them:
its Python `check_code` leg runs `ruff`, `black`, and `mypy`, and its Cabal legs build and test. The
publication's [compatibility smoke](base_image.md#republishing) also starts both tools, but only with
`--version`, and reads no sources.

| Where | Driven by | Sources read | Style files read |
|---|---|---|---|
| Base source preflight on the maintainer's host | `base build` or `base build-and-push` in [`hostbootstrap/cli.py`](../../hostbootstrap/cli.py) | Formatter covers every core Cabal source root, including `provider-live`, with the named CPP exceptions below. Linter covers the core libraries and app. | Committed root files |
| Derived image build | the `RUN` step that invokes `<project> check-code` | The project's own roots. The demo formats `app`, `src`, and `test` and lints `app` and `src` before a warning-clean build. | The [demo Dockerfile](../../demo/docker/Dockerfile) copies both files to `/workspace` and runs `check-code` from `/workspace/demo`. |
| Base image build | the smoke `RUN` step in [`docker/basecontainer.Dockerfile`](../../docker/basecontainer.Dockerfile) | Warm-store samples `core/app` and `daemon/app` | The Dockerfile copies both files to `/opt/basecontainer/haskell-deps` before the smoke. |

The repository source gate needs both tools on the maintainer's `PATH`, at versions compatible with the
pinned GHC. Its style gates run after the Python checks and tests and before the Cabal legs, so a style
regression fails before any full Haskell build, and each gate names the root it read.

The formatter cannot read modules where a CPP branch splits a declaration. The gate names those
modules individually in `_FORMATTER_UNREADABLE` in [`hostbootstrap/cli.py`](../../hostbootstrap/cli.py).
HLint still reads library modules under its source roots. The committed lint config accounts for
duplicate imports that appear in mutually exclusive CPP branches.

## The rule

Every image build, base or derived, MUST gate completion on its applicable
canonical source checks: for a derived image, the project binary's
`check-code`; for the base, the host source gate followed by the in-image tool
smoke. If a check exits non-zero, the image build exits non-zero. No image is
produced.

This applies in two places:

| Image | Where the check runs | Command |
|---|---|---|
| Base | Host preflight + Dockerfile smoke | Python checks/tests, core `fourmolu` and `hlint`, and core Cabal build/tests with `-Werror`, then an in-image Haskell-tool smoke |
| Derived | Dockerfile RUN step | `<project> check-code` — the inherited core verb whose body is project-defined |

## Base image

The base image has two complementary checks:

* **Host preflight.** Building a base tag runs Python checks/tests, core Haskell style checks, and the
  core Cabal build and tests with `-Werror` before Docker. The Haskell tests include governed
  documentation validation. The publication workflow supplies a separate compatibility consumer.
  The worked-demo gate runs the demo source checks and Cabal tests.
* **In-Dockerfile smoke.** After the warm Cabal store is built (the base bakes
  **no** `hostbootstrap` binary — see [base_image.md](base_image.md)), a single
  `RUN` step verifies that `fourmolu` and `hlint` actually start (catching install
  regressions) and runs them against the warm-store sample sources at
  [`core/warm-deps/core/app/`](../../core/warm-deps/core/app/) and
  [`core/warm-deps/daemon/app/`](../../core/warm-deps/daemon/app/)
  (catching sample drift). It reads both committed style files from the warm-store project root.

The in-Dockerfile smoke cannot substitute for testing the repository's Haskell sources; both layers are
required. See [build and release](build_release.md).

## Derived images

Every derived project that inherits `FROM ${BASE_IMAGE}` MUST add a single
`RUN` step that invokes its project's canonical code-check command. The step
runs:

* **After** the coordinator-selected authenticated builder and its image-build
  config are installed under `/usr/local/libexec/`. The runtime entrypoint
  `/usr/local/bin/<project>` is still absent at this point; it is materialized
  only in the final layer.
* **Before** the source build and any expensive downstream work (PGO, BOLT,
  foreign-backend compilation, large data ingestion).

[derived_dockerfile.md](derived_dockerfile.md#the-reference-shape) is canonical for the full ordering
and the three secret mounts the step carries.

The point of "before expensive work" is fail-fast latency. A style violation
should abort the image build before a multi-minute PGO/BOLT pipeline starts.

## Why "fail-fast guardrail", not "test"

Code-check enforces **shape**: formatting, lint rules, custom forbidden
patterns, type-correctness. Tests enforce **behavior**.

Both must pass, but they live at different layers and have different cost
profiles. A check-code body runs its formatter and linter first, so a style
violation fails in seconds; its type-correct leg is a full warning-clean Cabal
build, which costs a build and is only as reproducible as dependency
resolution, because a cache miss resolves and downloads online. Running it
during image build shifts enforcement earlier and removes a class of "the
container built but is broken" outcomes. Tests run through the project binary (`<project> test run all` and
equivalents) — they verify the runtime, not the source. Container images expose
the project binary through a tini-wrapped `ENTRYPOINT`, so the binary receives
project arguments rather than a raw container command.

For a conforming derived project, the container image is the canonical artifact: if it exists, the
project-defined source gate passed during its build. For a base publication, the host-side repository
source gate precedes the Docker build.

## Current Status

The publisher's preflight runs the Python checks and tests, the core Fourmolu and HLint gates, and the core
Cabal build and tests, in that order and before any Docker build. It reads no consumer source, so an unrelated
consumer with a formatting error does not change what it runs. The core style gates cover every core Cabal source
root and `provider-live`; a source the formatter cannot parse is named in the publisher's exclusions rather than
skipped silently. The [base-image and warm-store phase](../../DEVELOPMENT_PLAN/phase-23-base-image-and-warm-store.md)
owns the preflight boundary and publication evidence. Source conformance belongs to the phases that own the checked
declarations, including the [worked demo](../../DEVELOPMENT_PLAN/phase-24-worked-demo.md) for its own files.

## Validation

- `PortabilitySpec` checks package-declared warning flags and imports for every component and rejects
  warning overrides and module options pragmas, including suite and provider-live sources. These
  structural checks run in the host static gate; the formatter and linter retain the execution sites
  listed above.
- The publication boundary cases belong in `tests/python_floor/test_cli.py`. Exercise the preflight in a fixture
  with only Python and core sources and in one with a failing unrelated demo. Core formatting and
  Cabal failures still stop publication before Docker in both fixtures. The worked demo exercises
  its own Cabal and derived-image checks.
- `demo/test/CommandsSpec.hs` case "the Direct derived build uses only the authenticated BuildKit
  channel" pins the derived Dockerfile's stage order: the style-file copies, the authenticated builder
  install, the authenticated `check-code`, then the source build and the final materialization.
- The base smoke is the `RUN` step in
  [`docker/basecontainer.Dockerfile`](../../docker/basecontainer.Dockerfile) itself; a base build fails
  when it fails.

## WRONG vs RIGHT

> **WRONG**
>
> Project `docker/Dockerfile`:
>
> ```dockerfile
> FROM ${BASE_IMAGE}
> COPY . /workspace/proj
> RUN cabal build --enable-tests all && test -s "$(cabal list-bin exe:proj)"
> RUN proj build native-backend
> ```
>
> No code-check anywhere. A container can be produced from source that fails
> `proj check-code`. Style violations only surface when someone manually runs
> the code-check gate — possibly never, in CI shortcuts.
>
> **RIGHT**
>
> The [reference shape](derived_dockerfile.md#the-reference-shape) in
> [derived_dockerfile.md](derived_dockerfile.md), which the
> [demo Dockerfile](../../demo/docker/Dockerfile) realizes. In order: copy the
> sources and the committed style files; install the coordinator-selected
> authenticated builder and its image-build config under `/usr/local/libexec/`;
> run `/usr/local/libexec/<project> check-code` with the three image-build
> secrets mounted; build the sources warning-clean; do the expensive backend
> work; and in the final layer materialize the authenticated builder bytes as
> the runtime entrypoint `/usr/local/bin/<project>` and remove the build-only
> authority.
>
> Code-check precedes both the source build and the expensive backend
> compilation. A formatting regression fails the image build before either
> starts, never burns the PGO budget, and never reaches Docker Hub. This page
> carries no copy of the skeleton, so the two cannot drift.

## What counts as the "canonical code-check" command

* **A `check-code` subcommand on the project binary.** `check-code` is a **core
  verb**: every binary inherits it from the `hostbootstrap-core` command tree, and
  its **body comes from the project's `ProjectSpec`**. The verb is the single
  fail-fast image-build gate; the project fills in the checks it should run
  (`fourmolu --mode check`, `hlint`, custom file-level checks, doc-drift checks).
  A derived project has no silent default check body: if it calls
  `runHostBootstrapCLI`, it must supply the action. The bare core binary uses the
  separate `runBareHostBootstrapCLI` entrypoint and is the only binary whose
  `check-code` intentionally reports no project checks. The base image has no
  project binary and so no `check-code`; it gates through the host source gate
  and the in-image tool smoke (see "Base image"), because the full
  `hostbootstrap` source tree is not copied into the base image.
* **Preconditions.** The verb first validates the sibling `<project>.dhall`
  beside the binary and refuses without it. In the image-build container
  context it also refuses unless the three `hostbootstrap-build-*` secrets
  (channel, verification, coordinator) are mounted for that `RUN` step and
  authenticate the builder; elsewhere it runs the project body directly. See
  [the check-code gate](derived_dockerfile.md#the-check-code-gate).
* **Multi-language projects.** A project's `check-code` body dispatches its
  per-language checks (the foreign-backend formatters/linters) in sequence and
  fails on any. The core verb supplies the inherited entrypoint and the fail-fast
  contract; the project supplies what runs inside it.

A project should expose **one** canonical entrypoint — its binary's `check-code`
subcommand — and the Dockerfile invokes that one. If you find yourself listing
five `RUN` steps for individual tools, fold them into `<project> check-code`
instead.

## See also

* [base_image.md](base_image.md) — Dockerfile rules (POSIX sh, no pipes, no
  buildx) that the code-check `RUN` step must also follow
* [derived_project_standards.md](derived_project_standards.md) — full rule
  set for derived projects
* [derived_dockerfile.md](derived_dockerfile.md) — the reference derived
  Dockerfile, including the authenticated `check-code` step and its secret mounts
* [testing.md](testing.md) — the gate kinds, including the host static gate,
  which runs neither style tool
* [languages/haskell.md](../languages/haskell.md) — how fourmolu and hlint are
  installed (rolling, unpinned) and where the binaries live in the base image
