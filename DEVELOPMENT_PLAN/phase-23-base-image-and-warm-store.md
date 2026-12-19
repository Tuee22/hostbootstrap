# Phase 23 — Base image publication and the opportunistic warm store

**Status**: Done
**Depends on**: Phase 22 (service runtime)
**Substrates**: linux-cpu
**Gate**: `poetry run hostbootstrap base build-and-push` for the affected native rolling tags of the amd64
architecture on `linux-cpu`, on the one x86_64 machine that runs it (the `linux/cuda` gate hardware, § II).
Complete the Python and core Haskell source preflight, current-compatible resolution,
native build, local compatibility consumer smoke, push, pull, and smoke against the pulled digest.
Include the shared quality release and source manifest in preflight and prove them in both compatibility smokes.
**Gate kind**: deferred
**Gate evidence**: 2026-12-18 ; matt-caledon-desktop (native x86_64 Ubuntu 24.04.5 LTS, Linux 7.0.0-44-generic, Docker 29.10.1, GHC 9.12.4, Cabal 3.16.1.0) ; `poetry run hostbootstrap base build-and-push --arch amd64 --sequential` (source preflight, then for the cpu and cuda flavors in turn the build, local compatibility smoke, push, pull, and smoke against the pulled digests docker.io/tuee22/hostbootstrap@sha256:31918a62f615d952d561d6c80cebbd79c0de7d02c7ff94539aaad71a4d4c2f08 and docker.io/tuee22/hostbootstrap@sha256:62253227a2078a18b45f0dcd1a435fc2aeb50c8867c8665b3dfac8e55bed063b) ; pass ; covers 3a3b4571c487d7423cea963bb3899f126aa6e6b11a579e8691007caa826f2a88
**Evidence covers**: `quality/scopes/23.yaml` `fourmolu.yaml` `.hlint.yaml` `.dockerignore` `docker/basecontainer.Dockerfile` `docker/compatibility-smoke.Dockerfile`
`core/warm-deps` `hostbootstrap/base_image.py` `hostbootstrap/cli.py`
`hostbootstrap/docker_ops.py` `hostbootstrap/source_census.py`

> **Purpose**: Publish a rolling, native-architecture base image whose warm Cabal store is an opportunistic
> cache, and prove a real consumer builds against the pulled tag.

## Phase Objective

Derived projects build `FROM` a published rolling tag, so that tag is the source of truth and the repository
must not drift from it. Publication is therefore a full pipeline rather than a build: discover the current
compatible upstream versions, build host-native for the publishing architecture, pass the complete gate, push
the rolling tag, pull it back, and smoke the publication-owned compatibility consumer against the pulled image. The
required inputs are available at this phase. The worked demo owns its adoption of the published base
and its own source, build, and live checks.

**The architecture boundary.** A native publication runs on the machine that carries its architecture (§ FF),
and a phase's gate runs on one machine (§ II). This phase therefore owns the publisher contract that each
architecture's run executes, and it owns the amd64 publication: it publishes and qualifies the cpu and cuda amd64
rolling tags on the one x86_64 machine that runs its gate. The publisher refuses a request whose architecture is
not the architecture of both the host and the Docker engine, so no emulated or remote engine can publish the
arm64 tag from that machine. The arm64 run happens on the arm64 machine, the Apple Silicon Mac, so publishing and
qualifying the arm64 rolling tag belong to the
[Apple Silicon acceptance phase](phase-26-apple-silicon-substrate.md), and no gate command of this phase
requires that machine.

The warm Cabal store inside the image is a cache and nothing more. A miss resolves and builds normally — see
[rationale.md](rationale.md).

## Sprints

### Sprint 23.1: Native rolling publication [Done]

**Status**: Done
**Implementation**: `docker/basecontainer.Dockerfile`, `hostbootstrap/base_image.py`,
`hostbootstrap/docker_ops.py`, `hostbootstrap/cli.py`, `.dockerignore`, `tests/python_floor/test_cli.py`,
`tests/test_base_image.py`, `tests/test_docker_ops.py`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/base_image.md`, `documents/engineering/build_release.md`

#### Objective

One command, host-native, fully gated.

#### Deliverables

- `hostbootstrap base build-and-push --flavor <f> --arch <a>` is the canonical command: plain single-architecture
  `docker build` plus `docker push`, host-native, no buildx.
- The published tag is rolling: `basecontainer-<flavor>-<arch>`. A recorded digest identifies one publication but
  is not a locked-input or consumer-pinning contract.
- The requested architecture is validated against both the host and the Docker engine before publishing
  (`_validate_native_architecture` in `hostbootstrap/cli.py`), so an image cannot be pushed under the wrong
  architecture tag, including from an emulated or remote engine whose architecture differs from the host's.
- Publication runs the complete Python and Haskell gate first; a failing gate does not publish.
- A rebuild intentionally discovers current compatible upstream versions; it does not replay a committed input
  lock. The CUDA parent is the newest `cudnn-devel-ubuntu24.04` tag by numeric (major, minor, patch) order
  that carries the requested architecture.
- The base build's context is the repository root, and Docker anchors `.dockerignore` patterns to that root,
  so every build-state entry is written `**/`-prefixed and excludes nested build state (`core/dist-newstyle/`,
  `demo/dist-newstyle/`, `demo/.data/`, `demo/.build/`, nested `.hostbootstrap/`, Harness `.test_data/` run
  roots, and a `cabal.project.freeze` under `core/` or `demo/`), not only the copy at the root.

#### Validation

`hostbootstrap.test_all` covers the command shape, the architecture validation, and the gate ordering. Dated
evidence: a published rolling tag pulled and smoked against the real consumer on linux-cpu.

The sprint closes when these cases exist and pass under `poetry run python -m hostbootstrap.check_code` and
`poetry run python -m hostbootstrap.test_all` (coverage at 100%):

- `tests/python_floor/test_cli.py::test_native_architecture_requires_request_host_and_engine_match` also asserts that
  requested = host = `Arch.AMD64` with the engine stubbed to `Arch.ARM64` raises `click.ClickException`
  matching `must be native`.
- A `tests/test_base_image.py` case gives one architecture several candidates — an older tag listed first,
  plus a `12.9.x` and a `12.10.x` tag — and asserts `resolve_cuda_base_image` returns the `12.10.x` tag, so
  dropping the sort, sorting ascending, or sorting lexically each fails it.
- `tests/test_docker_ops.py::test_build_command_minimal_no_pull_no_target` asserts
  `cmd[-3:] == ("--file", "D", ".")` instead of the disjunctive tail check.
- A `tests/test_base_image.py` case reads the root `.dockerignore` and asserts each of `**/dist-newstyle/`,
  `**/.data/`, `**/.build/`, `**/.hostbootstrap/`, `**/.test_data/` and `**/cabal.project.freeze` is
  present and that no root-only spelling of those entries remains.

Closing evidence, 2026-11-09, native Windows 11 Pro 10.0.26300 (Python 3.14.3, Poetry 2.4.1, GHC 9.12.4):
the root `.dockerignore` carries `**/dist-newstyle/`, `**/.data/`, `**/.build/`, `**/.hostbootstrap/`,
`**/.test_data/`, and `**/cabal.project.freeze` with a comment that Docker patterns are context-root-anchored unlike
`.gitignore`, and no root-only spelling of them remains (`test_dockerignore_excludes_build_state_at_every_depth`).
`test_native_architecture_requires_request_host_and_engine_match` also asserts that request and host both `amd64`
with an `arm64` engine raises `must be native`; `test_resolve_cuda_picks_the_newest_numeric_version_not_the_first_or_lexical`
selects `12.10.0` over `12.9.x` and an older first-listed tag; and
`test_build_command_minimal_no_pull_no_target` asserts `cmd[-3:] == ("--file", "D", ".")`.
`poetry run python -m hostbootstrap.check_code` passes and `poetry run python -m hostbootstrap.test_all` passes
(379 tests, coverage 100%). The `demo/` leg `cabal test all` ran the changed `.dockerignore` through
`demo/test/CommandsSpec.hs`.

#### Remaining Work

None.

### Sprint 23.2: Publish → pull → real-consumer smoke [Done]

**Status**: Done
**Implementation**: `hostbootstrap/base_image.py`, `hostbootstrap/cli.py`, `hostbootstrap/docker_ops.py`, `docker/`,
`tests/test_base_image.py`, `tests/python_floor/test_cli.py`, `tests/test_docker_ops.py`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/base_image.md`

#### Objective

Prove the published tag is the one consumers get.

#### Deliverables

- Before pushing, the workflow resolves the newly built image's local `sha256:...` ID and a cold
  compatibility-consumer build uses that immutable ID; a consumer failure therefore refuses before registry
  mutation. The rolling tag is deliberately not used here because BuildKit can resolve a registry-backed tag
  from the registry even without `--pull`; the pre-publish smoke uses the classic builder so the daemon-local
  ID cannot be reinterpreted as a registry repository. The post-publish digest smoke remains a BuildKit build.
- After pushing, the tag is **pulled** and a real consumer project is built against the pulled image, so the
  evidence is about the published artifact rather than a local layer cache.
- Building the base locally and testing a derived project against the un-republished local image is not
  substitute evidence, because it hides drift between the repository and the registry.
- When the base Dockerfile or the warm-store inputs change, the affected tag must be rebuilt, republished, and
  pulled before any derived evidence counts.
- The pulled digest (`parse_digest_reference` in `hostbootstrap/docker_ops.py`) is exactly one `RepoDigests`
  string entry of the expected repository whose digest is `sha256:` followed by exactly 64 lowercase hex
  characters. `docker.io/` and `index.docker.io/` prefixes are elided before the repository comparison, and
  a reference with no `:tag` part (`localhost:5000/repo`) names its whole self as the repository.
- The compatibility consumer uses the base and its own synthesized package.

#### Validation

The smoke build against the pulled tag is the gate. Dated evidence is recorded with the publication.

The sprint closes when these cases exist and pass under `poetry run python -m hostbootstrap.check_code` and
`poetry run python -m hostbootstrap.test_all` (coverage at 100%):

- `tests/test_docker_ops.py` cases for `parse_digest_reference`: a matching-repository entry with a 63-character
  digest and one with 64 non-hex characters (`"g" * 64`) each raise `RuntimeError` matching `exactly one`; a
  non-string entry beside the expected one (`[5, "<expected>"]`) returns the expected reference; an
  `index.docker.io/tuee22/hostbootstrap@sha256:<64 hex>` entry normalizes to the `docker.io/` reference; and the
  tag `localhost:5000/repo` with the entry `localhost:5000/repo@sha256:<64 hex>` returns that entry.

Closing evidence, 2026-11-09, native Windows 11 Pro 10.0.26300 (Python 3.14.3, Poetry 2.4.1):
`parse_digest_reference` now requires `re.fullmatch(r"[0-9a-f]{64}", ...)` on the digest part, and
`tests/test_docker_ops.py` asserts a 63-character, a non-hex, an uppercase, and a 65-character digest each raise
`RuntimeError` matching `exactly one`, a non-string entry beside the expected one, the `index.docker.io/`
normalization, and a `localhost:5000/repo` repository keeping its registry port.
`tests/test_base_image.py::test_python_owns_no_demo_path` is now an `ast` check of every string constant, with the
`cli.py` formatter-root, linter-root and `_quality_gates` allow-list, and
`test_demo_path_check_refuses_a_segment_spelling` refuses `context / "demo" / "docker" / "Dockerfile"`, a
`("demo", "docker")` tuple, `"demo/docker/..."`, and `"build/demo/..."`.
`poetry run python -m hostbootstrap.check_code` passes and `poetry run python -m hostbootstrap.test_all` passes
(377 tests, coverage 100%).

#### Remaining Work

None.

### Sprint 23.3: The opportunistic warm store [Done]

**Status**: Done
**Implementation**: `core/warm-deps/`, `core/cabal.project`, `tests/test_base_image.py`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/warm_store.md`, `documents/engineering/cabal_layout.md`

#### Objective

Broad best-effort population, graceful misses.

#### Deliverables

- The warm store is populated broadly from the shared dependency set. The core manifest
  (`core/warm-deps/core/basecontainer-core-deps.cabal`) lists every direct non-boot, non-internal dependency of
  `hostbootstrap-core`, `crypton` included, so the core closure is warm by listing rather than by a transitive
  path.
- Consumers use the same host-compatible `cabal.project` inside and outside containers. There is no
  container-only project file and no base-owned freeze import, because the store is a cache and not a solver API.
- A cache miss resolves and builds online without failing the build.
- Top-level options in a `cabal.project` (`optimization`, `tests`, `benchmarks`, `shared`) reach only that
  project's local packages. `core/warm-deps/warm-store.config` therefore shapes the two stub packages and the
  solver plan, `core/cabal.project`'s `optimization: 2` shapes `hostbootstrap-core`, and store dependencies on
  both sides take Cabal's per-package defaults; the comments in both files say exactly that and claim no
  dependency-level alignment.
- The manifest descriptions state how each package reaches the store: `http-client` and `http-client-tls` reach
  the core closure transitively through `dhall`, and are not listed in the core manifest.
- `core/warm-deps/patches/README.md` carries the governed metadata block and states that nothing applies a file
  placed there: a patch takes effect only as a vendored package directory named in `core/warm-deps/cabal.project`
  `packages:`, which the Dockerfile's existing `COPY core/warm-deps/` carries into the build.

#### Validation

The publication's compatibility consumer resolves with a dependency absent from the warm store.
Its dry-run plan may name packages that need a download or build. The worked demo owns its own
build against the published base.

The sprint closes when a `tests/test_base_image.py` case parses every `build-depends` of
`core/hostbootstrap-core/hostbootstrap-core.cabal`, drops boot packages, `Win32` and `hostbootstrap-core`
internal libraries, and asserts each remaining package name appears in the core manifest's `build-depends`;
`poetry run python -m hostbootstrap.check_code` and
`poetry run python -m hostbootstrap.test_all` pass; and, because the manifest is a warm-store input, the
affected base tags are rebuilt, republished and pulled through this phase's gate.

On 2026-12-03 `poetry run hostbootstrap base build-and-push --arch amd64 --sequential` passed its complete source preflight (core suite 5,863 tests, formatter, linter) and republished the amd64 tags, pulled as `docker.io/tuee22/hostbootstrap@sha256:a70297895c59d479cb9cdd74450bbdc499217d4e1b2e545cef45c2c315e5b18f` (cpu) and `docker.io/tuee22/hostbootstrap@sha256:57a0985e004b02ee0f55b7afcb4e65917cd82c1187b8a5d9127848d43658f342` (cuda). The arm64 tags have no native host in this session and are not published from this machine. Against the pulled cpu digest, `cabal build all` from `demo/` built and linked against the warm store and against a cold store (`CABAL_DIR` on an empty directory after `cabal update`), each exiting 0. `check_code` passed and `test_all` passed 384 cases.

#### Remaining Work

None.

### Sprint 23.4: The publish, pull, and consumer smoke run [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Record the dated publish, pull, and real-consumer compatibility smoke on linux-cpu.

#### Deliverables

- one dated run naming the published tag, the pulled digest, and the consumer build that verified it.

#### Validation

On 2026-09-09, the repository-local Python bootstrapper completed the canonical pipeline on native
x86_64 Ubuntu 24.04.4 LTS with Docker 29.7.1. The complete Python/core/demo source preflight passed,
then the CPU image built with the current compatible selections: GHC 9.10.3, Cabal 3.16.1.0,
Fourmolu 0.19.0.1, HLint 3.10, Go 1.27.1, Node 24.21.0, npm 12.0.2, PureScript 0.15.16,
kind 0.33.0, kubectl 1.37.0, Helm 4.2.4, Pulumi 3.261.0, Rust 1.98.1, and Poetry 2.4.3.

The pre-publication compatibility consumer built with the classic builder against immutable local image
ID `sha256:e46fb5699af246dc631704cd9bba5020776a7e96fbba1f4c450b5b9971ffb9d5`. It observed GHC,
Cabal, `CABAL_DIR`, and `/opt/basecontainer/haskell-deps`, and its `cabal build --dry-run all`, which the
smoke of that date ran over the warm-store project at `/opt/basecontainer/haskell-deps` itself, resolved
`Up to date`. The smoke Sprint 23.8 owns resolves a synthesized consumer package instead, so its plan always
lists at least that local package as requiring a build. Only after that pass did the workflow push
`docker.io/tuee22/hostbootstrap:basecontainer-cpu-amd64`.

The push reported digest `sha256:e46fb5699af246dc631704cd9bba5020776a7e96fbba1f4c450b5b9971ffb9d5`.
The workflow pulled that tag, resolved the same repository digest, and cold-built the compatibility
consumer with BuildKit against the exact digest. The published-artifact smoke again observed GHC 9.10.3,
Cabal 3.16.1.0, the warm store, and an `Up to date` inherited-store resolution.

#### Remaining Work

None.

### Sprint 23.5: The base sample uses the committed style contract [Done]

**Status**: Done
**Implementation**: `docker/basecontainer.Dockerfile`, `tests/test_base_image.py`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/code_check_doctrine.md`, `documents/engineering/base_image.md`

#### Objective

Check the warm-store samples with the style contract from the
[Haskell core scaffolding phase](phase-2-haskell-core-scaffolding.md).

#### Deliverables

- The Dockerfile copies both style files to the warm-store project root before running Fourmolu
  and HLint on the two warm-store samples.
- The image build checks the rolling tool installations and the sample sources together.

#### Validation

`tests/test_base_image.py` checks that both style files are copied into the warm-store root before
the sample formatter check. On 2026-12-03 both amd64 publications passed that check with
Fourmolu 0.19.0.1 and HLint 3.10.

#### Remaining Work

None.

### Sprint 23.6: The publisher checks the core Haskell sources [Done]

**Status**: Done
**Implementation**: `hostbootstrap/cli.py`, `tests/python_floor/test_cli.py`, `tests/test_base_image.py`
**Substrates**: none
**Contracts checked**: `documents/engineering/code_check_doctrine.md`, `documents/engineering/build_release.md`

#### Objective

Apply the committed Haskell style contract to the core inputs of the base publisher.

#### Deliverables

- Fourmolu checks each core Cabal source root, including `provider-live`, with named exclusions
  for modules the formatter cannot parse. HLint checks core library and application roots.
- The source checks report the failing tool and core root before any image build.
- The tests derive formatter coverage from the core Cabal source directories and check that the
  publisher's style selection is the same with a later consumer present or absent.

#### Validation

`tests/python_floor/test_cli.py` checks core root coverage, named CPP exclusions, and ordering before Cabal.
Exercise both a fixture with only core Haskell inputs and one with an unrelated consumer containing
a formatter error. The publisher schedules the same core checks in both runs, and a core
formatting failure still stops the workflow. Run the Python checks and full Python suite.

On 2026-12-06 the complete-checkout publisher stopped at its core formatter check. Fourmolu 0.19.0.1
also found source differences. HLint 3.10 reported findings in the core Registry, Handoff Receiver,
Lifecycle Mode, and Lifecycle Recovery modules. These findings identify source-owner work under § R.
The check reported differences without editing the source.

On 2026-12-07 the publisher's formatter and linter roots named core roots only and the path guard
`test_python_owns_no_demo_path` in `tests/test_base_image.py` had no allow-list: no module under
`hostbootstrap/` named a `demo` path segment, and these cases passed under
`poetry run python -m hostbootstrap.test_all`:

- `test_style_gates_enumerate_sources_and_skip_the_modules_fourmolu_cannot_read` in
  `tests/python_floor/test_cli.py` writes a core tree and an unrelated consumer containing a source error and
  asserts the core formatter and linter gates, the named CPP exclusions, and that no gate names the consumer.
- `test_style_gates_run_before_the_cabal_legs` asserts both style gates precede `core Haskell build`.
- `test_the_publication_preflight_is_independent_of_an_unrelated_consumer` schedules the gates with and
  without a failing consumer and requires the same commands; a core formatter failure raises before any
  Docker build.
- A root-coverage case in `tests/test_haskell_source_guards.py` derived formatter coverage from the core Cabal
  `hs-source-dirs`.
- `test_demo_path_check_refuses_a_segment_spelling` in `tests/test_base_image.py` holds the guard.

#### Remaining Work

None.

### Sprint 23.7: The publication preflight runs with its own inputs [Done]

**Status**: Done
**Implementation**: `hostbootstrap/cli.py`, `tests/python_floor/test_cli.py`, `tests/test_base_image.py`,
`tests/test_haskell_source_guards.py`
**Substrates**: none
**Contracts checked**: `documents/engineering/code_check_doctrine.md`, `documents/engineering/build_release.md`

#### Objective

Complete the publication source preflight from the Python bootstrapper, the core package, and
the publisher's own fixtures.

#### Deliverables

- Both maintainer publication commands run Python checks and tests, core style checks, and the
  core Cabal build and tests before contacting Docker for a build.
- The Python compiler agreement case checks the bootstrapper pin, the core Cabal pin, and the
  image build argument. Provider source guards exercised by the publisher read the core boundary.
- The full publication preflight has a regression fixture for its input boundary. Its outcome is
  independent of an unrelated consumer's presence or readiness.

#### Validation

`tests/python_floor/test_cli.py` exercises the real gate enumeration and prerequisite failure handling in a
checkout fixture without a demo. Add a second fixture with a failing later consumer and assert
the same commands and results. Run the supported Python and core commands with no demo tree in
the fixture, including the core governance tests on the corresponding plan state. A failing core
check must still stop both build and publication before any Docker build.

`_quality_gates` schedules the Python code check, the Python tests, the core style checks, and the core Cabal
build and tests, and no demo leg. On 2026-12-07 `poetry run python -m hostbootstrap.check_code` and
`poetry run python -m hostbootstrap.test_all` passed (387 tests, 100% coverage) in the full checkout and in a
copy of the checkout with `demo/` removed. These cases hold the boundary:

- `test_quality_gates_run_the_python_and_core_commands` in `tests/python_floor/test_cli.py` asserts the exact
  gate list and that every gate runs before Docker.
- `test_the_publication_preflight_is_independent_of_an_unrelated_consumer` (above) holds the failing-consumer
  fixture.
- `test_one_ghc_version_governs_host_and_image` in `tests/test_base_image.py` checks the bootstrapper pin, the
  core Cabal pin, and the image build argument; the guest-toolchain pin is the consumer's own assertion in
  `demo/test/CommandsSpec.hs`, case "the guest-bootstrap toolchain pin is the core compiler pin".
- `tests/test_haskell_source_guards.py` reads only `core/hostbootstrap-core`, and `tests/test_warm_store.py`
  reads only the base Dockerfile and the core warm-store project. The consumer's Cabal project and Dockerfile
  assertions live in `demo/test/CommandsSpec.hs`, case "the consumer uses one host-compatible Cabal project
  and allows online cache misses".

#### Remaining Work

None.
- Run both input-boundary fixtures and the preflight's declared checks.

### Sprint 23.8: The compatibility smoke asks a consumer's question [Done]

**Status**: Done
**Implementation**: `docker/compatibility-smoke.Dockerfile`, `hostbootstrap/base_image.py`, `tests/test_base_image.py`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/base_image.md`, `documents/engineering/warm_store.md`

#### Objective

The smoke is the last gate between a rebuilt base and the registry, and it asks whether a derived project can
use the image. Re-resolving the base's own warm-store package set is close to tautological, and so is any
consumer whose dependency closure is contained in the store's: the question has to reach past the store.

#### Deliverables

- The smoke writes a consumer package of its own (its own name, version and dependency list) and resolves a
  build plan for it with `cabal build --dry-run all`. Beside store packages it depends on at least one Hackage
  package absent from the store's package database, so its closure is not contained in the store's, and it
  writes a `cabal.project` with `packages: .` and `optimization: 2`, the project setting `core/` and `demo/`
  both carry.
- A plan that names downloads is a pass and a plan that cannot be produced is the failure, because the warm
  store is an opportunistic cache rather than a lock.
- The toolchain and the store are separate `RUN` steps with separate messages: one starts `ghc` and `cabal`;
  the other requires `$CABAL_DIR`, a store directory `$CABAL_DIR/store/ghc-<ghc --numeric-version>-*`, and at
  least one registered `package.db/*.conf` in it, so a store keyed to another compiler fails the build.
- A third step starts `fourmolu` and `hlint`, since the doctrine treats their presence as part of what the
  base guarantees.
- Its comments list only what each step checks, say the style tools also run in the host source gate, the base
  build's sample check and every derived project's container `check-code`, and cite this phase by name.
- Where the smoke's Dockerfile header, the `compatibility_smoke_spec` docstring in `hostbootstrap/base_image.py`
  and the docstring of `test_compatibility_smoke_consumer_needs_only_the_base_image` explain why the consumer is
  not the demo, they name what `demo/docker/Dockerfile` requires: the `hostbootstrap-builder` named build
  context, the `hostbootstrap-build-config` secret, and the `check-code` step's one-`RUN` presentation of the
  `hostbootstrap-build-channel`, `hostbootstrap-build-verification` and `hostbootstrap-build-coordinator`
  secrets.

#### Validation

The smoke build itself, against a freshly built local image and again against the pulled digest, which
is what this phase's gate already requires.

The sprint closes when the smoke passes in both positions of this phase's gate; a negative run against a
throwaway image `FROM` the local base that renames `$CABAL_DIR/store/ghc-*` to `ghc-0.0.0-x` fails at the
store step with that step's message, recorded here with its date; and a `tests/test_base_image.py` case reads
`docker/compatibility-smoke.Dockerfile` and asserts the toolchain and store checks sit in different `RUN`
instructions, the synthesized `cabal.project` sets `optimization: 2`, and the consumer's `build-depends` names a
package that is absent from both `core/warm-deps` manifests.

On 2026-12-03 `poetry run hostbootstrap base build-and-push --arch amd64 --sequential` passed its complete source preflight (core suite 5,863 tests, formatter, linter) and republished the amd64 tags, pulled as `docker.io/tuee22/hostbootstrap@sha256:a70297895c59d479cb9cdd74450bbdc499217d4e1b2e545cef45c2c315e5b18f` (cpu) and `docker.io/tuee22/hostbootstrap@sha256:57a0985e004b02ee0f55b7afcb4e65917cd82c1187b8a5d9127848d43658f342` (cuda). The arm64 tags have no native host in this session and are not published from this machine. On the pulled cpu image `ghc-pkg --package-db "${CABAL_DIR}/store/ghc-9.12.4-5301/package.db" list` shows `split-0.2.5.1` present, so the consumer's absent leaf is now `edit-distance` (`docker/compatibility-smoke.Dockerfile`); the smoke passed against the freshly built local image and the pulled digest, its plan naming `edit-distance-0.2.2.1 (lib) (requires download & build)`. The negative run, with `$CABAL_DIR/store/ghc-*` renamed to `ghc-0.0.0-x` ahead of the store step, fails the build at that step.

#### Remaining Work

None.

### Sprint 23.9: The bootstrapper's image surface is typed [Done]

**Status**: Done
**Implementation**: `hostbootstrap/base_image.py`, `hostbootstrap/docker_ops.py`, `tests/test_docker_ops.py`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/base_image.md`

#### Objective

The publication surface carries only what the publication pipeline calls, and its types make the wrong request
unrepresentable: no flavor selector without a caller, no resource cap on a builder that ignores it, no type
suppression, and no second `docker run` vocabulary whose mount rendering mixes host and guest path grammars.

#### Deliverables

- There is no substrate-to-flavor selector: the Python bootstrapper builds no derived image, and the base build
  takes its flavor as an explicit argument.
- A build carries one `Builder`: `BuildKitBuilder`, which has no field on which to request `--memory`/`--cpu-*`,
  or `ClassicBuilder`, the only builder that honours them and the only place a cap can be written.
- The package carries no type suppression.
- `hostbootstrap/docker_ops.py` holds only the vocabulary the publication pipeline calls. RunSpec,
  run_command, tag_command, image_exists_command, image_exists, image_entrypoint_command,
  image_entrypoint and parse_image_entrypoint have no production caller and are deleted with their tests;
  `_NO_ENV` goes with RunSpec, its only user.

#### Validation

The host static gate, with coverage at 100%.

substrate_to_flavor is absent and has no test; `BuildSpec` carries a `Builder` and `_has_resource_caps` is
absent; `hostbootstrap/` carries no `type: ignore`. Coverage is 100% with no omissions.

The sprint closes when `grep -rnw` over `hostbootstrap/` and `tests/` finds none of the eight deleted names,
`poetry run python -m hostbootstrap.check_code` passes, and `poetry run python -m hostbootstrap.test_all` passes
with coverage at 100%.

Closing evidence, 2026-11-09, native Windows 11 Pro 10.0.26300 (Python 3.14.3, Poetry 2.4.1):
RunSpec, run_command, tag_command, image_exists_command, image_exists, image_entrypoint_command,
image_entrypoint, parse_image_entrypoint, and `_NO_ENV` are deleted from `hostbootstrap/docker_ops.py` with
their tests; `grep -rnw` over `hostbootstrap/` and `tests/` finds none of the names;
`poetry run python -m hostbootstrap.check_code` passes; and `poetry run python -m hostbootstrap.test_all` passes
(372 tests) and reports coverage 100% on the 12 package modules. The separate
`coverage run -m hostbootstrap.test_all && coverage report -m` chain reports 2% on this host because the runner
reloads package modules in-process; the runner's own coverage report is the 100% figure.

#### Remaining Work

None.

### Sprint 23.10: Native publication and pulled-consumer evidence [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/base_image.md`

#### Objective

Record the native publication pipeline and the compatibility consumer's result against the pulled tag.

#### Deliverables

- The declared gate runs in full: current-compatible resolution, native build, complete source gate,
  push, pull, and the consumer smoke against the pulled digest.
- A gate-evidence row records the gate host, the command as run, and the published digest.
- The covers digest is re-measured over this phase's own paths and recorded.

#### Validation

The phase's own gate. It is an outward-facing publication that agents run as required.

#### Remaining Work

None. On 2026-09-13 the pipeline ran end to end for both flavors. Each run discovered current compatible
upstream versions, passed the complete source gate — now including the seven formatter and five linter
legs ahead of the four Cabal legs — cold-built the rolling tag with the classic builder under the host's
measured caps, proved the consumer smoke against the immutable local image ID, pushed, pulled the tag
back, and proved the smoke again against the pulled digest. Those 2026-09-13 digests are not recorded: Sprint
23.11's pinned republication replaced both tags the next day, and Sprint 23.11 records the GHC 9.12.4 republication.

**The first attempt failed, and the failure was the point.** `dl.min.io` answered `410 Gone` for the
MinIO client: the open-source server, client and KES projects were archived and every community release
stopped being served. A rebuild that discovers current upstream versions is exactly what finds that, and
it found it before the registry was mutated rather than after. The client now resolves from the
project's own GitHub releases by tag — the same shape `kind`, `kubectl`, `helm` and `pulumi` already
used — and the Dockerfile verifies the installed binary reports that tag. Both flavors were rebuilt,
because the Dockerfile change reaches both.

**The base and the host agree about style options by construction and about tool versions on the
publication date.** The derived image's build context carries `fourmolu.yaml` and `.hlint.yaml` at the root
both tools search upward to, so the in-image `check-code` and the host source gate read the same options. The
republished images carry fourmolu 0.19.0.1 and HLint 3.10, the versions the host source gate ran that day; the
base installs both unpinned (§ FF), so a later republication can carry newer versions than the host gate runs.

### Sprint 23.11: The base supplies the family-pinned compiler [Done]

**Status**: Done
**Implementation**: `docker/basecontainer.Dockerfile`, `docker/compatibility-smoke.Dockerfile`,
`hostbootstrap/base_image.py`, `tests/test_base_image.py`
**Substrates**: linux-cpu
**Contracts checked**: `DEVELOPMENT_PLAN/development_plan_standards.md`,
`documents/engineering/base_image.md`, `documents/engineering/cabal_layout.md`,
`documents/languages/haskell.md`, `documents/engineering/testing.md`

#### Objective

The base installs `ghcup install ghc recommended`, which is 9.10.3, while `core/cabal.project` selects
9.12.4. Three things follow, and none of them is what § FF intended. `core/` cannot be configured inside
the image at all, because no `ghc-9.12.4` is on its `PATH` — the realized `linux-cpu` gate leg had to
mount a compiler in from outside. The warm Cabal store is keyed by compiler, so the store this image
exists to ship is one a core-pinned consumer cannot read. And `hostbootstrap-core` is compiled by two
different compilers depending on where it builds, only one of which the host static gate exercises.

§ FF is about *discovering* what consumers will resolve against, which is right for every other input
here, as Sprint 23.10’s dated evidence illustrates. The compiler keys the warm store and follows the
bootstrapper and core workspace pin under § FF.

#### Deliverables

- GHC arrives as a build argument carrying the version the host bootstrapper already pins, and the image
  build verifies the installed compiler reports it — the verification every other pinned tool has.
- One constant reaches all three spellings, and a test asserts the two that cannot read it agree with it.
- § FF carves the compiler out of rolling selection and says why; the governed pages follow.
- The four places that already claim the base supplies the pinned compiler become true.
- The pinned toolchain is reachable by any uid: GHCup installs under a world-readable prefix outside `/root`
  (`GHCUP_INSTALL_BASE_PREFIX=/opt/ghcup`, so `PATH` names `/opt/ghcup/.ghcup/bin` instead of
  `/root/.ghcup/bin`), and a container leg that runs as the host's uid starts the same `ghc` and `cabal` a
  root `RUN` step does.
- Every version probe in `docker/basecontainer.Dockerfile` compares a command-substitution result rather than
  piping into `grep` (`v="$(ghc --numeric-version)"; test "$v" = "${GHC_VERSION}"` for an exact match, a
  `case "$v" in *"${X}"*) ;; *) exit 1 ;; esac` for a substring match), so a probe that exits non-zero fails
  the build under `set -eu` as `documents/engineering/base_image.md` requires.
- The Dockerfile header names four classes of input: resolved on the host by `hostbootstrap/base_image.py`
  (Go, Node, PureScript, kind, kubectl, Helm, MinIO client, Pulumi, the AWS CLI URL, the CUDA parent), rolling
  at `docker build` time inside the Dockerfile (nvkind `@latest`, Cabal `recommended`, unversioned `fourmolu`
  and `hlint`, npm globals, Playwright browsers, pip and Poetry, Rust `stable`), pinned (GHC through
  `GHC_VERSION`, LLVM through `LLVM_MAJOR`), and shipped (the common quality release, copied from the
  publisher's audited source and verified).

#### Validation

The phase's own gate: the full publication pipeline for both flavors. The Dockerfile's own exact-version
check fails the build in place if GHCup hands back another version. The published image is then observed to
carry the pinned compiler and a store keyed to it.

The 2026-09-13/14 amd64 publication evidence records the CPU and CUDA tags being republished through the canonical
Python-bootstrapper commands on native Ubuntu 24.04.4 with Docker 29.7.1 and GHC 9.12.4.
The pulled tag digests were `sha256:64ccb7f28c96c8c4810bae44719118bf49fbed4700f93919d4d5b06cb22a36d8` (CPU)
and `sha256:e4faab53cfaf88898c4e7c5c838396daa08f82cf4cb387906b8d35d181fdfa7a` (CUDA). The run covered
`01f1270d3cbc657325290f425e77e9492fa6ceef4e577a69891a2d1450e065b0`.
The published images carry GHC 9.12.4 and a store at
`/opt/cache/cabal/store/ghc-9.12.4-5301`, the same ABI directory the host's own store uses, and a
`cabal build all --dry-run` from `core/` in a container from the CPU base resolves a complete plan on the
image's own compiler. The acceptance that follows this publication takes 51m27s against a 53m25s pre-pin
baseline: `demo/cabal.project` pins no compiler, so the demo's in-image build already matched the base's
compiler; the pin's value is that `core/` configures in the image at all.

On 2026-10-16, the native Apple visit republishes the CPU/arm64 rolling tag as the prerequisite for
Sprint 26.7. The canonical CPU/arm64 command exits 0 at 15:14 UTC after its complete source preflight,
native Docker build, local-image consumer smoke, push, explicit pull, and published-image consumer
smoke. The tag resolves to `sha256:c5bedce2f8cc9bcdc82d46eedfda9bb10bbb2837b64d59258a777a18988590cf`.
The pulled image is Linux/arm64, supplies GHC 9.12.4 and Cabal 3.16.1.0, and selects
Fourmolu 0.19.0.1 and HLint 3.10. Its warm store uses the image's `ghc-9.12.4-bc61` ABI directory.
Only `basecontainer-cpu-arm64` is republished during this visit; the historical amd64 CPU/CUDA
publication remains dated Sprint 23.11 evidence. The unchanged 13-file publication scope independently remeasures to
`01f1270d3cbc657325290f425e77e9492fa6ceef4e577a69891a2d1450e065b0`.

The sprint closes when a `docker/compatibility-smoke.Dockerfile` step runs
`setpriv --reuid=65534 --regid=65534 --clear-groups -- ghc --numeric-version` and the same for `cabal`, and
passes against the local image and the pulled digest; a `tests/test_base_image.py` case reads
`docker/basecontainer.Dockerfile` and asserts no line pipes into `grep`, `PATH` names no `/root/.ghcup`
directory, and the header names `GHC_VERSION` and `LLVM_MAJOR` as the pinned inputs; and this phase's gate
republishes the affected tags, since the Dockerfile is a base input.

On 2026-12-03 `poetry run hostbootstrap base build-and-push --arch amd64 --sequential` passed its complete source preflight (core suite 5,863 tests, formatter, linter) and republished the amd64 tags, pulled as `docker.io/tuee22/hostbootstrap@sha256:a70297895c59d479cb9cdd74450bbdc499217d4e1b2e545cef45c2c315e5b18f` (cpu) and `docker.io/tuee22/hostbootstrap@sha256:57a0985e004b02ee0f55b7afcb4e65917cd82c1187b8a5d9127848d43658f342` (cuda). The arm64 tags have no native host in this session and are not published from this machine. The published image's `ghc` resolves to `/opt/ghcup/.ghcup/bin/ghc` and reports 9.12.4 when run as uid 65534 with `--user 65534:65534`; the smoke's `setpriv --reuid=65534` step passed against the local image and the pulled digest.

#### Remaining Work

None.

### Sprint 23.12: The CPU/arm64 base tag is republished on a native Apple host [Done]

**Status**: Done
**Implementation**: none (publication from the repository's base inputs)
**Substrates**: linux-cpu
**Contracts checked**: `DEVELOPMENT_PLAN/README.md`

#### Objective

Publish the rolling CPU/arm64 base from the current Dockerfile and warm-store manifests through a
native arm64 Docker engine. Validate a consumer against the fresh local image and the pulled digest. That run
needs an arm64 machine, so it is outside this phase's one-machine gate: the
[Apple Silicon acceptance phase](phase-26-apple-silicon-substrate.md) owns the arm64 rolling tag and its recorded
runs, and this sprint's Validation is the dated evidence of the run.

#### Deliverables

- On a native arm64 host run the canonical `poetry run hostbootstrap base build-and-push --flavor cpu --arch arm64`
  and record the pulled digest in the recorded runs of the
  [Apple Silicon acceptance phase](phase-26-apple-silicon-substrate.md).

#### Validation

On 2026-12-06, `DOCKER_CONTEXT=colima-hostbootstrap-publish poetry run hostbootstrap base build-and-push
--flavor cpu --arch arm64` passed the architecture check on an Apple Silicon MacBook Pro, macOS 27.2.1
(build 26B131), with Colima 0.10.3 and Docker engine 29.5.2 reporting Linux/arm64. The dedicated Colima
profile used 4 vCPUs, 14 GiB RAM, and a 120 GiB disk. Ruff, Black, and mypy passed, and all 384 Python
tests passed with 100% coverage. Fourmolu 0.21.0.0 failed the first formatter leg, ending the publisher
preflight before the Docker build and push.

On 2026-12-11 the core sources were brought to the committed style contract with `fourmolu` 0.19.0.1 (the version the tree and the published image carry; 0.21.x drifts against the tree) and `hlint` 3.10, and the publisher then ran to completion on the Apple M1 Max host: the Python preflight (`check_code` clean, `test_all` 387 passed), `fourmolu` and `hlint` on every core root, and the core `cabal build all` and `cabal test all` with `-Werror` all passed; the cold build, the local compatibility smoke (toolchain, non-root uid, warm store, both style tools, consumer plan), the push, the pull, and the smoke against the pulled digest followed. The published `basecontainer-cpu-arm64` pulled as `docker.io/tuee22/hostbootstrap@sha256:ca7afe64d03a86197db1b5bf9a391b647563a51361998c09793992658635a904`; its smoke reported `fourmolu 0.19.0.1`. Phase 23's covered files measured `c206ff55f86c8ae8f4b3551735b8b4c2fb4a231dc203061726fc043cd9349847`.

Running the core and demo suites natively on macOS for the first time found and fixed host-portability defects, none in a Phase 23 covered path: `RecursiveLifecycleSpec` did not compile off Linux (the `driveNativeProductionMigrationRootReverse` stub was Linux-only); APFS rejects non-UTF-8 names, so the raw-byte-name tests now assert the host's refusal (`rawByteNamesSupported`); `kill(-pgid)` on a fully exited group answers `EPERM` on Darwin, which `ChildGroup` now treats as absent (`groupAbsentFailure`) and `HandoffSpec`'s source guard pins; the Darwin working-directory-entry wrapper is dispatched before the fixture clients in `Spec.hs`; and the demo's occupied-port tests hold the wildcard address because BSD sockets share a port between a wildcard and a specific bind. The host's core suite then passed 6071 of 6071 and the demo suite 346 of 346.

#### Remaining Work

None.

### Sprint 23.13: Quality distribution and build manifest [Done]

**Status**: Done
**Implementation**: `hostbootstrap/source_census.py`, `hostbootstrap/cli.py`,
`docker/basecontainer.Dockerfile`, `docker/compatibility-smoke.Dockerfile`, `quality/scopes/23.yaml`,
`tests/python_floor/test_source_census.py`, `tests/python_floor/test_cli.py`, `tests/test_base_image.py`,
`tests/test_haskell_source_guards.py`, `tests/source_census_mutation.json`,
`tests/quality_tool_mutations.json`
**Substrates**: linux-cpu
**Contracts checked**: [code checks](../documents/engineering/code_check_doctrine.md), [base publisher](../documents/engineering/base_image.md).

#### Objective

Ship the policy data and native checker, include mandatory source preflight and validate the copied source manifest in authenticated builder contexts.

#### Deliverables

- Pinned quality tools in the builder. `docker/basecontainer.Dockerfile` copies the publisher's staged audit of the shared
  quality package at its one release, builds the manifest verifier first, requires it to accept every copied byte, then
  builds the documentation checker and the readability checker, all before the style tools and the warm store.
- An admitted source manifest. `hostbootstrap/source_census.py` asks the shared inventory for the shared quality
  package and the core package, admits the quality release only when the Cabal version equals the profile release,
  derives the formatter and linter groups from the audited core census (a stale named exclusion, a census with no
  Haskell source and drifted bytes each refuse), and stages exactly the audited quality files with `source-manifest.json`
  in the Git-ignored `docker/build/quality-release/`. The commands run the census after the Python gates and before any
  style or Cabal gate, and stage the release around the Docker work only.
- A standalone compatibility consumer that exercises a failing common rule before a successful build.
  `docker/compatibility-smoke.Dockerfile` pairs every refusal with a control: the tools start as root and as another uid and
  match the image machine, the copied inputs verify and a changed byte is refused, the inventory admits a clean consumer
  and refuses a fresh source and a missing component, the readability check passes a clean module, rejects the policy's
  own calibrated violation and refuses a missing policy, and a stale policy release is refused beside the shipped one.
  The steps precede the derived-consumer plan and print the shipped release.
- Guards and records. Fast tests hold the Dockerfile text and layer order, the build decisions of both quality layers,
  the exit status, diagnostic and setup of every smoke probe, the source spelling of every diagnostic the smoke asserts
  against the shared package, equality of the publisher's two inventory selections with the reviewed scope commands, and
  the unlinted roots against the Cabal test-suite roots. `quality/scopes/23.yaml` declares the phase's cases, mutations,
  tools and shipped inputs, `tests/source_census_mutation.json` records the census mutation, and
  `tests/quality_tool_mutations.json` records the six shared-tool mutations, each bound to the smoke step that must
  fail; a fast test holds every registered mutation to a record with a real preimage.
- Governed pages and the plan agree. The base-image, build-release, code-check and testing documents state the shipped
  release, the census and the in-image gates, and the Python floor phase names the sprint that re-runs its gate over the
  census source.

#### Validation

On 2026-12-15 on a native Ubuntu 24.04 x86_64 host (Linux 7.0.0-44-generic, 16 cores, Python 3.12.3, GHC 9.12.4, Cabal
3.16.1.0, Docker 29.10.1 (build c48360f), load average about 6) the Python gates passed through the repository Poetry
environment: `hostbootstrap.check_code` (ruff, black and mypy strict over 13 files) and `hostbootstrap.test_all` (463
cases passed with 100% statement and branch coverage over 1700 statements and 478 branches). No Docker Hub operation
ran and neither the base nor the smoke image was built.

`tests/python_floor/test_source_census.py` holds 50 cases over the reviewed `inventory` invocation, every malformed
manifest shape (a digest one digit too long included), release admission from hash-checked bytes (a release missing
from both files, and a longer key or a nested line that merely contains the word release, never read as the profile's
release), a core inventory held to the same manifest rules as the quality inventory, each failed tool outcome, the
audit's two selections and working directory, an audited path that is a directory, the style groups with their named
exclusions, and staging with its drift refusal, its refusal of a leftover it cannot remove, its cleanup after a failed
or an interrupted copy, and a failed removal that never masks the Docker result. The preflight cases of
`tests/python_floor/test_cli.py` prove the order authority, architecture, Python gates, census, style gates, Cabal
gates and Docker, and that the staged directory exists during the Docker work only:
`test_the_census_runs_after_the_python_gates_and_before_any_style_or_cabal_gate`,
`test_a_census_refusal_stops_before_style_and_cabal_gates`,
`test_base_commands_stage_the_audited_release_around_the_docker_work` and
`test_a_drifted_audit_refuses_before_any_docker_build`. `tests/test_haskell_source_guards.py` holds the unlinted roots
equal to the Cabal test-suite roots (`test_unlinted_roots_are_exactly_the_cabal_test_roots`), the named exclusions in
the core tree, the publisher selections equal to the reviewed scope commands, every smoke diagnostic spelled by the
shared sources (`test_smoke_diagnostics_are_spelled_by_the_shared_tools`) and every registered mutation held to a
record with a real preimage (`test_every_registered_mutation_has_a_record_naming_a_real_preimage`).
`tests/test_base_image.py` holds the Dockerfile order and text
(`test_quality_release_layers_follow_the_compiler_and_precede_the_style_tools`,
`test_quality_release_is_copied_only_from_the_staged_audit`), the build decisions of both quality layers
(`test_quality_release_block_pins_its_build_decisions`), the ignore rules of the staged path
(`test_staged_release_path_is_git_ignored_and_reaches_the_build_context`), the smoke idiom that pairs every refusal
with a control (`test_smoke_probes_pair_each_failure_with_a_control_and_assert_status_and_text`), and the exit status,
diagnostic, setup and root and non-root parity of each probe
(`test_smoke_probes_expect_one_exit_status_and_one_diagnostic_each`,
`test_smoke_tools_start_as_root_and_as_the_other_uid_and_match_the_machine` and
`test_smoke_probes_prepare_their_subject_before_refusing_it`).

The registered mutation `admit-an-empty-core-census` (`tests/source_census_mutation.json`) was applied in a scratch
copy: the selector `test_a_census_with_no_haskell_sources_is_refused` passed on the original and failed on the mutant
with the recorded assertion. Thirty-eight single-line mutations (that one included) of the census, the command wiring,
both Dockerfiles and the ignore rules each failed their designated case for the intended reason, and the six
single-line mutations of the shared tools' own diagnostics recorded in `tests/quality_tool_mutations.json` (a fresh
source, a missing component, a tampered copied byte, a stale release, a rule violation, a missing catalog), each
rebuilt offline, failed the smoke step that owns the diagnostic. A review then replayed 93 further single-site
mutations of the census, the command wiring, both Dockerfiles, the ignore rules and the Cabal file: nine survived,
each an equivalent change (a redundant sort, a JSON whitespace choice, a value equal after its check) or an ordering
this sprint does not own, and after the repair each of the 21 weakenings the first replay had found fails a designated
case, as do 29 further mutations of the stage cleanup, the two quality layers and the smoke probes.

The host rehearsal used the real executables built from the audited source (`cabal build` of the verifier alone in 55
s and of the other two in 36 s, offline). `source_census.audit` over the final tree admitted release 0.1.0.0 with 39
shipped quality inputs and 1099 core inputs, 1096 of them Haskell sources in five roots (`app` 1, `internal` 134,
`provider-live` 4, `src` 78 and `test` 879); the 13 named formatter exclusions leave 129, 75 and 874 sources for the
formatter in `internal`, `src` and `test`, and `app`, `internal` and `src` are linted. Every one of the 13 named
formatter exclusions is an audited source. `stage_release` wrote the 39 files and their manifest, the real verifier
answered “Verified 39 copied inputs”, and one appended byte in `quality/policy/readability.json` was refused with
“quality/policy/readability.json: copied bytes disagree with the audited source manifest”. The five smoke steps of
`docker/compatibility-smoke.Dockerfile`, extracted mechanically, ran against those executables and exited 0: the
inventory admits a clean consumer, refuses a fresh source (“source has no owning component: src/Fresh.hs”) and a
roster naming `exe:consumer-tool` (“missing component: exe:consumer-tool”); the readability check passes the clean
module, rejects the policy's calibrated sample (rule READ003, Hard, outstanding; status 1) and exits 2 with
“configuration error” for a missing catalog; and a profile naming release 0.0.0.0 is refused with
“unknown policy release 0.0.0.0; expected 0.1.0.0” beside the shipped release.

`docker build --check` over both Dockerfiles reported no warnings, and a scratch build context holding the staged tree
and decoys showed that the Docker engine delivers all 40 staged files under `docker/build/quality-release/` and none
of the decoys (a root-level `build/`, `core/dist-newstyle`, `quality/dist-newstyle`). The documentation gate passed
and `digest --phase 23` validates `quality/scopes/23.yaml`.

Every in-image observation (the three tools starting as root and as uid 65534, the native ELF machine, `verify` inside
the image, the shipped release line from both smokes) belongs to Sprint 23.14, which publishes the rolling tags. A
derived project's authenticated builder runs the shipped checks through the inherited check-code action, which Sprint
20.22 owns.

#### Remaining Work

None. Every in-image observation belongs to Sprint 23.14.

### Sprint 23.14: Native quality-tool publication [Done]

**Status**: Done
**Substrates**: linux-cpu
**Contracts checked**: [code checks](../documents/engineering/code_check_doctrine.md), [base publisher](../documents/engineering/base_image.md).

#### Objective

Run the canonical authenticated native base build, local smoke, Docker CLI push, pull and digest-bound smoke for the affected amd64 rolling tags, on the one x86_64 machine that runs this phase's gate. The arm64 rolling tags need an arm64 machine, so the [Apple Silicon acceptance phase](phase-26-apple-silicon-substrate.md) publishes and qualifies them.

#### Deliverables

For each affected amd64 flavor, record the native tool build, local compatibility smoke, Docker Hub digest after pull and second smoke against that digest. Record the covers digest this phase measures before and after the run, so the gate evidence row names the tree it tested.

#### Validation

Record each amd64 flavor, the policy version and the pulled digest. Demonstrate that the compatibility consumer exercises the shared rule. Record that the quality smoke steps ran as root and as uid 65534 and that each tool's ELF machine matched the image machine. A partial publication identifies the tags actually changed.

Measured on 2026-12-16 on the native x86_64 desktop host: one invocation of the canonical command for the amd64
architecture and both flavors, run sequentially so the source preflight ran once. The source preflight passed: ruff,
black and mypy clean over the Python package; 463 Python tests at 100 percent coverage; the common quality release
0.1.0.0 admitting 39 shipped inputs and 1,124 core inputs; eight formatter groups clean and three linter groups reporting
no hints; and the core build and test suite with warnings as errors (6,323 of 6,323 in 2,835.82 s). Each flavor was then
built cold from the current compatible upstream versions, passed the twelve-step compatibility smoke against the fresh
local image, was pushed, was pulled back, and passed the eleven-step smoke against the pulled digest. The tags changed
are basecontainer-cpu-amd64, now at docker.io/tuee22/hostbootstrap@sha256:7d324a5188a8b25dbd538321019243f02d3db3e1e90d331ae45958392e55c9c3,
and basecontainer-cuda-amd64, now at docker.io/tuee22/hostbootstrap@sha256:135ea9d152ed4c2b46783226cc27ca02906343e27523f7cd039ee84ca3d8f344.
No other tag was touched. The whole invocation took 2 h 26 min (15:43:25Z to 18:09:06Z).

In each of the four smokes (local and pulled, for each flavor) the shipped quality release read 0.1.0.0 on x86_64; the
step that starts the three quality tools as root and as uid 65534 and compares each tool's ELF machine with the image
machine passed; the copied inputs verified against the source manifest and a changed byte was refused; the census
admitted a clean consumer and refused a fresh source and a missing component; and the consumer's readability step
passed a clean module, rejected a rule violation with a hard finding of rule READ003 and refused a missing policy, which
is the compatibility consumer exercising the shared rule. The image's style tools are fourmolu 0.19.0.1 and hlint 3.11;
the host preflight used fourmolu 0.19.0.1 and hlint 3.10. The demo's check-code route invokes them from the demo
directory, fourmolu in check mode over app, src and test and hlint over app and src; run that way inside the published
cpu base they reported no formatting difference and no hint (the same hlint over the demo's test directory reports ten
more hints than hlint 3.10 does, which that route does not read).

The publisher's formatter and linter gates, replayed earlier the same day over the working tree without Docker or Cabal
work, passed ten of eleven groups and refused one core source: a comment layout in
`core/hostbootstrap-core/test/CoverageManifest.hs` that Fourmolu rewrites. That file is an input of Phase 2's scope, so
its repair expired Phase 2's evidence and is owed a Phase 2 evidence refresh (Sprint 2.14k). The committed formatter was
applied to that one file later the same day, a change of comment placement only, and the same replay then passed all
eleven groups (zero failed); the publication's own source preflight then ran them first and passed them.

On 2026-12-18 on matt-caledon-desktop, native Ubuntu 24.04.5 x86_64 with Docker 29.10.1, GHC 9.12.4 and Cabal 3.16.1.0 and the host's existing Docker Hub login (no credential was read or written), one invocation of the canonical command for the amd64 architecture and both flavors ran sequentially, so the source preflight ran once, from 05:16:23Z to 08:05:42Z (2 h 49 min). `fourmolu` 0.19.0.1 and `hlint` 3.10 were put on the path as links to the cabal-store executables. The sequential run reached the cuda flavor only after the cpu flavor had been built, pushed and pulled back, and it ended with the publisher's own line that the cuda tag was published and validated. The tags changed are basecontainer-cpu-amd64, now at docker.io/tuee22/hostbootstrap@sha256:31918a62f615d952d561d6c80cebbd79c0de7d02c7ff94539aaad71a4d4c2f08, and basecontainer-cuda-amd64, now at docker.io/tuee22/hostbootstrap@sha256:62253227a2078a18b45f0dcd1a435fc2aeb50c8867c8665b3dfac8e55bed063b; a pull of each rolling tag after the run reported exactly those digests, and no other tag was touched. The policy version is the quality release 0.1.0.0. In the smoke against the pulled cuda digest, the twelve compatibility steps passed: the toolchain started as root and as uid 65534; the warm store matched the compiler and held packages; the style tools the base guarantees (fourmolu 0.19.0.1 and hlint 3.11) started; the quality tools started as root and as a non-root uid and matched the image machine; the copied inputs verified against the source manifest and a changed byte was refused; the census admitted a clean consumer and refused a fresh source and a missing component; the readability check passed a clean module, rejected a rule violation and refused a missing policy, which is the compatibility consumer exercising the shared rule; the shipped quality release read 0.1.0.0 on x86_64; and a derived consumer resolved a complete build plan. The Phase 23 covers digest measured 3a3b4571c487d7423cea963bb3899f126aa6e6b11a579e8691007caa826f2a88 before the invocation and again after it, and the covered inputs were not edited during it. The arm64 rolling tags are not touched by this run; the Apple Silicon acceptance phase publishes them.

#### Remaining Work

None.

## Recorded runs

These dated rows cover the commands and inputs recorded at the time. The current gate additionally
requires the open qualifications above. The runs of the arm64 rolling tag are recorded by the
[Apple Silicon acceptance phase](phase-26-apple-silicon-substrate.md), which publishes that architecture.

**Gate evidence**: 2026-12-16 ; matt-caledon-desktop (native x86_64 Ubuntu 24.04.5 LTS, Linux 7.0.0-44-generic, Docker 29.10.1, GHC 9.12.4, Cabal 3.16.1.0) ; `poetry run hostbootstrap base build-and-push --arch amd64 --sequential` (source preflight, then for the cpu and cuda flavors in turn the build, local compatibility smoke, push, pull, and smoke against the pulled digests docker.io/tuee22/hostbootstrap@sha256:7d324a5188a8b25dbd538321019243f02d3db3e1e90d331ae45958392e55c9c3 and docker.io/tuee22/hostbootstrap@sha256:135ea9d152ed4c2b46783226cc27ca02906343e27523f7cd039ee84ca3d8f344) ; pass ; covers d85ec9fe52c6ca1d8eefb9fbe7ebe9229ec0403d78c2d77f5771488292af818e

## Remaining Work

None.

## Documentation Requirements

**Architecture contracts:**
- `documents/architecture/build_and_run_model.md` — where publication sits relative to the host build.

**Engineering contracts:**
- `documents/engineering/testing.md` — the gate kinds this phase closes on and the run it records.
- `documents/engineering/base_image.md` — the rebuild → republish → pull rule.
- `documents/engineering/build_release.md` — the full publication pipeline.
- `documents/engineering/warm_store.md` — broad population and graceful misses.
- `documents/engineering/cabal_layout.md` — one project host and container.

**Cross-references to verify:**
- `development_plan_standards.md` § R, § V, and § FF name this phase as the owner of publication and the store.
- `CLAUDE.md` and `AGENTS.md` state the rebuild → republish → pull rule for assistants.
