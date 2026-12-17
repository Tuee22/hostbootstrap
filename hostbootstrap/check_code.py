"""Development check runner: ruff → black → mypy(strict), fail-fast.

The unqualified invocation checks the whole Python package (the complete-checkout gate).
``--floor`` scopes the three tools to the Python floor sources, the files the bootstrapper needs
before any project binary exists; the phase-1 ``**Evidence covers**`` set names the same files.
"""

from __future__ import annotations

import sys
from collections.abc import Sequence
from pathlib import Path
from typing import Final

from . import process

_PACKAGES: Final[tuple[str, ...]] = ("hostbootstrap",)

FLOOR_SOURCES: Final[tuple[str, ...]] = (
    "hostbootstrap/__init__.py",
    "hostbootstrap/base_image.py",
    "hostbootstrap/bootstrap.py",
    "hostbootstrap/check_code.py",
    "hostbootstrap/cli.py",
    "hostbootstrap/docker_ops.py",
    "hostbootstrap/prereqs.py",
    "hostbootstrap/process.py",
    "hostbootstrap/resources.py",
    "hostbootstrap/self_update.py",
    "hostbootstrap/source_census.py",
    "hostbootstrap/substrate.py",
    "hostbootstrap/test_all.py",
)

_FLOOR_FLAG: Final[str] = "--floor"
_USAGE_ERROR: Final[int] = 2


# A tool that cannot be launched is reported the way a shell reports it, so a
# missing dev dependency reads as a failed step rather than as a traceback.
_NOT_EXECUTABLE: Final[int] = 127


def _run(cmd: Sequence[str]) -> int:
    print(f"$ {' '.join(cmd)}", flush=True)
    outcome = process.probe(
        cmd, stdio=process.Stdio.INHERIT, cwd=Path(__file__).resolve().parent.parent
    )
    if isinstance(outcome, (process.CommandUnavailable, process.CommandTimedOut)):
        print(process.describe(outcome), flush=True)
        return _NOT_EXECUTABLE
    return outcome.returncode


def main(argv: Sequence[str] = ()) -> int:
    if any(arg != _FLOOR_FLAG for arg in argv):
        print(f"usage: python -m hostbootstrap.check_code [{_FLOOR_FLAG}]", flush=True)
        return _USAGE_ERROR
    targets = FLOOR_SOURCES if _FLOOR_FLAG in argv else _PACKAGES
    for step in (
        (sys.executable, "-m", "ruff", "check", *targets),
        (sys.executable, "-m", "black", "--check", *targets),
        (sys.executable, "-m", "mypy", *targets),
    ):
        rc = _run(step)
        if rc != 0:
            return rc
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
