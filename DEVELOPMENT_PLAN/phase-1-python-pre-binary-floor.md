# Phase 1 — Python pre-binary floor

**Status**: Done
**Depends on**: Phase 0 (governance and documentation standards)
**Substrates**: linux-cpu
**Gate**: `poetry run python -m hostbootstrap.check_code --floor` and
`poetry run python -m hostbootstrap.test_all tests/python_floor` from the repository root
Also qualify the native selection mutation with
`poetry run python -m hostbootstrap.test_all tests/python_floor/test_bootstrap.py::test_run_refuses_selected_executable_mismatch_before_bootstrap`
on the original and isolated mutated prefix.
**Gate kind**: deferred
**Gate evidence**: 2026-12-17 ; matt-caledon-desktop, native Ubuntu 24.04.5 x86_64 linux-cpu, Python 3.12.3, Poetry 1.8.2 ; `poetry run python -m hostbootstrap.check_code --floor` and `poetry run python -m hostbootstrap.test_all tests/python_floor` and `poetry run python -m hostbootstrap.test_all tests/python_floor/test_bootstrap.py::test_run_refuses_selected_executable_mismatch_before_bootstrap` from the isolated prefix roots ; pass ; covers 5f3c52037c449e6e39b0961285f4e317510a19e2883c49efe35c4a54b6e48589
**Evidence covers**: `quality/scopes/1.yaml` `hostbootstrap/__init__.py` `hostbootstrap/base_image.py`
`hostbootstrap/bootstrap.py` `hostbootstrap/check_code.py` `hostbootstrap/cli.py` `hostbootstrap/docker_ops.py`
`hostbootstrap/prereqs.py` `hostbootstrap/process.py` `hostbootstrap/resources.py`
`hostbootstrap/self_update.py` `hostbootstrap/source_census.py` `hostbootstrap/substrate.py`
`hostbootstrap/test_all.py` `tests/python_floor` `tests/conftest.py` `pyproject.toml`

> **Purpose**: Assert the irreducible host floor, prepare the native Haskell toolchain, build the project
> binary host-native, and hand control to it.

## Phase Objective

Something has to run before the Haskell binary exists. That something is a thin Python bootstrapper whose
whole job is to make the binary buildable and then get out of the way: assert the host floor, install the
pinned toolchain, build host-native, and invoke the result. It owns no lifecycle, no configuration model,
and no second implementation of anything the Haskell core owns.

Two operator-invoked surfaces stay in Python because they exist *before* or *outside* a project binary:
the base-image build/publish surface and the pipx self-update surface. The floor gate uses Python
fixtures to prove its toolchain handoff. Publication and cross-language adoption add their own tests
when their implementation exists.

## Sprints

### Sprint 1.1: Host floor assertion and prerequisites [Done]

**Status**: Done
**Implementation**: `hostbootstrap/prereqs.py`, `hostbootstrap/substrate.py`,
`hostbootstrap/resources.py`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/python_haskell_boundary.md`

#### Objective

Refuse early and legibly when the host cannot host the build.

#### Deliverables

- `prereqs.py` asserts the pre-binary floor and names the exact missing prerequisite.
- `substrate.py` classifies the host so the floor is substrate-correct rather than lowest-common-denominator.
  The `/proc` and `/dev` NVIDIA file markers are read on the Linux branch only; a Windows host is
  classified by the `nvidia-smi -L` probe alone. Each refusal of `substrate.py` carries its own message:
  `unsupported host architecture`, `only supports Apple Silicon`, `unsupported host platform`.
- `run_doctor` dispatches exhaustively over `SubstrateName`: an explicit case per constructor and an
  `assert_never` default, so a new substrate cannot fall through to the Linux checks.
- `resources.py` reads host capacity for the pre-binary decisions that need it. `assert_build_minimums`
  accepts a host exactly at each floor (`MIN_CPUS` 8, `MIN_MEM_TOTAL_BYTES` 14 GiB,
  `MIN_MEM_AVAILABLE_BYTES` 8 GiB) and refuses one unit below it.
- A refusal names the prerequisite; a refusal for an installable prerequisite (sudo, curl, PowerShell,
  Xcode Command Line Tools, Homebrew, winget, passwordless sudo) also names the remedy. The doctor never
  partially proceeds: the first `_check_*` that raises stops the run.
- The Git long-paths advisory reads `git config --type=bool --get core.longpaths`, so every spelling Git
  honours as true (`true`, `yes`, `on`, `1`, any case) reads as enabled.

#### Validation

`poetry run python -m hostbootstrap.test_all` executes these cases:

- In `tests/python_floor/test_prereqs.py`, `test_passwordless_sudo_checks` pins the exact probe and root early return;
  `test_ubuntu_check` accepts Ubuntu 24.04 and refuses the other distro/version rows.
  `test_xcode_clt_check`, `test_homebrew_check`, `test_curl_check`, `test_winget_check`, and
  `test_powershell_check` assert prerequisite remedies.
- `test_git_long_paths_enabled_reads_config` pins Git's bool-normalizing argv;
  `test_run_doctor_dispatches_by_substrate` covers every constructor, and
  `test_doctor_stops_at_first_missing_prerequisite` proves fail-fast ordering.
- In `tests/python_floor/test_substrate.py`, `test_has_nvidia_gpu_from_marker` excludes an executable probe, while
  `test_windows_gpu_detection_does_not_read_linux_markers` proves the Windows marker exemption.
  `test_unknown_arch_raises`, `test_detect_darwin_intel_rejected`, and `test_detect_unknown_system`
  pin the three refusal messages.
- In `tests/python_floor/test_resources.py`, `test_assert_build_minimums_passes_above_floor` includes the exact
  CPU and memory floors; `test_assert_build_minimums_rejects_below_floor` includes the one-byte-below
  total and available memory rows.

#### Remaining Work

None.

### Sprint 1.2: Native toolchain preparation and binary build [Done]

**Status**: Done
**Implementation**: `hostbootstrap/bootstrap.py`, `hostbootstrap/process.py`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/python_haskell_boundary.md`

#### Objective

Build the project binary host-native and invoke it.

#### Deliverables

- `bootstrap.py` prepares the pinned GHC/Cabal toolchain and builds the project binary for the host's own
  architecture — never cross-built, never fetched pre-built. The pinned GHCup download is HTTPS-only
  (`curl --proto =https --tlsv1.2 -fsSL`) and SHA-256 verified; on Windows the URL and output path reach
  PowerShell as arguments, never spliced into script text. On Linux the C build libraries are probed and
  installed by real package names only, so a provisioned host is recognized and apt is not run again.
- Project discovery requires the Cabal file stem, the package `name`, and the single `executable` stanza
  to agree; section keywords match case-insensitively, as Cabal reads them.
- Repeated runs are incremental: Cabal's own build skips an up-to-date component, `cabal update` runs only
  when the package index is not fresh, and the stable `.build/<exe>` copy is rewritten only when its bytes
  change.
- The package-index location follows Cabal's resolution: `CABAL_DIR` when set, `%APPDATA%\cabal` on
  Windows, `~/.cabal` when it exists, else `$XDG_CACHE_HOME/cabal` (default `~/.cache/cabal`).
- The stable copy is replaced atomically: a sibling temporary file in `.build/` is written and `os.replace`d
  onto the destination, so a running binary is never truncated in place.
- `--offline` reaches both the toolchain check and the native build from `bootstrap()` and
  `build_binary()`, and contacts no network.
- Invocation is process replacement (`exec`) on POSIX and a child subprocess on Windows, so the binary's
  exit status is the operator's exit status.
- `process.py` is the single place a subprocess is launched, with explicit stdio disposition.

#### Validation

`poetry run python -m hostbootstrap.test_all` executes these cases in `tests/python_floor/test_bootstrap.py`:

- `test_discover_project_rejects_every_identity_mismatch` includes the stem-only mismatch, and
  `test_discover_project_accepts_cabal_section_keyword_case` accepts `Executable demo`.
- `test_cabal_index_path_honors_cabal_dir` and `test_cabal_index_location_follows_cabal_resolution`
  cover explicit `CABAL_DIR`, Windows `%APPDATA%`, legacy `.cabal`, and the XDG cache defaults.
- `test_verified_ghcup_download_installs_only_matching_digest` pins HTTPS curl arguments and the hash;
  `test_verified_ghcup_download_supports_windows_powershell` pins separate URL and quoted-path arguments.
- `test_copy_publishes_a_new_file_and_preserves_an_open_old_handle` exercises atomic replacement;
  `test_windows_busy_binary_is_renamed_before_replacement` covers the Windows fallback;
  `test_copy_missing_source_preserves_the_installed_binary` and
  `test_copy_permission_refusal_without_a_replaceable_windows_binary_cleans_up` prove failure cleanup.
- `test_driver_threads_offline_and_preserves_build_cwd` covers both drivers, online stale-index update,
  offline propagation, and exact build/list-bin working directories. The recorder fixtures in
  `tests/conftest.py` assert the toolchain environment.
  `test_fresh_host_ghc_install_failure_stops_before_build` proves install failure propagation.
- `test_native_build_command`, `test_native_build_command_offline`, `test_cabal_update_command`, and
  `test_native_listbin_command` pin both OS argv rows; `test_bootstrap_linux_gpu_builds_host_native`
  pins the full command sequence including its library probe.
- `test_linux_build_library_probe_is_one_all_of_query` pins the probed set, which names no virtual package.
- `test_posix_exec_project_binary_rehomes_to_project_root_then_execs` covers process replacement;
  `test_windows_exec_project_binary_exits_with_child_status` covers child status.

#### Remaining Work

None.

### Sprint 1.3: The operator CLI surface [Done]

**Status**: Done
**Implementation**: `hostbootstrap/cli.py`, `hostbootstrap/base_image.py`,
`hostbootstrap/docker_ops.py`, `hostbootstrap/self_update.py`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/base_image.md`, `documents/engineering/build_release.md`

#### Objective

Expose exactly the surfaces that must exist outside a project binary.

#### Deliverables

- `hostbootstrap run -- <args>` prepares and invokes the project binary, forwarding `--offline` and
  `--cabal-file`; the bootstrapper implements no project lifecycle or configuration verb, those belong to
  the binary.
- `hostbootstrap base build-and-push --flavor <f> --arch <a>` is the canonical base publication command:
  plain single-architecture `docker build` plus `docker push`, host-native, no buildx.
- `base build` and `base build-and-push` run, in order and before the first `docker_ops.build`, the
  maintainer authority, the native-architecture refusal (requested, host and Docker engine architecture
  all equal), and the quality gates; a refusal from any of them builds and pushes nothing.
- The quality gates are `check_code`, `test_all`, the formatter and linter, and `cabal build all` /
  `cabal test all` with `--ghc-options=-Werror` in `core/` and `demo/`. The formatter's source list is
  split into argv chunks under `_FORMATTER_ARGV_BUDGET` characters of `subprocess.list2cmdline`, so no gate
  exceeds the Windows `CreateProcess` 32,767 character limit.
- Concurrent flavors both run to completion, every published flavor's `published and validated <digest>`
  line is printed, and every failed flavor is reported by label in one final error when each failure has
  a friendly message; a failure without one (a `KeyError`) re-raises unchanged with its traceback.
  `--sequential` stops at the first failure and builds nothing after it.
- `hostbootstrap update` is the explicit pipx update surface.
- `docker_ops.py` is the only place Docker is invoked.
- `_FriendlyGroup` turns the project's own refusal types into one-line errors; a `KeyError` is a
  programming error and keeps its traceback. `--context` and `--project-root` default to the working
  directory at invocation, not at import.

#### Validation

`poetry run python -m hostbootstrap.test_all` executes these cases in `tests/python_floor/test_cli.py`:

- `test_maintainer_authority_requires_each_repository_condition` covers the synthetic passing checkout
  and each individual refusal. `test_base_authority_architecture_and_quality_precede_docker` pins both
  commands' ordered preflight; `test_base_preflight_failure_makes_no_docker_mutation` covers each refusal.
- `test_native_architecture_requires_request_host_and_engine_match` includes the engine mismatch.
  `test_quality_gates_run_the_python_and_core_commands` pins literal labels, argv, and cwd;
  `test_style_gates_run_before_the_cabal_legs` pins style ordering.
- `test_formatter_argv_is_chunked_under_the_windows_budget` covers quoted lengths, source membership,
  chunk labels, and an oversized path. Single chunks retain their labels in
  `test_style_gates_enumerate_sources_and_skip_the_modules_fourmolu_cannot_read`.
- `test_concurrent_flavors_interleave_and_sequential_flavors_finish_in_order` proves both schedules.
  `test_failed_flavor_retains_other_publication_unless_sequential` proves partial publication reporting
  and fail-fast behavior. `test_concurrent_failures_report_every_flavor_or_preserve_programming_error`
  proves aggregate messages and original exception preservation.
- `test_friendly_group_preserves_key_errors` includes an argument-free error;
  `test_friendly_group_reraises_unknown_file_not_found` preserves an unrecognized launch exception.
- `test_base_default_context_follows_invocation_directory` covers both base commands after `chdir`;
  `test_default_project_root_is_current_directory` covers `build` after `chdir`.
  `test_run_threads_explicit_cabal_selection_and_offline` pins selection and offline forwarding.
- `test_build_then_publish_smokes_before_and_after_registry_mutation` pins local smoke, push, pull,
  digest lookup, and smoke against the published digest in order.

The preceding Linux CPU gate covered digest
`ac8dff76e3a45fd5d8c4b7f169f7be50afe889c1100c2cc319ead6b0f4abc979` on 2026-10-26;
that evidence was superseded by the formatter inventory change below.

The Phase 3.8 direct-WSL change removes the interpreter's last CPP route; its obsolete
`_FORMATTER_UNREADABLE` entry is removed here with the formatter source inventory. On 2026-10-26,
the complete Python gate passed again on native Windows (376 tests, 6.77 seconds) and the same
Linux CPU container (376 tests, 7.18 seconds), each with 1,585/1,585 statements and 460/460 branches
covered. The canonical covered-source digest below was remeasured after that source change.

#### Remaining Work

None.

### Sprint 1.4: The Python quality gate [Done]

**Status**: Done
**Implementation**: `hostbootstrap/check_code.py`, `hostbootstrap/test_all.py`, `pyproject.toml`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Make the Python half's gate one command with no bypass.

#### Deliverables

- `check_code` runs `ruff check`, then `black --check`, then `mypy`, over `hostbootstrap`, each as
  `sys.executable -m <tool>` with cwd the repository root, so the locked venv's tools check the checkout
  from any working directory.
- `test_all` sets the `HOSTBOOTSTRAP_TEST_ALL` sentinel and invokes pytest in-process; forwarded
  options (`-k`, `-m`, `-q`) retain their pytest meaning, and a forwarded path or node id replaces
  the default `tests` target.
- `tests/conftest.py` requires the sentinel, so there is one supported suite entry point.
- An unfiltered `test_all` run measures line and branch coverage of `hostbootstrap` and fails below
  `fail_under = 100`, so the host static gate holds the coverage floor rather than a separate manual
  command.
- `pyproject.toml` declares no pytest marker that no test applies, and its `description` names the thin
  host bootstrapper for project binaries.

#### Validation

`tests/python_floor/test_dev_runners.py` contains these cases under the supported Python runner:

- `test_check_code_main_success_and_fail_fast` pins the locked interpreter's exact module argv;
  `test_check_code_run_returns_the_tool_exit_code` pins repository-root cwd.
- `test_test_all_main_sets_sentinel_and_forwards_args` pins the sentinel and `-k` forwarding;
  `test_test_all_forwards_paths_and_options` covers paths, node ids, and option values.
- `test_test_all_enforces_coverage_after_a_passing_full_run` covers passing and failing coverage and
  pytest failure propagation. `test_test_all_filtered_run_does_not_measure_partial_coverage` covers
  argument-bearing invocations.
- `test_coverage_reload_orders_real_dependencies_before_their_consumers` checks dependency ordering
  using actual imported modules. `test_module_entrypoints_exit` covers the module entry points without
  starting a nested measured suite.

On 2026-10-26, `poetry run python -m hostbootstrap.check_code` and the unfiltered
`poetry run python -m hostbootstrap.test_all` pass on native Windows (Python 3.14.7, Poetry 2.4.1)
and the CPU-only Ubuntu 24.04 container `hostbootstrap-cpu-gate-20261026` (Python 3.12.3,
Poetry 2.5.1, Linux 6.18.33.2 WSL2 kernel). Each test run passes 376 cases with 100% coverage:
1,585/1,585 statements and 460/460 branches. These are the Python legs of the host static gate.

The complete native Windows host static gate also passes: `cabal test all --test-options=--hide-successes`
from `core/` passes all 2,550 cases in 367.80 seconds; plain `cabal test all` from `demo/` passes its
consumer suite and its included 2,550 core cases (404.96 seconds), alongside the two Python legs above.
The Cabal commands initialize a UTF-8 console with `chcp 65001` and restore its original code page.
The provider-live component reports its declared unrequested-lane `Unsupported`, without claiming a
live provider run. An earlier standalone core attempt reported four failed cases; the subsequent full
standalone run and the demo's included core run pass. No failure cause is inferred from the rerun.

The CPU container has no NVIDIA file markers or GPU device and its real detector reports `linux-cpu` /
`amd64`. It runs the working-tree files in a native Linux checkout with its own in-project Poetry venv.
`HostBootstrap.Digest.measurePathSetDigest` measures `hostbootstrap`, `tests` and `pyproject.toml` as
`ac8dff76e3a45fd5d8c4b7f169f7be50afe889c1100c2cc319ead6b0f4abc979`; the tested Linux checkout's
byte-framed path/content measurement agrees. No baseline confirmation is claimed from the Windows
Python run alone.

On 2026-10-26, the declared Linux Python gate in `hostbootstrap-cpu-gate-20261026` with Python 3.12.3
and Poetry 2.5.1 records passing both commands over the covered-tree digest
`816a21c91f8455bdc87f2d4d820bedd23589c364e87a4fd8e99eaf6cb971571f`.

On 2026-11-01, covered-source evidence is re-established after the named Context formatter path and its
existing enumeration regression follow the declared source home. The exact Linux commands from the
repository root pass in order: `poetry run python -m hostbootstrap.check_code` exits zero in 0.9846372
seconds at 03:07:10-03:07:11 UTC; unfiltered `poetry run python -m hostbootstrap.test_all` passes all
376 cases in 5.34 seconds with 100% statement and branch coverage, no misses or partial branches, and
parent exit zero at 03:07:15-03:07:21 UTC. The host is the x86_64 Ubuntu 24.04 CPU container
`hostbootstrap-plan-gate-20261029` on WSL2 Linux 6.18.33.2, Python 3.12.3 and Poetry 2.4.3.

Native Windows also passes the same two commands with Python 3.14.3 and Poetry 2.4.1: checks exit
zero in 4.394 seconds; all 376 cases pass in 5.86 seconds, parent exit zero, with 1,585 statements,
zero misses, 460 branches, zero partial branches and 100% coverage. After both commands pass,
`HostBootstrap.Digest.measurePathSetDigest` from the actual compiled ownership unit measures
`hostbootstrap`, `tests` and `pyproject.toml` on each host. Both independently return
`43460ba7dd0f5e74500d3c40fdc1784031a67dccf7a60f1a86b66c01c109bfb3`, with exit zero and empty
stderr (Linux 0.202841477 seconds at 03:07:49 UTC; native 1.3121 seconds). This uses the canonical
path/content framing and cache exclusions, without a copied source module or hash reimplementation.
All 26 covered Python files match between the hosts; only the two declared files change. This is
covered-source evidence revalidation, with no change to the Python-floor contract.

The restored phase/sprint status and current covered-source evidence passed all 17 `DocValidatorSpec`
cases in 4.10 seconds on 2026-11-01 at 03:10:51-03:11:07 UTC, with explicit completion, Cabal PASS
and parent exit zero. The header has one current evidence row, and its canonical digest matches the
unchanged covered Python tree.

On 2026-11-01, the provider source census includes physical `core/hostbootstrap-core/src`, `core/hostbootstrap-core/internal`, and `demo/src`
sources. The Python test changes six nonempty lines only; its AST is unchanged outside the source-list
assignment, with every forbidden-name, caller-use and parser control retained. The covered edit expires
the prior evidence digest `43460ba7dd0f5e74500d3c40fdc1784031a67dccf7a60f1a86b66c01c109bfb3`;
the same quality contract is revalidated here before dependent work continues.
Native Windows Python 3.14.3 and Poetry 2.4.1 passed the exact supported checks with parent exit zero
in 2.512 seconds and all 376 unfiltered tests in 5.50 seconds (command 7.087 seconds), parent exit zero.
Coverage is 1,585 statements and 460 branches, with zero misses or partial branches and 100% coverage.
The Linux CPU host's Python 3.12.3 and Poetry 2.4.3 passed the exact checks at 05:28:34-05:28:35 UTC,
parent exit zero in 0.7297032 seconds, then all 376 unfiltered tests at 05:28:38-05:28:44 UTC in 5.64
seconds (command 6.4686031 seconds), parent exit zero with the same complete coverage.
The canonical compiled `HostBootstrap.Digest.measurePathSetDigest` over this phase's declared paths
returns `0d111e033fc7e7ed6ed0161f4021889092eb9fecb68c1ff73ee8d08badd905b7` on both hosts:
native at 05:27:14-05:27:15 UTC, exit zero in 1.4733 seconds with empty stderr, and Linux at
05:28:48-05:28:50 UTC, exit zero in 0.225019883 seconds. The native invocation resolves its actual
GHC 9.12.4 store/local databases and `ownership-internal` unit; neither measurement copies the source
or reimplements the hash. The header retains exactly one current evidence field for this matching digest.

The restored status and current covers digest passed all 17 DocValidator cases within a combined
19-case reader/census/documentation selection on 2026-11-01 at 05:31:22-05:31:42 UTC. The selection
passed in 4.68 seconds with explicit Cabal PASS and parent exit zero. The header and README agree on
Done, with one current evidence field and the matching new covered-source digest.

#### Remaining Work

None.

### Sprint 1.5: One architecture value in the bootstrapper [Done]

**Status**: Done
**Implementation**: `hostbootstrap/substrate.py`, `hostbootstrap/base_image.py`, `hostbootstrap/docker_ops.py`,
`hostbootstrap/prereqs.py`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/python_haskell_boundary.md`

#### Objective

Architecture is the third closed value in the bootstrapper's vocabulary, beside the substrate name and
the image flavor. The two supported architectures are the only ones expressible, one alias table is the
single mapping into them, and every function downstream of that table takes the narrowed value rather
than re-deriving validity from text.

#### Deliverables

- `Arch` joins `SubstrateName` and `Flavor` as a closed enumeration in `hostbootstrap/substrate.py`.
- `Substrate.arch` and every tag, reference, build-argument, and download-URL producer take `Arch`.
- One alias table (`_ARCH_ALIASES`, read through `parse_arch`) maps every architecture spelling read from the host machine string or the Docker engine into `Arch`, including the Apple Silicon prerequisite check `prereqs._check_macos_arm64`, which accepts the host exactly when `parse_arch(platform.machine())` is `Arch.ARM64`; the operator `--arch` flag accepts only the canonical `Arch` values through `click.Choice`, and the build-argument boundary re-derives no validity, because its input is already narrowed.
- `normalize_architecture` in `docker_ops.py` reads that one table, so the host boundary and the Docker-engine boundary answer with the same value.
- The base-image tables keyed by architecture (`_NODE_ARCH`, `_GHCUP_ARCH`, `_AWS_ARCH`, `_PULUMI_ARCH`, `_GO_ARCH`, `_PURESCRIPT_ASSET`) are total `Mapping[Arch, str]`, so a lookup cannot miss. The bootstrapper's `_GHCUP_DOWNLOADS` is keyed by platform and `Arch` and carries pinned rows for linux/amd64, linux/arm64 and windows/amd64 only; any other pair refuses with `no pinned GHCup download for <platform>/<arch>`.
- The check runner's targets are exactly the package it checks, so no tool configuration names a path that holds nothing and no tool carries a comment explaining a skip.

#### Validation

`tests/python_floor/test_substrate.py`'s `test_one_alias_table_serves_the_host_and_the_docker_engine` applies every
architecture alias to both boundaries. `tests/python_floor/test_prereqs.py`'s parametrized `test_macos_checks`
accepts ARM64 aliases, including uppercase and padded spellings, and refuses `x86_64` with the
Apple Silicon message. `tests/python_floor/test_bootstrap.py`'s
`test_verified_ghcup_download_rejects_unpinned_platform_arch` proves the pinned-download boundary.
`poetry run python -m hostbootstrap.check_code` checks the narrowed signatures under strict mypy.
The dated Python gate and line-and-branch coverage evidence are recorded in Sprint 1.4.

#### Remaining Work

None.

### Sprint 1.6: One way to run a command in the bootstrapper [Done]

**Status**: Done
**Implementation**: `hostbootstrap/process.py`, `hostbootstrap/prereqs.py`, `hostbootstrap/self_update.py`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/python_haskell_boundary.md`

#### Objective

One module launches every subprocess the bootstrapper runs, and says what happened in one vocabulary.
A synchronous sibling of the asynchronous runner serves the callers that have no event loop, so each of
them keeps its own error type instead of re-deriving the mechanics of running a command, deciding
whether it failed, and saying which kind of failure it was.

#### Deliverables

- `process.py` carries a synchronous probe that returns a completed result or a statement that the command could not be executed at all, and a synchronous checked runner that raises on either.
- The child's stdio disposition is a closed value, so a caller names capture or inheritance rather than setting a pair of booleans.
- The prerequisite checks, substrate detection, self-update, the check runner, the maintainer quality gates, and the Windows binary handoff call them and wrap one outcome into their own error type.
- No module outside `process.py` imports `subprocess`.
- The distinction between 'ran and failed', 'could not be run' and 'timed out' survives in the outcome rather than in which exception was caught, for both runners: the asynchronous `run` reports an executable it cannot launch as `CommandError(CommandUnavailable(argv, reason))` on every platform (Windows raises `FileNotFoundError` with `filename=None`), and the CLI's missing-binary hint reads `argv[0]` from that outcome.
- Both runners decode child output as UTF-8 with `errors="replace"`, so `probe` never raises for a child's bytes.
- When a drain task of `run` raises, `run` kills the child if it is still running, awaits it, and re-raises; `_drain` reads bounded chunks rather than unbounded lines and mirrors with `errors="replace"`.

#### Validation

`poetry run python -m hostbootstrap.test_all` executes these cases in `tests/python_floor/test_process.py`:

- `test_probe_reports_a_timeout_distinct_from_an_unavailable_command` exercises both stdio rows with
  a real timed-out child, including the checked-runner outcome.
- `test_probe_replaces_undecodable_output_and_merges_environment` pins replacement decoding and
  parent environment inheritance. `test_run_captures_stdout_stderr_env_and_quiet` proves quiet capture;
  `test_run_mirrors_output_with_a_prefix` proves non-quiet output.
- `test_run_captures_lines_larger_than_the_stream_limit` captures a 200,000-byte line;
  `test_drain_preserves_split_utf8_and_replaces_for_the_mirror_encoding` covers split UTF-8 and a
  restricted mirror encoding.
- `test_run_reports_an_executable_it_cannot_launch` pins the asynchronous launch refusal.
  `test_run_reaps_the_child_when_the_mirror_fails` observes the real child's exit;
  `test_run_awaits_an_already_exited_child_on_drain_failure` covers the completed-child branch.

`tests/python_floor/test_cli.py`'s `test_missing_docker_launch_has_its_install_hint` pins the operator hint.
`tests/python_floor/test_prereqs.py`'s `test_required_probe_timeout_reports_timeout` and
`tests/python_floor/test_self_update.py`'s `test_self_update_renders_timeout` pin timeout-specific refusal text.
The dated Python gate and 100% line-and-branch coverage evidence are recorded in Sprint 1.4.

#### Remaining Work

None.

### Sprint 1.7: The bootstrapper's detection is the one the binary uses [Done]

**Status**: Done
**Implementation**: `hostbootstrap/substrate.py`, `hostbootstrap/bootstrap.py`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/python_haskell_boundary.md`

#### Objective

Something must detect the host before the binary exists, and § M gives that job to the bootstrapper.
It passes what it found to the binary it launches, so one classification of one host has one author.

#### Deliverables

- The bootstrapper hands its detected substrate and architecture to the binary through the documented invocation-context seam.
- Each seam value is one spelling of a closed vocabulary, named by a constant rather than written at the call site.
- The seam is set explicitly on the launched child — `execve` on POSIX, the child's environment on Windows — rather than left in the ambient environment to be read opportunistically.
- `documents/architecture/python_haskell_boundary.md` states which side detects, which side receives, and what a directly invoked binary sees instead.

#### Validation

The host static gate. The suite pins both handoff shapes carrying the pair, and pins that the detected
substrate reaches the seam rather than a constant. Dated evidence: `ruff`/`black`/`mypy` clean and
`251 passed` at 100% line coverage, on x86_64 Ubuntu 24.04.4 LTS with Python 3.12.3 and Poetry 2.4.1
(2026-09-12). The consuming half is Sprint 3.10: the binary reads the pair when it is set and runs its
own detection when it is invoked directly.

#### Remaining Work

None.

### Sprint 1.8: The self-update freshness check compares the commit pip would install [Done]

**Status**: Done
**Implementation**: `hostbootstrap/self_update.py`, `hostbootstrap/cli.py`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/self_update.md`

#### Objective

`hostbootstrap update --check` answers whether the installed commit equals the commit pip would install
for the ref being compared, and every way the check cannot complete is a `SelfUpdateError` with its own
message, never a traceback.

#### Deliverables

- `parse_direct_url` turns text that is not JSON into `SelfUpdateError("installed direct_url.json is
  malformed.")`, and each malformed shape raises its own message: a non-object document (`is malformed`),
  non-object `vcs_info` (`malformed VCS metadata`), a git source missing `url` or `commit_id`
  (`missing git source metadata`), a non-string `requested_revision` (`malformed requested revision`).
- `remote_commit` queries fully qualified refs (`refs/heads/<ref>`, `refs/tags/<ref>`,
  `refs/tags/<ref>^{}`) and chooses by exact name: the branch first, then the peeled tag, then the
  unpeeled tag, mirroring pip's resolution order; output with no exact match is refused with
  `SelfUpdateError`.
- When `--ref` is not given explicitly, `check_status` compares against the installed
  `requested_revision` (falling back to `main`), and the CLI prints the ref it compared against.

#### Validation

`poetry run python -m hostbootstrap.test_all` executes these cases in `tests/python_floor/test_self_update.py`:

- `test_parse_direct_url_rejects_malformed` pairs malformed JSON and metadata shapes with their
  specific refusal text.
- `test_remote_commit_invokes_git` pins all three qualified refs;
  `test_parse_ls_remote_selects_exact_branch_before_tag` covers exact branch precedence, lightweight-tag
  fallback, unmatched output, and ambiguity refusal.
  `test_parse_ls_remote_prefers_peeled_annotated_tag_commit` covers peeled-tag selection.
- `test_check_status_compares_installed_to_remote` uses different commits and records the ref;
  `test_check_status_selects_the_installed_or_explicit_ref` covers the installed revision, `main`
  fallback, and explicit override.

In `tests/python_floor/test_cli.py`, `test_update_check_reports_up_to_date` and
`test_update_check_reports_available_update` assert the compared ref is printed for both results.
The dated Python gate evidence is recorded in Sprint 1.4.

#### Remaining Work

None.

### Sprint 1.9: Python-only floor validation [Done]

**Status**: Done
**Implementation**: `hostbootstrap/check_code.py`, `tests/python_floor`, `tests/conftest.py`,
`tests/test_haskell_source_guards.py`
**Substrates**: none
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Exercise the early Python bootstrapper with Python fixtures and the supported suite runner.

#### Deliverables

- The Python-floor suite is the directory `tests/python_floor`. It owns the host floor, CLI and handoff
  fixtures, toolchain and process behavior, Python packaging metadata, self-update, and suite-runner checks,
  and the existing Python runner selects it by path.
- The cases that read Haskell provider or consumer source (`tests/test_haskell_source_guards.py`) sit outside
  the floor directory, so the floor test path needs neither `core/` nor `demo/`.
- The full-checkout no-argument runner retains its coverage threshold. Each new surface adds its
  tests when its implementation exists.
- `hostbootstrap.check_code --floor` scopes Ruff, Black, and mypy to `check_code.FLOOR_SOURCES`, the floor
  source files. The unqualified invocation checks the whole Python package for the complete-checkout gate.

#### Validation

`poetry run python -m hostbootstrap.test_all` executes these cases in `tests/python_floor/test_dev_runners.py`:

- `test_check_code_floor_scopes_every_tool_to_the_floor_sources` runs `main(["--floor"])` and requires Ruff,
  Black, and mypy to run in order over exactly `FLOOR_SOURCES` and not over the package directory.
- `test_check_code_rejects_unknown_arguments` requires a usage error before any tool runs.
- `test_floor_sources_agree_with_the_phase_one_evidence_set` requires the floor source list to equal the
  `hostbootstrap/` paths of this phase's `**Evidence covers**` and requires `tests/python_floor`,
  `tests/conftest.py`, and `pyproject.toml` to be named there as well.
- `test_check_code_main_success_and_fail_fast` keeps the unqualified invocation scoped to the whole package.

On 2026-12-07 a Python-only copy of the checkout, built without `core/` and `demo/` and with its own
`poetry install` environment, ran `poetry run python -m hostbootstrap.check_code --floor` (ruff, black, and
mypy over 10 source files, all clean) and `poetry run python -m hostbootstrap.test_all tests/python_floor`
(321 passed). In the full checkout the complete-checkout legs also passed: the unqualified `check_code` over
12 source files, and `poetry run python -m hostbootstrap.test_all` with 387 tests at 100% coverage.

#### Remaining Work

None.

### Sprint 1.10: The CLI help renders on a cp1252 console [Done]

**Status**: Done
**Implementation**: `hostbootstrap/cli.py`, `tests/python_floor/test_cli.py`
**Substrates**: linux-cpu
**Contracts checked**: `documents/languages/python.md`

#### Objective

Every help page Click renders for the bootstrapper's command tree encodes in the Windows ANSI code page
(cp1252), so `hostbootstrap --help` and each subcommand's `--help` print on a native-Windows console or a
redirected stdout instead of raising `UnicodeEncodeError`. The help text itself is ASCII; the bootstrapper
does not depend on the console's encoding to show its own usage.

#### Deliverables

- Every string Click renders as help in `hostbootstrap/cli.py` is ASCII: the docstring of each command and
  group registered on `main` (including `check-code`, `test-all`, `base`, `base build` and
  `base build-and-push`) and every option `help=` text. Arrows are written `->` and dashes `-`.
- A test walks the whole command tree with the maintainer commands enabled and asserts each command's
  `help` and `short_help` and each parameter's `help` encode as cp1252, so a non-encodable character
  added later fails the suite.

#### Validation

`poetry run python -m hostbootstrap.test_all` executes these cases in `tests/python_floor/test_cli.py`:

- `test_help_renders_under_cp1252` enables maintainer commands and renders top-level, base-group,
  base-build, and base-build-and-push help through `CliRunner(charset="cp1252")`. Every invocation exits
  successfully without an exception; top-level help lists `check-code` and `test-all`.
- `test_help_text_is_cp1252_encodable` visits every command, subcommand, and parameter with maintainer
  commands enabled, requiring ASCII text and successful cp1252 encoding for all help strings.

The dated clean Python code check and test results are recorded in Sprint 1.4.

#### Remaining Work

None.


### Sprint 1.12: Measure the Python floor inputs [Done]

**Status**: Done
**Implementation**: none; this sprint reruns the phase's declared gate
**Substrates**: linux-cpu
**Contracts checked**: `DEVELOPMENT_PLAN/README.md`

#### Objective

Measure the Python bootstrapper paths used by the floor gate and record the evidence digest.

#### Deliverables

- The phase records the measured path digest with its gate result.

#### Validation

On 2026-12-03 `poetry run python -m hostbootstrap.check_code` passed (ruff, black, mypy over 12 source files) and
`poetry run python -m hostbootstrap.test_all` passed 384 tests at 100% coverage. That full-checkout run and the paths it covered are dated below.

Earlier full-checkout Python gate evidence, recorded before the proof was scoped to the Python floor:

2026-12-03 ; native Ubuntu x86_64 gate host (Linux 7.0.0-44-generic), Python 3.12 and Poetry from the repository environment ; `poetry run python -m hostbootstrap.check_code` and `poetry run python -m hostbootstrap.test_all` from the repository root (coverage 100%) ; pass ; covers 542da48355ed8fa29dd3c8f7a41c1cdd97f377a4e2bcf2bf80e0634246b98cb5.

#### Remaining Work

None.

### Sprint 1.13: Native project selection mutation proof [Done]

**Status**: Done
**Implementation**: `hostbootstrap/check_code.py`, `tests/python_floor/test_bootstrap.py`,
`tests/python_floor/native_selection_mutation.json`, `quality/scopes/1.yaml`
**Substrates**: linux-cpu
**Contracts checked**: [mutation and gate evidence](../documents/engineering/gate_evidence.md), [plan standard](development_plan_standards.md).

#### Objective

Bind a reviewed, buildable source variant in which the selected Cabal executable and package identity disagree to one exact case in tests/python_floor/test_bootstrap.py.

#### Deliverables

A registered source variant, stable case selection and independent assertion for this phase. The
floor check and evidence cover the Python base-command modules the floor CLI imports. The floor
suite exercises those commands with Python fixtures.

#### Validation

On 2026-12-14 on native Ubuntu 24.04.5 x86_64 with Python 3.12.3 and Poetry 1.8.2, Ruff, Black and
strict mypy passed over all 12 floor modules. The exact floor selection passed all 323 cases in
1.63 seconds from the Python prefix without the core or demo. The first sweep reported 35
maintainer-command failures because the isolated checkout lacked its Git directory. After
initializing the checkout metadata, all 35 exact case IDs passed before the final full sweep.

In `tests/python_floor/test_bootstrap.py`, “test_run_refuses_selected_executable_mismatch_before_bootstrap”
passed on the unmodified candidate. The registered variant installed its own Poetry environment,
compiled with Python's bytecode compiler and loaded the changed source from the isolated checkout.
It failed the single selected case at “native bootstrap started before project identity was admitted”.
The target file SHA-256 values were b936f37d060fd779a3d8174d6b1afe03fd2634cbfce9dbf4498302484b3cb291
for the baseline and 564b5ed82ca4da0b282092edcba0f68b28e0506f051f00f310747742491bfa5c for the variant.
The mutant checkout was removed. The authored inventory recorded the 323 selected IDs, and both
the working tree and the prefix measured the same phase identity.

#### Remaining Work

None.

### Sprint 1.14: Re-run the phase gate after the publisher census [Done]

**Status**: Done
**Implementation**: none; this sprint reruns the phase's declared gate
**Substrates**: linux-cpu
**Contracts checked**: `DEVELOPMENT_PLAN/README.md`

#### Objective

Restore the completion evidence that Sprint 23.13 expired by adding `hostbootstrap/source_census.py` and
`tests/python_floor/test_source_census.py` and by editing `hostbootstrap/cli.py`, `hostbootstrap/check_code.py`
and `tests/python_floor/test_cli.py`, paths in this phase's `**Evidence covers**` set. This is evidence expiry
under § C, not a design-error reopening.

#### Deliverables

- Run the declared gate: `poetry run python -m hostbootstrap.check_code --floor` and
  `poetry run python -m hostbootstrap.test_all tests/python_floor` from the repository root, then the native
  selection mutation on the original and the isolated mutated prefix.
- Re-record `**Gate evidence**` with the new `**Evidence covers**` digest and set the phase `Done`.

#### Validation

On 2026-12-15 on native Ubuntu 24.04.5 x86_64 (matt-caledon-desktop) with Python 3.12.3 and Poetry 1.8.2, after
Sprint 23.13 landed, the declared gate ran from two isolated Python-only prefixes staged from the working tree. Each
prefix held `hostbootstrap/`, `tests/`, `pyproject.toml`, `poetry.lock`, `poetry.toml`, this phase's scope manifest and
document, the shared profile and the two standards the digest reads, an initialized checkout metadata directory and its
own copy of the repository's Poetry environment with the editable install pointed at the prefix. Neither held `core/`
or `demo/`.

`poetry run python -m hostbootstrap.check_code --floor` passed Ruff, Black and strict mypy over all 13 floor modules in
4.2 seconds; the thirteenth module is `hostbootstrap/source_census.py`. `poetry run python -m hostbootstrap.test_all
tests/python_floor` passed all 383 cases in 1.72 seconds, 50 of them in the new `tests/python_floor/test_source_census.py`.
A first staging that linked the repository's environment into the prefix instead of copying it failed 41 floor cases,
because the maintainer-command authority requires the interpreter to live inside the checkout. That was a defect of the
staging, not of the sources; the copied environment passed every case.

The registered variant `disregard-selected-executable-identity` ran on the original and on an isolated mutated prefix.
`poetry run python -m hostbootstrap.test_all tests/python_floor/test_bootstrap.py::test_run_refuses_selected_executable_mismatch_before_bootstrap`
passed on the original prefix (1 case in 0.07 seconds) and failed alone on the mutated prefix at “native bootstrap
started before project identity was admitted”. The target `hostbootstrap/bootstrap.py` measured SHA-256 b936f37d060fd779a3d8174d6b1afe03fd2634cbfce9dbf4498302484b3cb291 for
the baseline and 564b5ed82ca4da0b282092edcba0f68b28e0506f051f00f310747742491bfa5c for the variant, the values Sprint 1.13 recorded, so the mutation target did not change.

The Phase 1 covers digest measured 2bc503438a3d38893f2bb6ec2b62d027754066f2aa14c4954bfb73a62b678bcb in the working tree and in the original prefix, and
f243ec48d8c87bf560b76e2f8b28684102ad5035d254cd4ece2377851cdb13c8 in the mutated prefix. In the working tree `poetry run python -m hostbootstrap.check_code` passed over 13
files and `poetry run python -m hostbootstrap.test_all` passed 463 tests at 100% statement and branch coverage over 1,700
statements and 478 branches.

#### Remaining Work

None.

### Sprint 1.15: Re-run the declared gate under the one-machine standards [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: linux-cpu
**Contracts checked**: [development plan standards](development_plan_standards.md)

#### Objective

The one-machine-per-phase standards (§ A, § C, § II) revise the standards file that every deferred phase's
covers digest measures, which expires this phase's recorded gate evidence under § C. Re-run the phase's declared
gate unchanged on the one machine that closes it, then record the covers digest it measures.

#### Deliverables

- The declared `**Gate**` of this phase, run unchanged, with every command passing on one machine.
- A `**Gate evidence**` row naming that machine and the digest `hostbootstrap-quality digest` measures for this
  phase.

#### Validation

Run the declared gate. Record the date, the machine, each command, its totals, and the covers digest measured
before and after the run so the row names the tree it tested. Nothing in this phase's behavior changes with the
standards edit.

On 2026-12-17 on native Ubuntu 24.04.5 x86_64 (matt-caledon-desktop) with Python 3.12.3 and Poetry 1.8.2, the declared
gate ran unchanged from two isolated Python-only prefixes staged from the working tree: `hostbootstrap/`, `tests/`,
`pyproject.toml`, `poetry.lock`, `poetry.toml`, this phase's scope manifest and document, the shared profile and the two
standards the digest reads, an initialized checkout metadata directory and a copy (not a link) of the Poetry
environment with the editable install pointed at the prefix. Neither held `core/` or `demo/`. The repository's Poetry
environment had been removed, so `poetry install` recreated it first, which also rewrote the untracked `poetry.lock`.

`poetry run python -m hostbootstrap.check_code --floor` passed Ruff, Black and strict mypy over all 13 floor modules.
`poetry run python -m hostbootstrap.test_all tests/python_floor` passed all 383 cases in 2.18 seconds. The registered
variant `disregard-selected-executable-identity` ran on the original and on an isolated mutated prefix:
`poetry run python -m hostbootstrap.test_all tests/python_floor/test_bootstrap.py::test_run_refuses_selected_executable_mismatch_before_bootstrap`
passed on the original prefix (1 case in 0.07 seconds) and failed alone on the mutated prefix at “native bootstrap
started before project identity was admitted”. The target `hostbootstrap/bootstrap.py` measured SHA-256
b936f37d060fd779a3d8174d6b1afe03fd2634cbfce9dbf4498302484b3cb291 for the baseline and
564b5ed82ca4da0b282092edcba0f68b28e0506f051f00f310747742491bfa5c for the variant, the values Sprint 1.13 recorded.

The Phase 1 covers digest measured 5f3c52037c449e6e39b0961285f4e317510a19e2883c49efe35c4a54b6e48589 in the working tree
before the run, in the original prefix, and in the working tree after it, and
b2ffe772230e26a362c142c984d82a0b6a66cd7ecc4b0c7d27e4f26b941cf4cb in the mutated prefix. In the working tree
`poetry run python -m hostbootstrap.check_code` passed over 13 files and `poetry run python -m hostbootstrap.test_all`
passed 463 tests at 100% statement and branch coverage over 1,700 statements and 478 branches in the runner's own report.

#### Remaining Work

None.

## Recorded runs

These dated rows cover the commands and inputs recorded at the time.

**Gate evidence**: 2026-12-15 ; matt-caledon-desktop, native Ubuntu 24.04.5 x86_64 linux-cpu, Python 3.12.3, Poetry 1.8.2 ; `poetry run python -m hostbootstrap.check_code --floor` and `poetry run python -m hostbootstrap.test_all tests/python_floor` and `poetry run python -m hostbootstrap.test_all tests/python_floor/test_bootstrap.py::test_run_refuses_selected_executable_mismatch_before_bootstrap` from the isolated prefix roots ; pass ; covers 2bc503438a3d38893f2bb6ec2b62d027754066f2aa14c4954bfb73a62b678bcb

**Gate evidence**: 2026-12-14 ; matt-caledon-desktop, native Ubuntu 24.04.5 x86_64 linux-cpu, Python 3.12.3, Poetry 1.8.2 ; `poetry run python -m hostbootstrap.check_code --floor` and `poetry run python -m hostbootstrap.test_all tests/python_floor` and `poetry run python -m hostbootstrap.test_all tests/python_floor/test_bootstrap.py::test_run_refuses_selected_executable_mismatch_before_bootstrap` from the isolated prefix roots ; pass ; covers 227c296390b89e8e5ad4f74d66024727a086d75c258466416faf1a2203544ba7

**Gate evidence**: 2026-12-12 ; native x86_64 Ubuntu 24.04 desktop (Linux 7.0.0-44-generic), Python 3.12.3 with the Poetry environment installed in a Python-only checkout (no `core/` and no `demo/`) ; `poetry run python -m hostbootstrap.check_code --floor` and `poetry run python -m hostbootstrap.test_all tests/python_floor` from the repository root ; pass ; covers 844ac11cdd5a0e1181bf2a81b79c80b63bdc7f311f9f85081128dfee59c53e7c

## Remaining Work

None.

## Documentation Requirements

**Architecture contracts:**
- `documents/architecture/python_haskell_boundary.md` — the ownership boundary between the two halves,
  and the host-native build and invocation of the project binary.

**Engineering contracts:**
- `documents/engineering/testing.md` — the Python gate and the one supported suite entry point.
- `documents/engineering/build_release.md` — the base-image publish workflow and its pre-publish gates.
- `documents/engineering/base_image.md` — the operator publication command.
- `documents/engineering/self_update.md` — the pipx update surface and its freshness check.

**Cross-references to verify:**
- root `README.md` describes the two-language architecture and links to the boundary document.
- `CLAUDE.md` and `AGENTS.md` name the canonical development commands.
