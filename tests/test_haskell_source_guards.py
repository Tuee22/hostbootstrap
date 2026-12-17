"""Haskell source guards over the core package (not the Python floor).

These read the Haskell core tree and no consumer tree. A consumer holds the same rules in its own gate.
The publisher guards at the end of the module also read the shared quality package, whose
diagnostics and scope commands the publisher spells.
"""

from __future__ import annotations

import json
import re
from pathlib import Path

import pytest
from hostbootstrap import cli, source_census


def _strip_haskell_comments(source: str) -> str:
    """Blank comments while preserving source offsets, strings, and nested blocks."""
    tokens = re.compile(r"""'(?:\\.|[^'\\])'|"(?:\\.|[^"\\])*"|--[^\n]*|\{-""", re.DOTALL)
    delimiters = re.compile(r"\{-|-\}")
    characters = list(source)
    index = 0
    while token := tokens.search(source, index):
        index = token.end()
        if token.group().startswith(("'", '"')):
            continue
        if token.group() == "{-":
            depth = 1
            index = len(source)
            for delimiter in delimiters.finditer(source, token.end()):
                depth += 1 if delimiter.group() == "{-" else -1
                if depth == 0:
                    index = delimiter.end()
                    break
        for offset in range(token.start(), index):
            if characters[offset] != "\n":
                characters[offset] = " "
    return "".join(characters)


_HOST_PROCESS_FUNCTIONS = (
    "readProcessWithExitCode",
    "readProcess",
    "readCreateProcess",
    "proc",
    "shell",
    "callProcess",
    "rawSystem",
    "spawnProcess",
    "createProcess",
)


def _bare_literal_process_targets(source: str) -> list[tuple[int, str]]:
    pattern = re.compile(r"\b(?:" + "|".join(_HOST_PROCESS_FUNCTIONS) + r')\s+"[^/\\"]+"')
    stripped = _strip_haskell_comments(source)
    return [
        (source.count("\n", 0, match.start()) + 1, match.group())
        for match in pattern.finditer(stripped)
    ]


def _production_builder_use_count(source: str, builder: str) -> int:
    text = _strip_haskell_comments(source)
    # A declaration/export or import is not an expression consuming the builder.
    text = re.sub(r"(?ms)^module\s+\S+.*?\bwhere\b", "", text)
    text = re.sub(r"(?m)^import\b[^\n]*(?:\n[ \t]+[^\n]*)*", "", text)
    text = re.sub(r'"(?:\\.|[^"\\])*"', '""', text)
    declaration = re.compile(
        rf"^{re.escape(builder)}(?:\s*::[^\n]*|\b[^\n]*=[^\n]*)$", re.MULTILINE
    )
    expressions = declaration.sub("", text)
    return len(re.findall(rf"\b{re.escape(builder)}\b", expressions))


def test_haskell_host_processes_do_not_launch_bare_literal_commands() -> None:
    """A literal process target bypasses HostTool/AbsExe and is never allowed."""
    root = Path(__file__).resolve().parents[1]
    offenders: list[str] = []
    for source in (root / "core/hostbootstrap-core").rglob("*.hs"):
        for line_number, target in _bare_literal_process_targets(
            source.read_text(encoding="utf-8")
        ):
            offenders.append(f"{source.relative_to(root)}:{line_number}: {target.strip()}")
    assert offenders == [], "bare Haskell process targets:\n" + "\n".join(offenders)


def test_provider_surface_has_one_dispatch_and_no_definition_only_builders() -> None:
    """Hold rationale.md's 'A provider builder has a production consumer' contract."""
    root = Path(__file__).resolve().parents[1]
    core = root / "core/hostbootstrap-core"
    cabal = (core / "hostbootstrap-core.cabal").read_text(encoding="utf-8")
    production_sources = tuple((core / "src").rglob("*.hs")) + tuple(
        (core / "internal").rglob("*.hs")
    )
    source_texts = tuple(source.read_text(encoding="utf-8") for source in production_sources)
    production = "\n".join(source_texts)

    assert "HostBootstrap.HostTarget" not in cabal
    assert not (core / "src/HostBootstrap/HostTarget.hs").exists()
    for removed in (
        "runInTarget",
        "rebootDockerToReady",
        "classifyDockerReadiness",
        "classifyWsl2Readiness",
        "rebootVMArgs",
        "wslImportArgs",
        "wslTerminateArgs",
        "createVMArgs",
        "deviceListArgs",
        "addDiskDeviceArgs",
        "destroyVMArgs",
    ):
        assert removed not in production

    # Exports, imports, signatures, and defining equations prove no production use.
    incus_code = _strip_haskell_comments(
        (core / "src/HostBootstrap/Incus.hs").read_text(encoding="utf-8")
    )
    for retired in (
        "createVMArgs",
        "startVMArgs",
        "stopVMArgs",
        "deviceListArgs",
        "addDiskDeviceArgs",
        "destroyVMArgs",
    ):
        assert re.search(rf"\b{re.escape(retired)}\b", incus_code) is None, retired

    for builder in (
        "startVMArgs",
        "stopVMArgs",
        "execVMArgs",
        "pushFileArgs",
        "bcdeditHypervisorLaunchArgs",
        "wslInstallArgs",
        "wslExecArgs",
        "wslUnregisterArgs",
        "wslShutdownArgs",
    ):
        assert (
            sum(_production_builder_use_count(text, builder) for text in source_texts) >= 1
        ), builder


def _test_stanza_source_roots(cabal_text: str) -> set[str]:
    """The first ``hs-source-dirs`` segments of every test-suite and benchmark stanza."""
    roots: set[str] = set()
    in_tests = False
    for line in cabal_text.splitlines():
        if line and not line[0].isspace() and not line.startswith("--"):
            in_tests = line.split()[0].lower() in {"test-suite", "benchmark"}
        stripped = line.strip()
        if in_tests and stripped.startswith("hs-source-dirs:"):
            entries = stripped.split(":", 1)[1].replace(",", " ").split()
            assert entries, f"hs-source-dirs without an inline value: {line!r}"
            roots.update(entry.split("/")[0] for entry in entries)
    return roots


def test_unlinted_roots_are_exactly_the_cabal_test_roots() -> None:
    """The linter skips the roots the Cabal file gives its test suites, and only those."""
    synthetic = (
        "library\n  hs-source-dirs: src, internal/a\nexecutable tool\n  hs-source-dirs: app\n"
        "test-suite suite\n  hs-source-dirs: check, check/more\nbenchmark bench\n"
        "  hs-source-dirs: speed\n"
    )
    assert _test_stanza_source_roots(synthetic) == {"check", "speed"}
    repo = Path(__file__).resolve().parents[1]
    cabal = (repo / "core/hostbootstrap-core/hostbootstrap-core.cabal").read_text(encoding="utf-8")
    assert _test_stanza_source_roots(cabal) == set(cli._UNLINTED_ROOTS)


def test_named_formatter_exclusions_exist_in_the_core_tree() -> None:
    """Each module the formatter cannot read is a Haskell file of the core package."""
    repo = Path(__file__).resolve().parents[1]
    names = sorted(cli._FORMATTER_UNREADABLE)
    assert names
    assert [name for name in names if not (repo / name).is_file()] == []
    assert [name for name in names if not name.startswith("core/hostbootstrap-core/")] == []
    assert [name for name in names if not name.endswith(".hs")] == []


def _scope_inventory_argvs(scope_text: str) -> list[tuple[str, ...]]:
    """The ``inventory`` argv lines of a scope manifest, as tokens, without ``--offline``."""
    argvs: list[tuple[str, ...]] = []
    for line in scope_text.splitlines():
        stripped = line.strip()
        if stripped.startswith("argv: [") and stripped.endswith("]"):
            tokens = tuple(
                part.strip().strip('"') for part in stripped[len("argv: [") : -1].split(",")
            )
            if "inventory" in tokens:
                argvs.append(tuple(token for token in tokens if token != "--offline"))
    return argvs


def test_publisher_selections_are_the_reviewed_scope_commands() -> None:
    """The publisher asks the shared tool the questions the reviewed scope manifests record."""
    synthetic = (
        "    argv: [cabal, run, --offline, tool, --, inventory, --root, .., --flag, +x]\n"
        "    argv: [cabal, run, tool, --, verify, --root, ..]\n"
    )
    assert _scope_inventory_argvs(synthetic) == [
        ("cabal", "run", "tool", "--", "inventory", "--root", "..", "--flag", "+x")
    ]
    repo = Path(__file__).resolve().parents[1]
    asked = sorted(
        (
            source_census.inventory_command(source_census.CORE),
            source_census.inventory_command(source_census.QUALITY),
        )
    )
    for scope in ("2", "23"):
        manifest = (repo / "quality" / "scopes" / f"{scope}.yaml").read_text(encoding="utf-8")
        assert sorted(_scope_inventory_argvs(manifest)) == asked


#: Where the shared package spells each diagnostic the compatibility smoke asserts, and how the
#: smoke spells it. A rename in the shared package, or a typo in the smoke, fails here in the
#: fast suite instead of in an image build.
_SMOKE_SPELLINGS: tuple[tuple[str, str, str | None], ...] = (
    (
        "quality/source-app/Main.hs",
        "source has no owning component: ",
        "source has no owning component: src/Fresh.hs",
    ),
    ("quality/source-app/Main.hs", "missing component: ", "missing component: exe:consumer-tool"),
    ("quality/source-app/Main.hs", "unexpected component: ", None),
    ("quality/source-app/Main.hs", '"Verified "', "Verified ${n} copied inputs"),
    ("quality/source-app/Main.hs", ' copied inputs"', "Verified ${n} copied inputs"),
    (
        "quality/source/HostBootstrap/Quality/Artifacts.hs",
        ": copied bytes disagree with the audited source manifest",
        "quality/policy/readability.json: copied bytes disagree with the audited source manifest",
    ),
    (
        "quality/src/HostBootstrap/Quality/Policy.hs",
        "unknown policy release ",
        "unknown policy release 0.0.0.0; expected ${release}",
    ),
    (
        "quality/src/HostBootstrap/Quality/Policy.hs",
        "; expected ",
        "unknown policy release 0.0.0.0; expected ${release}",
    ),
    (
        "quality/src/HostBootstrap/Quality/Policy.hs",
        " has no governed contract at ",
        "has no governed contract at",
    ),
    ("quality/readability-app/Main.hs", "configuration error", '"configuration error"*'),
    (
        "quality/app/Main.hs",
        "Usage: hostbootstrap-quality docs --root",
        "Usage: hostbootstrap-quality docs --root",
    ),
    ("quality/parser/HostBootstrap/Quality/Report.hs", "analyzed inputs", "1 analyzed inputs"),
    (
        "quality/parser/HostBootstrap/Quality/Report.hs",
        '"outstanding"',
        "READ003 Hard (outstanding)",
    ),
    ("quality/policy/readability.json", "READ003", "READ003 Hard (outstanding)"),
)


def test_smoke_diagnostics_are_spelled_by_the_shared_tools() -> None:
    """Every diagnostic the smoke asserts is one the shared package still spells."""
    repo = Path(__file__).resolve().parents[1]
    smoke = (repo / "docker/compatibility-smoke.Dockerfile").read_text(encoding="utf-8")
    unspelled = [
        f"{path}: {fragment!r}"
        for path, fragment, _asserted in _SMOKE_SPELLINGS
        if fragment not in (repo / path).read_text(encoding="utf-8")
    ]
    unasserted = [
        f"smoke: {asserted!r}"
        for _path, _fragment, asserted in _SMOKE_SPELLINGS
        if asserted is not None and asserted not in smoke
    ]
    inconsistent = [
        f"{fragment!r} is not inside {asserted!r}"
        for _path, fragment, asserted in _SMOKE_SPELLINGS
        if asserted is not None and fragment.strip(' "') not in asserted
    ]
    assert unspelled + unasserted + inconsistent == []


def _manifest_entries(manifest: str, key: str) -> list[str]:
    """The entries of one top-level block list of a scope manifest, without their quotes."""
    entries: list[str] = []
    listed = False
    for line in manifest.splitlines():
        if line and not line[0].isspace():
            listed = line.rstrip() == f"{key}:"
        elif listed and line.startswith("  - "):
            entries.append(line[len("  - ") :].strip().strip('"'))
    return entries


def test_every_registered_mutation_has_a_record_naming_a_real_preimage() -> None:
    """Each mutation id of the phase scope binds a target, a preimage, a change, a selector and an assertion."""
    synthetic = 'cases:\n  - "a::b[c]"\nmutations:\n  - one\n  - two\ntools:\n  - [x, "1"]\n'
    assert _manifest_entries(synthetic, "mutations") == ["one", "two"]
    assert _manifest_entries(synthetic, "cases") == ["a::b[c]"]
    repo = Path(__file__).resolve().parents[1]
    manifest = (repo / "quality/scopes/23.yaml").read_text(encoding="utf-8")
    census = json.loads((repo / "tests/source_census_mutation.json").read_text(encoding="utf-8"))
    shared = json.loads((repo / "tests/quality_tool_mutations.json").read_text(encoding="utf-8"))
    records = [census, *shared]
    registered = _manifest_entries(manifest, "mutations")
    assert sorted(record["id"] for record in records) == sorted(registered)
    cases = _manifest_entries(manifest, "cases")
    for record in records:
        assert {"target", "before", "after", "selector", "assertion"} <= set(record), record["id"]
        source = (repo / record["target"]).read_text(encoding="utf-8")
        assert source.count(record["before"]) == 1, record["id"]
        assert record["after"] != record["before"], record["id"]
        assert record["selector"] in cases, record["id"]


@pytest.mark.parametrize("function", _HOST_PROCESS_FUNCTIONS)
def test_literal_process_scanner_reads_multiline_calls_and_ignores_comments(function: str) -> None:
    source = (
        f'-- {function} "ignored"\n'
        f'{{- outer {{- {function} "nested" -}}\n'
        f'{function} "also ignored" -}}\n'
        f'{function}\n    "docker" []\n'
        'spawnProcess "wsl" []\n'
    )
    matches = _bare_literal_process_targets(source)
    assert [line for line, _target in matches] == [4, 6]
    assert matches[0][1].startswith(function)
    assert matches[1][1] == 'spawnProcess "wsl"'


def test_literal_process_scanner_keeps_comment_markers_inside_strings() -> None:
    assert _bare_literal_process_targets('proc "has--dashes" []') == [(1, 'proc "has--dashes"')]
    assert _bare_literal_process_targets('proc "/absolute/docker" []') == []
    assert _bare_literal_process_targets('proc "C:\\\\tools\\\\docker.exe" []') == []
    assert _bare_literal_process_targets('-- proc "docker"') == []


def test_provider_builder_counter_requires_an_expression_use() -> None:
    source = """module Synthetic (
    createVMArgs,
    Other (..),
) where
import Other (createVMArgs)
import qualified Another (
    createVMArgs,
    )
-- createVMArgs is documented here.
{- createVMArgs is documented here too. -}
createVMArgs :: VM -> [String]
createVMArgs vm = ["createVMArgs"]
"""
    assert _production_builder_use_count(source, "createVMArgs") == 0
    assert (
        _production_builder_use_count(
            source.replace("createVMArgs ::", "createVMArgs\n    ::"), "createVMArgs"
        )
        == 0
    )
    assert (
        _production_builder_use_count(source + "build vm = createVMArgs vm\n", "createVMArgs") == 1
    )
