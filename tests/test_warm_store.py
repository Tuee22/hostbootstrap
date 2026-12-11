"""Single-project and opportunistic warm-store policy tests."""

from __future__ import annotations

from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
BASE_DOCKERFILE = REPO_ROOT / "docker" / "basecontainer.Dockerfile"
WARM_PROJECT = REPO_ROOT / "core" / "warm-deps" / "cabal.project"
WARM_CONFIG = REPO_ROOT / "core" / "warm-deps" / "warm-store.config"


def test_warm_store_has_one_project_and_no_freeze_projection() -> None:
    project = WARM_PROJECT.read_text(encoding="utf-8")
    config = WARM_CONFIG.read_text(encoding="utf-8")
    dockerfile = BASE_DOCKERFILE.read_text(encoding="utf-8")

    assert "core/" in project
    assert "daemon/" in project
    assert "import: warm-store.config" in project
    assert "shared: True" in config
    assert "optimization: 2" in config
    assert "with-compiler:" not in config
    assert "index-state:" not in config
    assert "cabal freeze" not in dockerfile
    assert "verify_store.py" not in dockerfile
    assert not (REPO_ROOT / "core" / "warm-deps" / "core.project").exists()
    assert not (REPO_ROOT / "core" / "warm-deps" / "daemon.project").exists()


def test_base_build_allows_online_cache_misses() -> None:
    base = BASE_DOCKERFILE.read_text(encoding="utf-8")

    assert "cabal update" in base
    assert "cabal build all" in base
    assert "--offline" not in base


def test_reproducibility_only_artifacts_are_absent() -> None:
    for path in (
        REPO_ROOT / "docker" / "base-inputs.json",
        REPO_ROOT / "docker" / "base-validation.Dockerfile",
        REPO_ROOT / "core" / "warm-deps" / "verify_store.py",
        REPO_ROOT / "templates" / "cabal",
    ):
        assert not path.exists()
