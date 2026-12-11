"""Packaging metadata tests for the Python floor."""

from __future__ import annotations

import tomllib
from pathlib import Path


def test_public_console_scripts_are_runtime_only() -> None:
    pyproject = tomllib.loads((Path(__file__).resolve().parents[2] / "pyproject.toml").read_text())

    assert pyproject["tool"]["poetry"]["scripts"] == {"hostbootstrap": "hostbootstrap.cli:main"}


def test_no_empty_stub_directory_is_carried_as_a_check_target() -> None:
    """An empty directory named by three tool configurations contributes nothing."""
    root = Path(__file__).resolve().parents[2]
    assert not (root / "stubs").exists()
    assert "stubs" not in (root / "pyproject.toml").read_text(encoding="utf-8")
