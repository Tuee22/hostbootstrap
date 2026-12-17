"""The publisher's source census: the audited inventory a base build is gated on.

Before any Docker work, the base commands ask the shared ``hostbootstrap-source-quality`` tool for
the audited inventory of the two Cabal packages the publisher depends on. The core census names every
Haskell source the style gates read, so the gates are derived from it instead of from private root
lists. The quality census names the shared quality package's authored bytes, which the base image
ships: the publisher admits them against the one release the package and its profile agree on, then
stages exactly those files, with their manifest, for the Docker build context to copy and verify.

This module is the one place those answers are interpreted. It is stdlib-only, because it runs before
any project binary exists: every decision is a pure function over text, bytes and paths, and
:func:`audit` is the single effect shell. A refusal is a :class:`CensusRefused` carrying one member of
the closed :class:`Refusal` sum, so a caller states what stopped the build without parsing a message.
"""

from __future__ import annotations

import hashlib
import json
import re
import shutil
from collections.abc import Iterator, Mapping
from contextlib import contextmanager
from dataclasses import dataclass
from enum import StrEnum
from pathlib import Path, PurePosixPath, PureWindowsPath
from typing import Final, cast

from . import process

#: Where the staged release sits below the Docker build context. Git ignores it through the
#: unanchored ``build/`` rule and the Docker context keeps it, because that ignore rule is root-anchored.
STAGE_DIRECTORY: Final[PurePosixPath] = PurePosixPath("docker/build/quality-release")

#: The manifest the staged release carries beside the files it lists.
MANIFEST_NAME: Final[str] = "source-manifest.json"

#: Where the base image places the shipped release; the Dockerfile sets the same environment variable.
BASECONTAINER_QUALITY_ROOT: Final[str] = "/opt/basecontainer/quality"

#: The profile whose ``release`` field names the policy release the shipped package must carry.
PROFILE: Final[PurePosixPath] = PurePosixPath("quality/profile.yaml")

_CORE_ROOT: Final[tuple[str, ...]] = ("core", "hostbootstrap-core")
_DIGEST: Final[re.Pattern[str]] = re.compile(r"[0-9a-f]{64}")
_PACKAGE_VERSION: Final[re.Pattern[str]] = re.compile(r"^version:[ \t]*(\S+)", re.MULTILINE)
_PROFILE_RELEASE: Final[re.Pattern[str]] = re.compile(
    r'^release:[ \t]*"?([0-9]+(\.[0-9]+)*)"?', re.MULTILINE
)
_STDERR_TAIL: Final[int] = 400


class Refusal(StrEnum):
    """Why the census refused; closed, so every kind is named where it is handled."""

    TOOL_FAILED = "tool-failed"
    MANIFEST_MALFORMED = "manifest-malformed"
    MANIFEST_DRIFTED = "manifest-drifted"
    RELEASE_MISMATCH = "release-mismatch"
    STALE_EXCLUSION = "stale-exclusion"
    NO_STYLE_SOURCES = "no-style-sources"


class CensusRefused(Exception):
    """The census refused to admit its inputs; ``str`` reads ``<refusal>: <detail>``."""

    def __init__(self, refusal: Refusal, detail: str) -> None:
        super().__init__(f"{refusal.value}: {detail}")
        self.refusal = refusal


@dataclass(frozen=True)
class Selection:
    """One Cabal package the shared tool audits: its file, its component roster, its flags."""

    package: PurePosixPath
    roster: PurePosixPath
    flags: tuple[str, ...] = ()


CORE: Final[Selection] = Selection(
    PurePosixPath("core/hostbootstrap-core/hostbootstrap-core.cabal"),
    PurePosixPath("quality/scopes/core-components.txt"),
)

QUALITY: Final[Selection] = Selection(
    PurePosixPath("quality/hostbootstrap-quality.cabal"),
    PurePosixPath("quality/scopes/quality-components.txt"),
    ("+governance-controls", "+strict-warnings", "+source-analysis"),
)


@dataclass(frozen=True)
class Census:
    """What the tool audited, as it printed it: each path with the SHA-256 of its bytes."""

    core: Mapping[str, str]
    quality: Mapping[str, str]
    release: str


@dataclass(frozen=True)
class StyleGroup:
    """One core source root: the files its formatter gate reads and whether its linter runs."""

    root: str
    sources: tuple[str, ...]
    linted: bool


def inventory_command(selection: Selection) -> tuple[str, ...]:
    """The reviewed ``inventory`` invocation, run from the ``quality`` directory."""
    return (
        "cabal",
        "run",
        "-v0",
        "hostbootstrap-source-quality",
        "--",
        "inventory",
        "--root",
        "..",
        "--package",
        selection.package.as_posix(),
        "--components",
        selection.roster.as_posix(),
        *(part for flag in selection.flags for part in ("--flag", flag)),
    )


def _is_relative_path(path: str) -> bool:
    """A repository-relative POSIX spelling that cannot leave the directory it is joined to."""
    parts = PurePosixPath(path).parts
    return (
        bool(parts)
        and "/".join(parts) == path
        and ".." not in parts
        and "\\" not in path
        and not PureWindowsPath(path).anchor
    )


def parse_manifest(text: str) -> dict[str, str]:
    """Read the tool's one-line JSON object: each repository-relative path to its SHA-256."""
    try:
        loaded: object = json.loads(text)
    except json.JSONDecodeError as exc:
        raise CensusRefused(Refusal.MANIFEST_MALFORMED, f"not JSON ({exc})") from exc
    if not isinstance(loaded, dict) or not loaded:
        raise CensusRefused(Refusal.MANIFEST_MALFORMED, "not a non-empty JSON object")
    manifest: dict[str, str] = {}
    for path, digest in cast(Mapping[str, object], loaded).items():
        if not _is_relative_path(path):
            raise CensusRefused(
                Refusal.MANIFEST_MALFORMED, f"{path!r} is not a repository-relative path"
            )
        if not isinstance(digest, str) or _DIGEST.fullmatch(digest) is None:
            raise CensusRefused(Refusal.MANIFEST_MALFORMED, f"{path}: not a SHA-256 digest")
        manifest[path] = digest
    return manifest


def tool_output(outcome: process.CommandOutcome) -> str:
    """The standard output of a tool run that succeeded; any other outcome is a refusal."""
    if isinstance(outcome, process.CommandResult) and outcome.ok:
        return outcome.stdout
    detail = process.describe(outcome)
    if isinstance(outcome, process.CommandResult):
        detail = f"{detail}\n{outcome.stderr.strip()[-_STDERR_TAIL:]}"
    raise CensusRefused(Refusal.TOOL_FAILED, detail)


def _release(pattern: re.Pattern[str], text: str) -> str | None:
    found = pattern.search(text)
    return None if found is None else found.group(1)


def admit(core_text: str, quality_text: str, cabal: bytes, profile: str) -> Census:
    """Admit both printed inventories and the one release the shipped package must carry.

    The quality package's own Cabal file is read as the bytes the inventory hashed, so the release it
    declares is the release that ships; the profile must name the same one.
    """
    core = parse_manifest(core_text)
    quality = parse_manifest(quality_text)
    package = QUALITY.package.as_posix()
    if package not in quality:
        raise CensusRefused(Refusal.MANIFEST_MALFORMED, f"the quality inventory omits {package}")
    if hashlib.sha256(cabal).hexdigest() != quality[package]:
        raise CensusRefused(Refusal.MANIFEST_DRIFTED, package)
    shipped = _release(_PACKAGE_VERSION, cabal.decode("utf-8", errors="replace"))
    named = _release(_PROFILE_RELEASE, profile)
    if shipped is None or shipped != named:
        raise CensusRefused(
            Refusal.RELEASE_MISMATCH,
            f"{package} declares {shipped or 'no version'}, {PROFILE} names {named or 'no release'}",
        )
    return Census(core, quality, shipped)


def read_audited(context: Path, relative: str) -> bytes:
    """The bytes of one audited file; a file that cannot be read has drifted from the audit."""
    try:
        return context.joinpath(*PurePosixPath(relative).parts).read_bytes()
    except OSError as exc:
        raise CensusRefused(
            Refusal.MANIFEST_DRIFTED, f"{relative} cannot be read ({type(exc).__name__})"
        ) from exc


def audit(context: Path) -> Census:
    """Run both inventories from the ``quality`` directory and admit what they print."""
    quality_directory = context / "quality"
    core_text = tool_output(process.probe(inventory_command(CORE), cwd=quality_directory))
    quality_text = tool_output(process.probe(inventory_command(QUALITY), cwd=quality_directory))
    cabal = read_audited(context, QUALITY.package.as_posix())
    profile = read_audited(context, PROFILE.as_posix()).decode("utf-8", errors="replace")
    return admit(core_text, quality_text, cabal, profile)


def style_groups(
    census: Census, *, unreadable: frozenset[str], unlinted: frozenset[str]
) -> tuple[StyleGroup, ...]:
    """The formatter and linter scope of the core census, one group per source root.

    Every Haskell source the census lists belongs to exactly one root, the first directory below the
    core package. The *unreadable* sources are the publisher's named formatter exclusions: each must
    still be audited source, or the exclusion is stale. A root named in *unlinted* keeps its formatter
    gate and loses its linter gate, and a root whose sources are all excluded keeps its lint scope.
    """
    haskell = sorted(path for path in census.core if path.endswith(".hs"))
    if not haskell:
        raise CensusRefused(Refusal.NO_STYLE_SOURCES, "the core census lists no Haskell source")
    stale = sorted(name for name in unreadable if name not in census.core)
    if stale:
        raise CensusRefused(Refusal.STALE_EXCLUSION, ", ".join(stale))
    roots: dict[str, list[str]] = {}
    for path in haskell:
        parts = PurePosixPath(path).parts
        if parts[:2] != _CORE_ROOT or len(parts) < 4:
            raise CensusRefused(
                Refusal.MANIFEST_MALFORMED,
                f"{path} is not a source below a root of {'/'.join(_CORE_ROOT)}",
            )
        sources = roots.setdefault("/".join(parts[:3]), [])
        if path not in unreadable:
            sources.append(path)
    return tuple(
        StyleGroup(root, tuple(sources), PurePosixPath(root).name not in unlinted)
        for root, sources in sorted(roots.items())
    )


def _render_manifest(quality: Mapping[str, str]) -> str:
    return json.dumps(dict(sorted(quality.items())), separators=(",", ":")) + "\n"


def stage_release(context: Path, census: Census) -> Path:
    """Copy exactly the audited quality files, and their manifest, below the build context.

    Each file is read and hashed again while it is copied, so a byte edited after the audit is a
    refusal here and never a surprise inside the image. A leftover directory that cannot be removed is
    a refusal too, because a stray file beside the audited ones would ship with them. Nothing is left
    behind by a failed or interrupted copy.
    """
    target = context.joinpath(*STAGE_DIRECTORY.parts)
    shutil.rmtree(target, ignore_errors=True)
    if target.exists():
        raise CensusRefused(
            Refusal.MANIFEST_DRIFTED,
            f"{STAGE_DIRECTORY.as_posix()} holds a leftover that could not be removed",
        )
    try:
        for relative, digest in census.quality.items():
            data = read_audited(context, relative)
            if hashlib.sha256(data).hexdigest() != digest:
                raise CensusRefused(Refusal.MANIFEST_DRIFTED, relative)
            destination = target.joinpath(*PurePosixPath(relative).parts)
            destination.parent.mkdir(parents=True, exist_ok=True)
            destination.write_bytes(data)
        (target / MANIFEST_NAME).write_text(
            _render_manifest(census.quality), encoding="utf-8", newline="\n"
        )
    except BaseException:
        shutil.rmtree(target, ignore_errors=True)
        raise
    return target


@contextmanager
def staged(context: Path, census: Census) -> Iterator[Path]:
    """The staged release for the duration of the Docker work; removed afterwards, even on failure."""
    target = stage_release(context, census)
    try:
        yield target
    finally:
        shutil.rmtree(target, ignore_errors=True)
