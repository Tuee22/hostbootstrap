"""Source census tests (no Cabal, no Docker, no host mutation): real values and files in tmp_path."""

from __future__ import annotations

import hashlib
import json
import types
from collections.abc import Callable, Mapping
from pathlib import Path

import pytest
from hostbootstrap import process, source_census
from hostbootstrap.source_census import CensusRefused, Refusal

_CORE_CABAL = "core/hostbootstrap-core/hostbootstrap-core.cabal"
_QUALITY_CABAL = "quality/hostbootstrap-quality.cabal"
_PROFILE = "quality/profile.yaml"
_POLICY = "quality/policy/readability.json"
_DIGEST_A = "a" * 64
_DIGEST_B = "b" * 64


def _digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def _printed(entries: Mapping[str, str]) -> str:
    """The manifest as the shared tool prints it: one compact JSON object on one line."""
    return json.dumps(dict(sorted(entries.items())), separators=(",", ":")) + "\n"


def _refusal(action: Callable[[], object]) -> CensusRefused:
    with pytest.raises(CensusRefused) as raised:
        action()
    return raised.value


def _census(
    *,
    core: Mapping[str, str] | None = None,
    quality: Mapping[str, str] | None = None,
) -> source_census.Census:
    return source_census.Census(
        core={_CORE_CABAL: _DIGEST_A} if core is None else core,
        quality={_QUALITY_CABAL: _DIGEST_B} if quality is None else quality,
        release="0.1.0.0",
    )


def _core_sources(*paths: str) -> dict[str, str]:
    return {_CORE_CABAL: _DIGEST_A, **{path: _DIGEST_A for path in paths}}


def _write(root: Path, files: Mapping[str, bytes]) -> None:
    for relative, data in files.items():
        target = root.joinpath(*relative.split("/"))
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)


_SHIPPED: dict[str, bytes] = {
    _QUALITY_CABAL: b"name: hostbootstrap-quality\nversion: 0.1.0.0\n",
    _POLICY: b'{"rules":[]}\n',
    "quality/src/HostBootstrap/Quality/Digest.hs": b"module HostBootstrap.Quality.Digest where\n",
}


def _shipped_tree(root: Path) -> source_census.Census:
    """A repository fragment with an unaudited sibling, and the census that audited the rest.

    The census lists its paths in reverse order, so a manifest that renders them sorted is observable.
    """
    _write(root, _SHIPPED)
    _write(root, {"quality/policy/unaudited.json": b"{}\n"})
    return _census(quality={path: _digest(data) for path, data in reversed(_SHIPPED.items())})


# ---------------------------------------------------------------------------
# The reviewed invocation and the printed manifest
# ---------------------------------------------------------------------------


def test_inventory_command_is_the_reviewed_argv() -> None:
    prefix = (
        "cabal",
        "run",
        "-v0",
        "hostbootstrap-source-quality",
        "--",
        "inventory",
        "--root",
        "..",
    )
    assert source_census.inventory_command(source_census.CORE) == (
        *prefix,
        "--package",
        _CORE_CABAL,
        "--components",
        "quality/scopes/core-components.txt",
    )
    assert source_census.inventory_command(source_census.QUALITY) == (
        *prefix,
        "--package",
        _QUALITY_CABAL,
        "--components",
        "quality/scopes/quality-components.txt",
        "--flag",
        "+governance-controls",
        "--flag",
        "+strict-warnings",
        "--flag",
        "+source-analysis",
    )
    assert "--offline" not in source_census.inventory_command(source_census.CORE)


def test_parse_manifest_reads_a_path_to_digest_object() -> None:
    entries = {"quality/a.hs": _DIGEST_A, "quality/policy/b.json": _DIGEST_B}
    assert source_census.parse_manifest(_printed(entries)) == entries


@pytest.mark.parametrize(
    "text",
    [
        pytest.param("not json", id="not-json"),
        pytest.param("[]", id="array"),
        pytest.param("{}", id="empty"),
        pytest.param(json.dumps({"/etc/passwd": _DIGEST_A}), id="absolute"),
        pytest.param(json.dumps({"quality/../etc/passwd": _DIGEST_A}), id="parent-segment"),
        pytest.param(json.dumps({"quality\\a.hs": _DIGEST_A}), id="backslash"),
        pytest.param(json.dumps({"C:/quality/a.hs": _DIGEST_A}), id="drive-letter"),
        pytest.param(json.dumps({"quality//a.hs": _DIGEST_A}), id="empty-segment"),
        pytest.param(json.dumps({"": _DIGEST_A}), id="empty-key"),
        pytest.param(json.dumps({"quality/a.hs": "abc123"}), id="short-digest"),
        pytest.param(json.dumps({"quality/a.hs": "a" * 65}), id="long-digest"),
        pytest.param(json.dumps({"quality/a.hs": "A" * 64}), id="uppercase-digest"),
        pytest.param(json.dumps({"quality/a.hs": 7}), id="non-string-digest"),
    ],
)
def test_parse_manifest_refuses_each_malformed_shape(text: str) -> None:
    refused = _refusal(lambda: source_census.parse_manifest(text))
    assert refused.refusal is Refusal.MANIFEST_MALFORMED


# ---------------------------------------------------------------------------
# Admission and the one release
# ---------------------------------------------------------------------------


def _admitted(cabal: bytes, profile: str, *, listed: bytes | None = None) -> source_census.Census:
    listed_digest = _digest(cabal if listed is None else listed)
    return source_census.admit(
        _printed({_CORE_CABAL: _DIGEST_A}),
        _printed({_QUALITY_CABAL: listed_digest, "quality/policy/readability.json": _DIGEST_B}),
        cabal,
        profile,
    )


def test_admit_reads_the_release_from_the_hash_checked_cabal_file() -> None:
    cabal = b"name: hostbootstrap-quality\nx-version: 9.9\nversion:\t0.1.0.0\n  version: 7\n"
    census = _admitted(cabal, 'taxonomy: []\nrelease: "0.1.0.0"\n')
    assert census.release == "0.1.0.0"
    assert census.core == {_CORE_CABAL: _DIGEST_A}
    assert census.quality[_QUALITY_CABAL] == _digest(cabal)
    assert _admitted(cabal, "release: 0.1.0.0\n").release == "0.1.0.0"


def test_admit_refuses_a_cabal_file_that_drifted_or_is_unlisted() -> None:
    cabal = b"version: 0.1.0.0\n"
    drifted = _refusal(lambda: _admitted(cabal, "release: 0.1.0.0\n", listed=b"version: 0.2.0.0\n"))
    assert drifted.refusal is Refusal.MANIFEST_DRIFTED
    assert str(drifted) == f"manifest-drifted: {_QUALITY_CABAL}"
    unlisted = _refusal(
        lambda: source_census.admit(
            _printed({_CORE_CABAL: _DIGEST_A}),
            _printed({"quality/policy/readability.json": _DIGEST_B}),
            cabal,
            "release: 0.1.0.0\n",
        )
    )
    assert unlisted.refusal is Refusal.MANIFEST_MALFORMED
    assert _QUALITY_CABAL in str(unlisted)


@pytest.mark.parametrize(
    ("cabal", "profile", "named"),
    [
        pytest.param(
            b"name: hostbootstrap-quality\n", "release: 0.1.0.0\n", ("no version",), id="cabal"
        ),
        pytest.param(b"version: 0.1.0.0\n", "taxonomy: []\n", ("no release",), id="profile"),
        pytest.param(b"version: 0.1.0.0\n", 'release: "0.0.0.0"\n', ("0.0.0.0",), id="disagree"),
        pytest.param(
            b"name: hostbootstrap-quality\n",
            "taxonomy: []\n",
            ("no version", "no release"),
            id="both-absent",
        ),
    ],
)
def test_admit_refuses_a_missing_or_disagreeing_release(
    cabal: bytes, profile: str, named: tuple[str, ...]
) -> None:
    refused = _refusal(lambda: _admitted(cabal, profile))
    assert refused.refusal is Refusal.RELEASE_MISMATCH
    assert all(fragment in str(refused) for fragment in named)


@pytest.mark.parametrize(
    "profile",
    [
        pytest.param('prerelease: "9.9.9"\nrelease: "0.1.0.0"\n', id="prerelease-first"),
        pytest.param('taxonomy:\n  release: "9.9.9"\nrelease: "0.1.0.0"\n', id="nested-first"),
    ],
)
def test_admit_reads_the_profile_release_only_from_a_top_level_release_key(profile: str) -> None:
    assert _admitted(b"version: 0.1.0.0\n", profile).release == "0.1.0.0"


@pytest.mark.parametrize(
    "core_text",
    [
        pytest.param("not json", id="not-json"),
        pytest.param(json.dumps({_CORE_CABAL: "A" * 64}), id="uppercase-digest"),
    ],
)
def test_admit_validates_the_core_inventory_as_strictly_as_the_quality_inventory(
    core_text: str,
) -> None:
    cabal = b"version: 0.1.0.0\n"
    refused = _refusal(
        lambda: source_census.admit(
            core_text,
            _printed({_QUALITY_CABAL: _digest(cabal)}),
            cabal,
            "release: 0.1.0.0\n",
        )
    )
    assert refused.refusal is Refusal.MANIFEST_MALFORMED


# ---------------------------------------------------------------------------
# Tool outcomes
# ---------------------------------------------------------------------------

_ARGS = ("cabal", "run", "-v0")


def test_tool_output_returns_the_standard_output_of_a_successful_run() -> None:
    assert source_census.tool_output(process.CommandResult(_ARGS, 0, "{}\n", "noise")) == "{}\n"


@pytest.mark.parametrize(
    ("outcome", "described"),
    [
        pytest.param(
            process.CommandResult(_ARGS, 3, "", "x" * 600 + "last words"), "failed (3)", id="status"
        ),
        pytest.param(
            process.CommandUnavailable(_ARGS, "no cabal"), "could not be run", id="absent"
        ),
        pytest.param(process.CommandTimedOut(_ARGS, 9.0), "timed out after 9s", id="deadline"),
    ],
)
def test_tool_output_refuses_each_failed_outcome(
    outcome: process.CommandOutcome, described: str
) -> None:
    refused = _refusal(lambda: source_census.tool_output(outcome))
    assert refused.refusal is Refusal.TOOL_FAILED
    assert described in str(refused)
    assert "cabal run -v0" in str(refused)
    if isinstance(outcome, process.CommandResult):
        assert "last words" in str(refused)
        assert "x" * 401 not in str(refused)


# ---------------------------------------------------------------------------
# The effect shell
# ---------------------------------------------------------------------------


def _record_probe(
    monkeypatch: pytest.MonkeyPatch, outputs: Mapping[str, str]
) -> list[tuple[tuple[str, ...], Path | None]]:
    """Answer each inventory with the given text, keyed by the package it was asked about."""
    calls: list[tuple[tuple[str, ...], Path | None]] = []

    def _probe(
        cmd: tuple[str, ...], *, cwd: Path | None = None, **_kwargs: object
    ) -> process.CommandResult:
        argv = tuple(cmd)
        calls.append((argv, cwd))
        text = next(text for package, text in outputs.items() if package in argv)
        return process.CommandResult(argv, 0, text, "")

    monkeypatch.setattr(process, "probe", _probe)
    return calls


def test_audit_runs_both_selections_from_the_quality_directory(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    cabal = b"version: 0.1.0.0\n"
    _write(tmp_path, {_QUALITY_CABAL: cabal, _PROFILE: b'release: "0.1.0.0"\n'})
    calls = _record_probe(
        monkeypatch,
        {
            _CORE_CABAL: _printed({_CORE_CABAL: _DIGEST_A}),
            _QUALITY_CABAL: _printed({_QUALITY_CABAL: _digest(cabal)}),
        },
    )

    census = source_census.audit(tmp_path)

    assert calls == [
        (source_census.inventory_command(source_census.CORE), tmp_path / "quality"),
        (source_census.inventory_command(source_census.QUALITY), tmp_path / "quality"),
    ]
    assert census.release == "0.1.0.0"
    assert census.core == {_CORE_CABAL: _DIGEST_A}
    assert census.quality == {_QUALITY_CABAL: _digest(cabal)}


def test_audit_refuses_an_unreadable_profile(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    cabal = b"version: 0.1.0.0\n"
    _write(tmp_path, {_QUALITY_CABAL: cabal})
    _record_probe(
        monkeypatch,
        {
            _CORE_CABAL: _printed({_CORE_CABAL: _DIGEST_A}),
            _QUALITY_CABAL: _printed({_QUALITY_CABAL: _digest(cabal)}),
        },
    )
    refused = _refusal(lambda: source_census.audit(tmp_path))
    assert refused.refusal is Refusal.MANIFEST_DRIFTED
    assert _PROFILE in str(refused)


def test_read_audited_refuses_a_directory_in_place_of_a_file(tmp_path: Path) -> None:
    tmp_path.joinpath(*_POLICY.split("/")).mkdir(parents=True)

    refused = _refusal(lambda: source_census.read_audited(tmp_path, _POLICY))

    assert refused.refusal is Refusal.MANIFEST_DRIFTED
    assert _POLICY in str(refused)


def test_audit_stops_at_the_first_failed_inventory(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    calls: list[tuple[str, ...]] = []

    def _fails(cmd: tuple[str, ...], **_kwargs: object) -> process.CommandResult:
        calls.append(tuple(cmd))
        return process.CommandResult(tuple(cmd), 1, "", "source has no owning component: a.hs")

    monkeypatch.setattr(process, "probe", _fails)
    refused = _refusal(lambda: source_census.audit(tmp_path))
    assert refused.refusal is Refusal.TOOL_FAILED
    assert "source has no owning component: a.hs" in str(refused)
    assert calls == [source_census.inventory_command(source_census.CORE)]


# ---------------------------------------------------------------------------
# Style groups
# ---------------------------------------------------------------------------

_UNLINTED = frozenset({"test", "provider-live"})


def test_style_groups_follow_the_census_roots_and_named_exclusions() -> None:
    census = _census(
        core=_core_sources(
            "core/hostbootstrap-core/app/Main.hs",
            "core/hostbootstrap-core/src/HostBootstrap/B.hs",
            "core/hostbootstrap-core/src/HostBootstrap/A.hs",
            "core/hostbootstrap-core/internal/ownership/HostBootstrap/C.hs",
            "core/hostbootstrap-core/test/ASpec.hs",
            "core/hostbootstrap-core/test/Unreadable.hs",
            "core/hostbootstrap-core/provider-live/Main.hs",
            "core/hostbootstrap-core/cbits/probe.c",
        )
    )
    groups = source_census.style_groups(
        census,
        unreadable=frozenset({"core/hostbootstrap-core/test/Unreadable.hs"}),
        unlinted=_UNLINTED,
    )
    assert groups == (
        source_census.StyleGroup(
            "core/hostbootstrap-core/app", ("core/hostbootstrap-core/app/Main.hs",), True
        ),
        source_census.StyleGroup(
            "core/hostbootstrap-core/internal",
            ("core/hostbootstrap-core/internal/ownership/HostBootstrap/C.hs",),
            True,
        ),
        source_census.StyleGroup(
            "core/hostbootstrap-core/provider-live",
            ("core/hostbootstrap-core/provider-live/Main.hs",),
            False,
        ),
        source_census.StyleGroup(
            "core/hostbootstrap-core/src",
            (
                "core/hostbootstrap-core/src/HostBootstrap/A.hs",
                "core/hostbootstrap-core/src/HostBootstrap/B.hs",
            ),
            True,
        ),
        source_census.StyleGroup(
            "core/hostbootstrap-core/test", ("core/hostbootstrap-core/test/ASpec.hs",), False
        ),
    )


def test_a_stale_exclusion_is_refused() -> None:
    census = _census(core=_core_sources("core/hostbootstrap-core/src/A.hs"))
    refused = _refusal(
        lambda: source_census.style_groups(
            census,
            unreadable=frozenset({"core/hostbootstrap-core/src/Gone.hs"}),
            unlinted=_UNLINTED,
        )
    )
    assert refused.refusal is Refusal.STALE_EXCLUSION
    assert "core/hostbootstrap-core/src/Gone.hs" in str(refused)


def test_a_census_with_no_haskell_sources_is_refused() -> None:
    census = _census(core=_core_sources("core/hostbootstrap-core/cbits/probe.c"))
    try:
        source_census.style_groups(census, unreadable=frozenset(), unlinted=_UNLINTED)
    except CensusRefused as refused:
        assert refused.refusal is Refusal.NO_STYLE_SOURCES
    else:
        pytest.fail("a core census without Haskell sources was admitted to the style gates")


@pytest.mark.parametrize(
    "path",
    [
        pytest.param("app/Main.hs", id="outside-the-package"),
        pytest.param("core/other-package/src/A.hs", id="other-package"),
        pytest.param("core/hostbootstrap-core/Setup.hs", id="no-root-below-the-package"),
    ],
)
def test_a_source_outside_a_package_subdirectory_is_refused(path: str) -> None:
    census = _census(core=_core_sources(path))
    refused = _refusal(
        lambda: source_census.style_groups(census, unreadable=frozenset(), unlinted=_UNLINTED)
    )
    assert refused.refusal is Refusal.MANIFEST_MALFORMED
    assert path in str(refused)


def test_a_root_with_every_source_excluded_keeps_its_lint_scope() -> None:
    census = _census(
        core=_core_sources(
            "core/hostbootstrap-core/app/Main.hs", "core/hostbootstrap-core/src/A.hs"
        )
    )
    groups = source_census.style_groups(
        census,
        unreadable=frozenset({"core/hostbootstrap-core/app/Main.hs"}),
        unlinted=_UNLINTED,
    )
    assert [(group.root, group.sources, group.linted) for group in groups] == [
        ("core/hostbootstrap-core/app", (), True),
        ("core/hostbootstrap-core/src", ("core/hostbootstrap-core/src/A.hs",), True),
    ]


# ---------------------------------------------------------------------------
# Staging
# ---------------------------------------------------------------------------


def _staged_files(target: Path) -> set[str]:
    return {path.relative_to(target).as_posix() for path in target.rglob("*") if path.is_file()}


def test_stage_release_copies_exactly_the_audited_files_and_the_manifest(tmp_path: Path) -> None:
    census = _shipped_tree(tmp_path)

    target = source_census.stage_release(tmp_path, census)

    assert target == tmp_path / "docker" / "build" / "quality-release"
    assert _staged_files(target) == {*_SHIPPED, source_census.MANIFEST_NAME}
    for relative, data in _SHIPPED.items():
        assert (target / relative).read_bytes() == data
    manifest = (target / source_census.MANIFEST_NAME).read_bytes()
    assert manifest.endswith(b"\n")
    assert b"\r" not in manifest
    assert json.loads(manifest) == dict(census.quality)
    assert list(json.loads(manifest)) == sorted(census.quality)


@pytest.mark.parametrize("damage", ["changed", "missing"])
def test_stage_release_refuses_drift_and_leaves_nothing_behind(tmp_path: Path, damage: str) -> None:
    census = _shipped_tree(tmp_path)
    drifted = tmp_path.joinpath(*_POLICY.split("/"))
    if damage == "changed":
        drifted.write_bytes(drifted.read_bytes() + b" ")
    else:
        drifted.unlink()

    refused = _refusal(lambda: source_census.stage_release(tmp_path, census))

    assert refused.refusal is Refusal.MANIFEST_DRIFTED
    assert _POLICY in str(refused)
    assert not (tmp_path / "docker" / "build" / "quality-release").exists()


def test_stage_release_replaces_a_leftover_directory(tmp_path: Path) -> None:
    census = _shipped_tree(tmp_path)
    leftover = tmp_path / "docker" / "build" / "quality-release"
    _write(tmp_path, {"docker/build/quality-release/stale/old.txt": b"old\n"})
    assert leftover.is_dir()

    target = source_census.stage_release(tmp_path, census)

    assert not (target / "stale").exists()
    assert _staged_files(target) == {*_SHIPPED, source_census.MANIFEST_NAME}


def test_stage_release_refuses_a_leftover_it_cannot_remove(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    census = _shipped_tree(tmp_path)
    leftover = tmp_path / "docker" / "build" / "quality-release"
    _write(tmp_path, {"docker/build/quality-release/stale/old.txt": b"old\n"})
    # A removal that fails quietly, as one does under a held lock or a read-only directory.
    monkeypatch.setattr(
        source_census, "shutil", types.SimpleNamespace(rmtree=lambda *_args, **_kwargs: None)
    )

    refused = _refusal(lambda: source_census.stage_release(tmp_path, census))

    assert refused.refusal is Refusal.MANIFEST_DRIFTED
    assert source_census.STAGE_DIRECTORY.as_posix() in str(refused)
    assert _staged_files(leftover) == {"stale/old.txt"}


def test_stage_release_leaves_nothing_behind_when_interrupted(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    census = _shipped_tree(tmp_path)
    reads: list[str] = []
    read_audited = source_census.read_audited

    def _interrupted(context: Path, relative: str) -> bytes:
        reads.append(relative)
        if len(reads) == 2:
            raise KeyboardInterrupt
        return read_audited(context, relative)

    monkeypatch.setattr(source_census, "read_audited", _interrupted)

    with pytest.raises(KeyboardInterrupt):
        source_census.stage_release(tmp_path, census)

    assert len(reads) == 2
    assert not (tmp_path / "docker" / "build" / "quality-release").exists()


def test_staged_removes_the_directory_after_success_and_after_failure(tmp_path: Path) -> None:
    census = _shipped_tree(tmp_path)

    with source_census.staged(tmp_path, census) as target:
        assert (target / source_census.MANIFEST_NAME).is_file()
    assert not target.exists()

    with (
        pytest.raises(RuntimeError, match="docker work failed"),
        source_census.staged(tmp_path, census) as failed,
    ):
        assert failed.is_dir()
        raise RuntimeError("docker work failed")
    assert not failed.exists()


def test_staged_never_lets_a_failed_removal_mask_the_docker_result(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    attempts: list[bool] = []

    def _locked(_path: Path, ignore_errors: bool = False) -> None:
        attempts.append(ignore_errors)
        if not ignore_errors:
            raise OSError("locked")

    monkeypatch.setattr(source_census, "shutil", types.SimpleNamespace(rmtree=_locked))
    first, second = tmp_path / "first", tmp_path / "second"

    with source_census.staged(first, _shipped_tree(first)):
        pass
    with (
        pytest.raises(RuntimeError, match="docker work failed"),
        source_census.staged(second, _shipped_tree(second)),
    ):
        raise RuntimeError("docker work failed")

    assert attempts and all(attempts)


def test_staged_refuses_before_the_docker_work_when_the_audit_drifted(tmp_path: Path) -> None:
    census = _shipped_tree(tmp_path)
    tmp_path.joinpath(*_POLICY.split("/")).write_bytes(b"{}\n")
    entered = False

    def _work() -> None:
        nonlocal entered
        with source_census.staged(tmp_path, census):
            entered = True

    refused = _refusal(_work)

    assert refused.refusal is Refusal.MANIFEST_DRIFTED
    assert not entered


# ---------------------------------------------------------------------------
# The closed sum
# ---------------------------------------------------------------------------


def test_a_refusal_names_its_kind() -> None:
    refused = CensusRefused(Refusal.TOOL_FAILED, "no cabal")
    assert refused.refusal is Refusal.TOOL_FAILED
    assert str(refused) == "tool-failed: no cabal"
    assert {kind.value for kind in Refusal} == {
        "tool-failed",
        "manifest-malformed",
        "manifest-drifted",
        "release-mismatch",
        "stale-exclusion",
        "no-style-sources",
    }
