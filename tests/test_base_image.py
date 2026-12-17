"""Unit tests for rolling base-image resolvers and build specifications."""

from __future__ import annotations

import ast
import json
import os
import re

from pathlib import Path

import httpx
import pytest

from hostbootstrap import base_image, bootstrap, docker_ops, resources, source_census
from hostbootstrap.base_image import Flavor
from hostbootstrap.substrate import Arch


def test_base_tag_and_ref() -> None:
    assert base_image.base_tag(Flavor.CPU, Arch.AMD64) == "basecontainer-cpu-amd64"
    assert (
        base_image.base_image_ref(Flavor.CUDA, Arch.ARM64)
        == "docker.io/tuee22/hostbootstrap:basecontainer-cuda-arm64"
    )


def _patch_version_resolvers(monkeypatch: pytest.MonkeyPatch) -> None:
    for name, value in [
        ("resolve_go_version", "1.23.4"),
        ("resolve_purescript_version", "v0.15.0"),
        ("resolve_kind_version", "v0.23.0"),
        ("resolve_kubectl_version", "v1.30.0"),
        ("resolve_helm_version", "v3.15.0"),
        ("resolve_mc_version", "RELEASE.2025-08-13T08-35-41Z"),
        ("resolve_pulumi_version", "v3.120.0"),
    ]:
        monkeypatch.setattr(base_image, name, lambda result=value: result)
    monkeypatch.setattr(base_image, "resolve_node_version", lambda _arch: "v22.0.0")


def test_compute_build_args_uses_current_resolvers(monkeypatch: pytest.MonkeyPatch) -> None:
    _patch_version_resolvers(monkeypatch)

    args = base_image.compute_build_args(
        Flavor.CUDA,
        Arch.AMD64,
        base_image_override="custom:base",
    )
    values = args.as_build_args()

    assert values["BASE_IMAGE"] == "custom:base"
    assert values["IMAGE_FLAVOR"] == "cuda"
    assert values["TARGETARCH"] == "amd64"
    assert values["HASKELL_STYLE_TOOLS_DIR"] == "/opt/hostbootstrap/haskell-style/bin"
    assert values["GO_DOWNLOAD_URL"] == "https://go.dev/dl/go1.23.4.linux-amd64.tar.gz"
    assert values["NODE_DOWNLOAD_URL"].endswith("node-v22.0.0-linux-x64.tar.xz")
    assert values["PURESCRIPT_DOWNLOAD_URL"].endswith("/v0.15.0/linux64.tar.gz")
    assert values["GHCUP_DOWNLOAD_URL"].endswith("/x86_64-linux-ghcup")
    assert values["AWS_DOWNLOAD_URL"].endswith("awscli-exe-linux-x86_64.zip")
    # dl.min.io answers 410 Gone for every community release since the
    # open-source client was archived; the binary comes from the project's own
    # GitHub releases, by tag, per architecture.
    assert values["MC_VERSION"] == "RELEASE.2025-08-13T08-35-41Z"
    assert values["MC_DOWNLOAD_URL"] == (
        "https://github.com/minio/mc/releases/download/RELEASE.2025-08-13T08-35-41Z/"
        "mc.linux-amd64.RELEASE.2025-08-13T08-35-41Z"
    )
    assert values["CABAL_BUILD_JOBS"] == "1"
    assert values["GHC_RTS_OPTS"] == ""
    assert "HACKAGE_INDEX_STATE" not in values
    # The compiler is pinned rather than discovered: it is the warm Cabal
    # store's ABI key, so a base whose GHC drifts from the one consumers select
    # ships a store none of them can read.
    assert values["GHC_VERSION"] == bootstrap.GHC_VERSION


def test_http_helpers(monkeypatch: pytest.MonkeyPatch) -> None:
    def _fake_get(url: str, **kwargs: object) -> httpx.Response:
        assert kwargs["timeout"] == base_image._HTTP_TIMEOUT
        assert kwargs["follow_redirects"] is True
        request = httpx.Request("GET", url)
        if url.endswith("/json"):
            return httpx.Response(200, json={"ok": True}, request=request)
        return httpx.Response(200, content=b"stable\n", request=request)

    monkeypatch.setattr(httpx, "get", _fake_get)

    assert base_image._http_get_json("https://example.invalid/json") == {"ok": True}
    assert base_image._http_get_text("https://example.invalid/text") == "stable\n"


def test_release_resolvers_parse_current_payloads(monkeypatch: pytest.MonkeyPatch) -> None:
    def _fake_json(url: str) -> object:
        if "nodejs.org" in url:
            return [
                {"version": "v26.0.0", "files": ["linux-arm64"], "lts": False},
                {"version": "v21.0.0", "files": ["linux-x64"], "lts": "Hydrogen"},
                {"version": "v22.0.0", "files": ["linux-arm64"], "lts": "Iron"},
            ]
        if "go.dev" in url:
            return [
                {"version": "go0.0.1", "stable": False},
                {"version": "go1.23.4", "stable": True},
            ]
        return {"tag_name": "v9.9.9"}

    monkeypatch.setattr(base_image, "_http_get_json", _fake_json)
    monkeypatch.setattr(base_image, "_http_get_text", lambda _url: "v1.30.1\n")

    assert base_image.resolve_node_version(Arch.ARM64) == "v22.0.0"
    assert base_image.resolve_purescript_version() == "v9.9.9"
    assert base_image.resolve_kind_version() == "v9.9.9"
    assert base_image.resolve_kubectl_version() == "v1.30.1"
    assert base_image.resolve_helm_version() == "v9.9.9"
    assert base_image.resolve_mc_version() == "v9.9.9"
    assert base_image.resolve_pulumi_version() == "v9.9.9"
    assert base_image.resolve_go_version() == "1.23.4"


def test_go_resolver_accepts_version_without_prefix(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(
        base_image,
        "_http_get_json",
        lambda _url: [{"version": "1.24.0", "stable": True}],
    )
    assert base_image.resolve_go_version() == "1.24.0"


def test_resolvers_raise_when_no_release_matches(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(base_image, "_http_get_json", lambda _url: [])
    with pytest.raises(RuntimeError, match="no node LTS release"):
        base_image.resolve_node_version(Arch.AMD64)
    with pytest.raises(RuntimeError, match="no stable go"):
        base_image.resolve_go_version()


def test_json_narrowers_reject_bad_types() -> None:
    with pytest.raises(RuntimeError, match="JSON object"):
        base_image._as_dict([1, 2])
    with pytest.raises(RuntimeError, match="JSON array"):
        base_image._as_list({"a": 1})
    with pytest.raises(RuntimeError, match="string"):
        base_image._str_field({"k": 5}, "k")
    assert base_image._str_field({"k": "v"}, "k") == "v"


def test_iter_cuda_tags_paginates(monkeypatch: pytest.MonkeyPatch) -> None:
    first = {
        "results": [{"name": "12.0.0-cudnn-devel-ubuntu24.04"}],
        "next": "https://example.invalid/page/2",
    }
    second = {
        "results": [{"name": "12.1.0-cudnn-devel-ubuntu24.04"}],
        "next": None,
    }
    seen: list[str] = []

    def _fake_json(url: str) -> object:
        seen.append(url)
        return second if url.endswith("/2") else first

    monkeypatch.setattr(base_image, "_http_get_json", _fake_json)
    assert [tag["name"] for tag in base_image._iter_cuda_tags()] == [
        "12.0.0-cudnn-devel-ubuntu24.04",
        "12.1.0-cudnn-devel-ubuntu24.04",
    ]
    assert len(seen) == 2


def test_cuda_tags_without_a_result_list_contribute_no_tags(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr(base_image, "_http_get_json", lambda _url: {"results": None})
    assert base_image._iter_cuda_tags() == []


def test_cuda_arch_detection_and_selection(monkeypatch: pytest.MonkeyPatch) -> None:
    images = [{"architecture": "amd64"}, {"architecture": "arm64"}]
    assert base_image._arch_in_images(images, Arch.ARM64)
    assert not base_image._arch_in_images([{"architecture": "amd64"}], Arch.ARM64)
    assert not base_image._arch_in_images("not-a-list", Arch.AMD64)

    tags = [
        {"name": 5, "images": [{"architecture": "amd64"}]},
        {"name": "12.4.1-cudnn-devel-ubuntu24.04", "images": [{"architecture": "amd64"}]},
        {"name": "12.6.0-cudnn-devel-ubuntu24.04", "images": [{"architecture": "arm64"}]},
        {"name": "not-matching", "images": [{"architecture": "amd64"}]},
    ]
    monkeypatch.setattr(base_image, "_iter_cuda_tags", lambda: tags)
    assert (
        base_image.resolve_cuda_base_image(Arch.AMD64)
        == "nvidia/cuda:12.4.1-cudnn-devel-ubuntu24.04"
    )
    assert (
        base_image.resolve_cuda_base_image(Arch.ARM64)
        == "nvidia/cuda:12.6.0-cudnn-devel-ubuntu24.04"
    )


def test_resolve_cuda_picks_the_newest_numeric_version_not_the_first_or_lexical(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    amd64 = [{"architecture": "amd64"}]
    tags = [
        {"name": "11.8.0-cudnn-devel-ubuntu24.04", "images": amd64},
        {"name": "12.9.1-cudnn-devel-ubuntu24.04", "images": amd64},
        {"name": "12.10.0-cudnn-devel-ubuntu24.04", "images": amd64},
        {"name": "12.9.0-cudnn-devel-ubuntu24.04", "images": amd64},
    ]
    monkeypatch.setattr(base_image, "_iter_cuda_tags", lambda: tags)
    # "12.9.x" sorts after "12.10.x" lexically and the older tag is listed first:
    # only a descending numeric sort selects 12.10.0.
    assert (
        base_image.resolve_cuda_base_image(Arch.AMD64)
        == "nvidia/cuda:12.10.0-cudnn-devel-ubuntu24.04"
    )


def test_resolve_cuda_raises_without_compatible_tag(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(base_image, "_iter_cuda_tags", lambda: [])
    with pytest.raises(RuntimeError, match="no nvidia/cuda"):
        base_image.resolve_cuda_base_image(Arch.AMD64)


def test_compute_build_args_cpu_and_cuda_defaults(monkeypatch: pytest.MonkeyPatch) -> None:
    _patch_version_resolvers(monkeypatch)
    monkeypatch.setattr(base_image, "resolve_cuda_base_image", lambda arch: f"cuda:{arch}")

    cpu = base_image.compute_build_args(Flavor.CPU, Arch.ARM64)
    cuda = base_image.compute_build_args(Flavor.CUDA, Arch.ARM64)

    assert cpu.base_image == "ubuntu:24.04"
    assert cpu.go_download_url.endswith("linux-arm64.tar.gz")
    assert cpu.node_download_url.endswith("linux-arm64.tar.xz")
    assert cpu.purescript_download_url.endswith("linux-arm64.tar.gz")
    assert cpu.ghcup_download_url.endswith("aarch64-linux-ghcup")
    assert cuda.base_image == "cuda:arm64"


def test_build_spec_for_applies_budget(monkeypatch: pytest.MonkeyPatch) -> None:
    _patch_version_resolvers(monkeypatch)
    budget = resources.BuildBudget(
        docker_cpus="3",
        docker_memory="6144m",
        docker_memory_swap="6144m",
        cabal_jobs=3,
    )
    spec, args = base_image.build_spec_for(
        Flavor.CPU,
        Arch.AMD64,
        context=Path("/repo"),
        budget=budget,
    )
    assert spec.builder == docker_ops.ClassicBuilder(memory="6144m", memory_swap="6144m", cpus="3")
    assert args.cabal_build_jobs == "3"
    assert spec.build_args["CABAL_BUILD_JOBS"] == "3"


def test_build_spec_for_is_native_and_unbounded_without_budget(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    _patch_version_resolvers(monkeypatch)
    spec, args = base_image.build_spec_for(
        Flavor.CPU,
        Arch.AMD64,
        context=Path("/repo"),
        extra_tags=("extra:tag",),
        no_cache=True,
    )
    assert spec.dockerfile == Path("/repo/docker/basecontainer.Dockerfile")
    assert spec.tags == (
        "docker.io/tuee22/hostbootstrap:basecontainer-cpu-amd64",
        "extra:tag",
    )
    assert spec.no_cache is True
    assert spec.builder == docker_ops.BuildKitBuilder()

    overridden = base_image.with_base_override(args, "override:base")
    assert overridden.base_image == "override:base"
    assert args.base_image == "ubuntu:24.04"


def test_build_spec_accepts_pre_resolved_args(monkeypatch: pytest.MonkeyPatch) -> None:
    _patch_version_resolvers(monkeypatch)
    args = base_image.compute_build_args(Flavor.CPU, Arch.AMD64)
    spec, resolved = base_image.build_spec_for(
        Flavor.CPU,
        Arch.AMD64,
        context=Path("/repo"),
        dockerfile=Path("/custom/Dockerfile"),
        args=args,
    )
    assert resolved is args
    assert spec.dockerfile == Path("/custom/Dockerfile")


def test_compatibility_smoke_uses_real_consumer() -> None:
    context = Path("/repo")
    digest = f"docker.io/tuee22/hostbootstrap@sha256:{'d' * 64}"
    spec = base_image.compatibility_smoke_spec(
        Flavor.CPU,
        Arch.ARM64,
        context=context,
        base_reference=digest,
        pull=True,
    )
    assert spec.dockerfile == context / "docker/compatibility-smoke.Dockerfile"
    assert spec.context == context
    assert spec.tags == ("hostbootstrap-base-compatibility:cpu-arm64",)
    assert spec.build_args == {"BASE_IMAGE": digest}
    assert spec.pull is True
    assert spec.no_cache is True
    assert spec.builder == docker_ops.BuildKitBuilder()


def test_compatibility_smoke_can_validate_local_base_before_publish() -> None:
    context = Path("/repo")
    image_id = f"sha256:{'a' * 64}"
    spec = base_image.compatibility_smoke_spec(
        Flavor.CPU,
        Arch.AMD64,
        context=context,
        base_reference=image_id,
        pull=False,
    )
    assert spec.build_args == {"BASE_IMAGE": image_id}
    assert spec.pull is False
    assert spec.no_cache is True
    assert spec.builder == docker_ops.ClassicBuilder()


def test_compatibility_smoke_consumer_needs_only_the_base_image() -> None:
    """The smoke's consumer must be buildable by the command this module emits.

    The demo's Dockerfile needs the ``hostbootstrap-builder`` named build context,
    the ``hostbootstrap-build-config`` secret and a ``check-code`` step presenting
    three more build secrets, so the smoke's own consumer asks for none of them.
    """
    dockerfile = Path(__file__).resolve().parent.parent / "docker/compatibility-smoke.Dockerfile"
    body = dockerfile.read_text(encoding="utf-8")
    declared = {
        line.split()[1].split("=")[0] for line in body.splitlines() if line.startswith("ARG ")
    }
    assert declared == {"BASE_IMAGE"}
    assert "--mount=type=secret" not in body
    assert "--from=" not in body


def test_compatibility_smoke_asks_a_consumer_question_past_the_store() -> None:
    """Toolchain and store are separate steps, and the consumer reaches past the store."""
    repo = Path(__file__).resolve().parent.parent
    body = (repo / "docker/compatibility-smoke.Dockerfile").read_text(encoding="utf-8")
    runs = re.split(r"^RUN ", body, flags=re.MULTILINE)[1:]
    toolchain = [run for run in runs if "ghc --version" in run]
    store = [run for run in runs if "package.db/*.conf" in run]
    assert len(toolchain) == 1 and len(store) == 1 and toolchain != store
    assert "'optimization: 2'" in body and "'packages: .'" in body
    depends = body.split("'  build-depends:'")[1].split("> /tmp/compatibility-smoke")[0]
    consumer = set(re.findall(r"'\s{4,6},?\s*([a-z][a-z0-9-]*)'", depends))
    manifests = "".join(
        manifest.read_text(encoding="utf-8")
        for manifest in (repo / "core" / "warm-deps").rglob("*.cabal")
    )
    absent = {name for name in consumer if name and name not in manifests}
    assert absent, "the consumer must depend on a package absent from both warm-deps manifests"


def _cabal_build_depends(path: Path) -> set[str]:
    """Every package name any ``build-depends`` field of one Cabal file lists."""
    lines = path.read_text(encoding="utf-8").splitlines()
    names: set[str] = set()
    index = 0
    while index < len(lines):
        field = re.match(r"^(\s*)build-depends:(.*)$", lines[index])
        index += 1
        if field is None:
            continue
        indent, body = len(field.group(1)), field.group(2)
        while index < len(lines) and (
            not lines[index].strip() or len(lines[index]) - len(lines[index].lstrip()) > indent
        ):
            body += " " + lines[index]
            index += 1
        for part in body.split(","):
            name = re.match(r"\s*([A-Za-z][A-Za-z0-9-]*)", part)
            if name:
                names.add(name.group(1))
    return names


def test_core_warm_manifest_lists_every_direct_non_boot_dependency() -> None:
    """The core closure is warm by listing, not by a transitive path."""
    repo = Path(__file__).resolve().parent.parent
    # GHC boot packages, `Win32` (Windows-only), the package's own libraries and the shared quality
    # package, which the base ships as audited source rather than resolving it from the warm store.
    exempt = {"bytestring", "file-io", "Win32", "hostbootstrap-core", "hostbootstrap-quality"}
    direct = _cabal_build_depends(repo / "core/hostbootstrap-core/hostbootstrap-core.cabal")
    listed = _cabal_build_depends(repo / "core/warm-deps/core/basecontainer-core-deps.cabal")
    assert sorted(direct - exempt - listed) == []


def test_base_dockerfile_probes_fail_the_build_and_name_its_input_classes() -> None:
    """No probe pipes into ``grep``; the toolchain is reachable by any uid."""
    repo = Path(__file__).resolve().parent.parent
    body = (repo / "docker/basecontainer.Dockerfile").read_text(encoding="utf-8")
    code = [line for line in body.splitlines() if not line.lstrip().startswith("#")]
    assert [line for line in code if re.search(r"\|\s*grep\b", line)] == []
    assert "/root/.ghcup" not in body
    assert "GHCUP_INSTALL_BASE_PREFIX=/opt/ghcup" in body
    header = body.split("ARG BASE_IMAGE")[0]
    assert "GHC_VERSION" in header and "LLVM_MAJOR" in header
    smoke = (repo / "docker/compatibility-smoke.Dockerfile").read_text(encoding="utf-8")
    for tool in ("ghc", "cabal"):
        assert (
            f"setpriv --reuid=65534 --regid=65534 --clear-groups -- {tool} --numeric-version"
            in smoke
        )


def test_base_style_sample_check_reads_the_committed_contract() -> None:
    """Both style tools find the committed options before the sample check runs."""
    lines = (
        (Path(__file__).resolve().parent.parent / "docker/basecontainer.Dockerfile")
        .read_text(encoding="utf-8")
        .splitlines()
    )
    check = next(i for i, line in enumerate(lines) if "fourmolu --mode check" in line)
    for name in ("fourmolu.yaml", ".hlint.yaml"):
        copy = f"COPY {name} /opt/basecontainer/haskell-deps/{name}"
        assert copy in lines
        assert lines.index(copy) < check


def test_dockerignore_excludes_build_state_at_every_depth() -> None:
    """Docker ignore patterns are context-root-anchored, unlike ``.gitignore``."""
    entries = {
        line.strip()
        for line in (Path(__file__).resolve().parent.parent / ".dockerignore")
        .read_text(encoding="utf-8")
        .splitlines()
        if line.strip() and not line.startswith("#")
    }
    anchored = {
        "**/dist-newstyle/",
        "**/.data/",
        "**/.build/",
        "**/.hostbootstrap/",
        "**/.test_data/",
        "**/cabal.project.freeze",
    }
    assert anchored <= entries
    # No root-only spelling of an anchored entry remains beside its `**/` form.
    assert {entry.removeprefix("**/") for entry in anchored}.isdisjoint(entries)


def _demo_path_constants(source: str) -> list[str]:
    """String constants that spell a ``demo`` path segment."""
    tree = ast.parse(source)
    return [
        node.value
        for node in ast.walk(tree)
        if isinstance(node, ast.Constant)
        and isinstance(node.value, str)
        and (
            node.value == "demo"
            or node.value.startswith(("demo/", "demo\\"))
            or "/demo/" in node.value
        )
    ]


def test_python_owns_no_demo_path() -> None:
    """The bootstrapper never reaches into the demo.

    Building the demo means holding build authority, and that authority has one
    home in the Haskell coordinator. A ``demo`` path segment appearing in any
    string constant under ``hostbootstrap/`` is the shape of the defect this
    replaced: the Python side reaching for a consumer whose build it cannot
    authorize. The check parses each module, so ``Path("demo") / "docker"`` and
    ``("demo", "docker")`` spell the segment and fail it. No module is exempt: the
    publisher's source gates name the core package and nothing else.
    """
    package = Path(__file__).resolve().parent.parent / "hostbootstrap"
    offenders = {
        module.name: found
        for module in sorted(package.glob("*.py"))
        if (found := _demo_path_constants(module.read_text(encoding="utf-8")))
    }
    assert offenders == {}


def test_demo_path_check_refuses_a_segment_spelling() -> None:
    for source in (
        'target = context / "demo" / "docker" / "Dockerfile"',
        'roots = ("demo", "docker")',
        'path = "demo/docker/Dockerfile"',
        'path = "build/demo/Dockerfile"',
    ):
        assert _demo_path_constants(source) != []
    roots = '_CONSUMER_ROOTS = (("demo", "src"),)'
    assert _demo_path_constants(roots) == ["demo"]


def test_one_ghc_version_governs_host_and_image() -> None:
    """The core family pin has two spellings that cannot import the bootstrapper constant.

    ``hostbootstrap.bootstrap.GHC_VERSION`` is the source: the host bootstrapper
    installs it, ``base_image`` passes it to the image build, and both are
    Python. The core workspace names it in Cabal syntax, so it cannot read the
    constant. A silent disagreement between them is exactly what left the
    published base on a compiler ``core/cabal.project`` could not select, so the
    agreement is asserted rather than assumed. A consumer asserts its own copy of
    the pin in its own gate.
    """
    repo_root = Path(__file__).resolve().parent.parent
    version = bootstrap.GHC_VERSION

    core_project = (repo_root / "core" / "cabal.project").read_text(encoding="utf-8")
    assert f"with-compiler: ghc-{version}" in core_project


_QUALITY_BEGIN = "# common quality release: begin"
_QUALITY_END = "# common quality release: end"


def _quality_block(body: str) -> str:
    """The Dockerfile lines between the two marker comments of the shipped quality release."""
    assert body.count(_QUALITY_BEGIN) == 1 and body.count(_QUALITY_END) == 1
    return body.split(_QUALITY_BEGIN)[1].split(_QUALITY_END, maxsplit=1)[0]


def _first_line(lines: list[str], needle: str, after: int = -1) -> int:
    """The index of the first line past ``after`` that contains ``needle``."""
    found = [index for index, line in enumerate(lines) if index > after and needle in line]
    assert found, f"no line after {after} contains {needle!r}"
    return found[0]


def test_quality_release_layers_follow_the_compiler_and_precede_the_style_tools() -> None:
    """The verifier runs right after the compiler, before any expensive layer of the image."""
    repo = Path(__file__).resolve().parent.parent
    lines = (repo / "docker/basecontainer.Dockerfile").read_text(encoding="utf-8").splitlines()
    compiler = _first_line(lines, 'ghcup install ghc "${GHC_VERSION}"')
    begin = _first_line(lines, _QUALITY_BEGIN, compiler)
    copy = _first_line(lines, f"COPY {source_census.STAGE_DIRECTORY.as_posix()}/ ", begin)
    verify = _first_line(lines, "hostbootstrap-source-quality verify --root", copy)
    readability = _first_line(lines, "exe:hostbootstrap-readability", verify)
    end = _first_line(lines, _QUALITY_END, readability)
    style = _first_line(lines, "fourmolu", end)
    warm = _first_line(lines, "COPY core/warm-deps/", style)
    assert [compiler, begin, copy, verify, readability, end, style, warm] == sorted(
        {compiler, begin, copy, verify, readability, end, style, warm}
    )


def test_quality_release_is_copied_only_from_the_staged_audit() -> None:
    """The image takes the publisher's audited files and nothing else of the quality tree."""
    repo = Path(__file__).resolve().parent.parent
    body = (repo / "docker/basecontainer.Dockerfile").read_text(encoding="utf-8")
    code = [
        line
        for line in _quality_block(body).splitlines()
        if line.strip() and not line.lstrip().startswith("#")
    ]
    root = source_census.BASECONTAINER_QUALITY_ROOT
    stage = source_census.STAGE_DIRECTORY.as_posix()
    manifest = source_census.MANIFEST_NAME
    assert f"ENV BASECONTAINER_QUALITY_ROOT={root}" in code
    assert [line for line in body.splitlines() if re.match(r"COPY\s+\S*quality", line)] == [
        f"COPY {stage}/ ${{BASECONTAINER_QUALITY_ROOT}}/"
    ]
    verify = (
        'hostbootstrap-source-quality verify --root "${BASECONTAINER_QUALITY_ROOT}"'
        f' < "${{BASECONTAINER_QUALITY_ROOT}}/{manifest}"'
    )
    assert any(verify in line for line in code)
    assert [line for line in code if line.startswith("ARG ")] == []
    assert [line for line in code if "|" in line] == []
    # `cabal install` builds every executable of the package from its source distribution, which
    # would build the verifier last instead of alone and first.
    assert [line for line in code if "cabal install" in line] == []
    alone = [
        line for line in code if "cabal build" in line and "hostbootstrap-source-quality" in line
    ]
    assert len(alone) == 1 and alone[0].count("exe:") == 1


#: The three shared quality tools the image puts on ``PATH``, and the smoke probes by name.
_QUALITY_TOOLS = (
    "hostbootstrap-source-quality",
    "hostbootstrap-quality",
    "hostbootstrap-readability",
)


def _fold(text: str) -> str:
    """*text* on one line: each backslash continuation becomes a single space."""
    return re.sub(r"\s*\\\n\s*", " ", text).strip()


def _folded_runs(text: str) -> list[str]:
    """The ``RUN`` instructions of *text*, in order, each folded onto one line."""
    return [
        _fold(instruction.split("\n\n")[0])
        for instruction in re.split(r"^RUN ", text, flags=re.MULTILINE)[1:]
    ]


def test_quality_release_block_pins_its_build_decisions() -> None:
    """Each decision of the two quality layers is stated, in order, so that none can be dropped quietly.

    A dropped job or heap cap, a lost build flag, a wrong package path, a missing symlink or a kept build
    tree shows only inside the image build, after the compiler layers.
    """
    repo = Path(__file__).resolve().parent.parent
    body = (repo / "docker/basecontainer.Dockerfile").read_text(encoding="utf-8")
    root = "${BASECONTAINER_QUALITY_ROOT}"
    package = source_census.QUALITY.package.as_posix()
    build = 'GHCRTS="${GHC_RTS_OPTS}" cabal build -j${CABAL_BUILD_JOBS}'
    verifier, *built = _QUALITY_TOOLS
    install = 'install -m 0755 "$(cabal list-bin {target})" "${{HASKELL_STYLE_TOOLS_DIR}}/{tool}"'
    assert _folded_runs(_quality_block(body)) == [
        "; ".join(
            [
                "set -eux",
                'mkdir -p "${HASKELL_STYLE_TOOLS_DIR}"',
                f'chmod -R a+rX "{root}"',
                f'cd "{root}"',
                f"printf '%s\\n' 'packages: {package}' 'package hostbootstrap-quality'"
                " '  flags: +source-analysis' > cabal.project",
                "cabal update",
                f"{build} exe:{verifier}",
                install.format(target=f"exe:{verifier}", tool=verifier),
                f'{verifier} verify --root "{root}" < "{root}/{source_census.MANIFEST_NAME}"',
            ]
        ),
        "; ".join(
            [
                "set -eux",
                f'cd "{root}"',
                f"{build} " + " ".join(f"exe:{tool}" for tool in built),
                f"for tool in {' '.join(built)}; do "
                + install.format(target='"exe:${tool}"', tool="${tool}")
                + "; done",
                f"for tool in {' '.join(_QUALITY_TOOLS)}; do "
                'ln -sf "${HASKELL_STYLE_TOOLS_DIR}/${tool}" "/usr/local/bin/${tool}"; done',
                f'rm -rf "{root}/dist-newstyle" "{root}/cabal.project"',
                f"{_QUALITY_TOOLS[2]} --help >/dev/null",
            ]
        ),
    ]


def _dockerignore_matches(pattern: str, path: str) -> bool:
    """Whether a ``.dockerignore`` pattern removes ``path``, or a directory above it, from the context."""
    expression = ""
    body = pattern.strip("/")
    index = 0
    while index < len(body):
        if body.startswith("**/", index):
            expression, index = expression + "(?:.*/)?", index + 3
        elif body.startswith("**", index):
            expression, index = expression + ".*", index + 2
        elif body[index] == "*":
            expression, index = expression + "[^/]*", index + 1
        elif body[index] == "?":
            expression, index = expression + "[^/]", index + 1
        else:
            expression, index = expression + re.escape(body[index]), index + 1
    parts = path.split("/")
    return any(
        re.fullmatch(expression, "/".join(parts[: count + 1])) for count in range(len(parts))
    )


def test_dockerignore_matcher_follows_the_context_root_anchoring() -> None:
    staged = "docker/build/quality-release/quality/app/Main.hs"
    assert _dockerignore_matches("build/", "build/output.txt")
    assert not _dockerignore_matches("build/", staged)
    assert _dockerignore_matches("**/build/", staged)
    assert _dockerignore_matches("docker/", staged)
    assert _dockerignore_matches("docker/build", staged)
    assert not _dockerignore_matches("*.lock", "docker/build/quality-release/a.lock")
    assert _dockerignore_matches("**/*.hs", staged)
    assert _dockerignore_matches("docker/build/quality-release/quality/app/Main.h?", staged)
    assert not _dockerignore_matches("**/dist-newstyle/", staged)


def test_staged_release_path_is_git_ignored_and_reaches_the_build_context() -> None:
    """The staged audit is never committed by accident and is never dropped from the Docker context."""
    repo = Path(__file__).resolve().parent.parent
    stage = source_census.STAGE_DIRECTORY.as_posix()
    ignored = [
        line.strip() for line in (repo / ".gitignore").read_text(encoding="utf-8").splitlines()
    ]
    assert "build/" in ignored
    assert [line for line in ignored if line.startswith("!")] == []
    patterns = [
        line.strip()
        for line in (repo / ".dockerignore").read_text(encoding="utf-8").splitlines()
        if line.strip() and not line.startswith("#")
    ]
    staged = [f"{stage}/{source_census.MANIFEST_NAME}"]
    for directory, names, files in os.walk(repo / "quality"):
        names[:] = [name for name in names if name != "dist-newstyle"]
        relative = Path(directory).relative_to(repo / "quality").as_posix()
        prefix = f"{stage}/quality" + ("" if relative == "." else f"/{relative}")
        staged.extend(f"{prefix}/{name}" for name in files)
    assert len(staged) > 1
    dropped = [
        f"{pattern} drops {path}"
        for pattern in patterns
        for path in staged
        if _dockerignore_matches(pattern, path)
    ]
    assert dropped == []


def _smoke_steps(body: str) -> list[str]:
    """The ``RUN`` instructions of the compatibility smoke, each with its continuation lines."""
    return [
        instruction.split("\n\n")[0]
        for instruction in re.split(r"^RUN ", body, flags=re.MULTILINE)[1:]
    ]


def _smoke_quality_steps(body: str) -> list[str]:
    """The ``RUN`` instructions that observe the shipped quality release."""
    return [step for step in _smoke_steps(body) if "BASECONTAINER_QUALITY_ROOT" in step]


def test_smoke_probes_pair_each_failure_with_a_control_and_assert_status_and_text() -> None:
    """A refusal probe states its exit status and its diagnostic; none can pass by failing otherwise."""
    repo = Path(__file__).resolve().parent.parent
    body = (repo / "docker/compatibility-smoke.Dockerfile").read_text(encoding="utf-8")
    steps = _smoke_quality_steps(body)
    assert len(steps) == 5
    assert "|| true" not in body and "| true" not in body
    root = 'root="${BASECONTAINER_QUALITY_ROOT:?the base ships no quality release}"'
    for step in steps:
        assert step.startswith(f"set -eu; \\\n    {root}"), step[:120]
        lines = [line for line in step.splitlines() if line.strip()]
        assert re.fullmatch(r'    echo "compatibility smoke: [^"]+"', lines[-1]), lines[-1]
        assert not any(line.lstrip().startswith("!") for line in lines)
        statements = re.split(r";\s*\\\n\s*", step)
        for number, statement in enumerate(statements):
            if "|| rc=$?" not in statement:
                continue
            assert statement.startswith("rc=0; out="), statement
            assert re.match(r'test "\$\{rc\}" -eq [0-9]$', statements[number + 1]), statement
            assert statements[number + 2].startswith('case "${out}" in '), statement
        assert step.count("|| rc=$?") == step.count('test "${rc}" -eq')
    other = [step for step in _smoke_steps(body) if step not in steps]
    assert len([step for step in other if "ghc --version" in step]) == 1
    assert len([step for step in other if "package.db/*.conf" in step]) == 1
    for step in steps:
        assert "ghc --version" not in step and "package.db/*.conf" not in step
        assert "'  build-depends:'" not in step


_SETPRIV = "setpriv --reuid=65534 --regid=65534 --clear-groups -- "
_FAIL = """printf '%s\\n' "${out}"; exit 1"""
_UNMATCHED = f"*) {_FAIL} ;; esac"
_INVENTORY_ARGS = (
    "--root /tmp/quality-consumer --package consumer.cabal --components components.txt"
)
_INVENTORY_CONTROL = (
    f'out="$(hostbootstrap-source-quality inventory {_INVENTORY_ARGS} 2>/dev/null)"'
)
_INVENTORY_REFUSAL = (
    f'rc=0; out="$(hostbootstrap-source-quality inventory {_INVENTORY_ARGS} 2>&1)" || rc=$?'
)
_READABILITY = "hostbootstrap-readability --root /tmp/quality-consumer --package consumer.cabal"
_MODULE = "printf '%s\\n' 'module Consumer (subject) where' '' "
_DOCS = 'rc=0; out="$(hostbootstrap-quality docs --root "${work}" 2>&1)" || rc=$?'
_VERIFY_AS_ROOT = (
    'out="$(hostbootstrap-source-quality verify --root "${root}" < "${root}/source-manifest.json")"'
)
_STALE_PROFILE = (
    """sed 's/^release:.*/release: "0.0.0.0"/' "${root}/quality/policy/example-consumer.yaml" """
    '> "${work}/quality/profile.yaml"'
)


def _accepts(pattern: str) -> str:
    """The ``case`` statement that lets a probe pass only when its output matches *pattern*."""
    return f'case "${{out}}" in {pattern}) ;; {_UNMATCHED}'


def _statements(step: str) -> list[str]:
    """The shell statements of one smoke ``RUN`` step, each folded onto one line."""
    return [_fold(statement) for statement in re.split(r";\s*\\\n\s*", step)]


def _smoke_quality_statements() -> list[list[str]]:
    """The statements of the five quality steps of the compatibility smoke, in order."""
    repo = Path(__file__).resolve().parent.parent
    body = (repo / "docker/compatibility-smoke.Dockerfile").read_text(encoding="utf-8")
    return [_statements(step) for step in _smoke_quality_steps(body)]


def _refusal_probes(statements: list[str]) -> list[tuple[int, str]]:
    """Each probe that expects a failure: its exit status and the statement that checks its output."""
    probes: list[tuple[int, str]] = []
    for index, statement in enumerate(statements):
        if "|| rc=$?" in statement:
            status = re.fullmatch(r'test "\$\{rc\}" -eq ([0-9])', statements[index + 1])
            assert status is not None, statement
            probes.append((int(status.group(1)), statements[index + 2]))
    return probes


def _happens_in_order(statements: list[str], expected: list[str]) -> bool:
    """Whether every statement of *expected* occurs among *statements*, in that order."""
    remaining = iter(statements)
    return all(any(statement == wanted for statement in remaining) for wanted in expected)


def test_smoke_probes_expect_one_exit_status_and_one_diagnostic_each() -> None:
    """Deleting a probe or one of a pair, or loosening a status or a diagnostic, changes a list below."""
    tamper = (
        "quality/policy/readability.json: copied bytes disagree with the audited source manifest"
    )
    usage = _accepts('*"Usage: hostbootstrap-quality docs --root"*')
    unknown = f'case "${{out}}" in *"unknown policy release"*) {_FAIL} ;; '
    expected = [
        [(1, usage), (1, usage)],
        [(1, _accepts(f'*"{tamper}"*'))],
        [
            (1, _accepts('*"source has no owning component: src/Fresh.hs"*')),
            (1, _accepts('*"missing component: exe:consumer-tool"*')),
        ],
        [(1, _accepts('*"READ003 Hard (outstanding)"*')), (2, _accepts('"configuration error"*'))],
        [
            (1, unknown + '*"has no governed contract at"*) ;; ' + _UNMATCHED),
            (1, _accepts('*"unknown policy release 0.0.0.0; expected ${release}"*')),
        ],
    ]
    assert [_refusal_probes(statements) for statements in _smoke_quality_statements()] == expected


def test_smoke_tools_start_as_root_and_as_the_other_uid_and_match_the_machine() -> None:
    """Every probe of the first two steps runs as root and again as uid 65534, and only those do."""
    tools, verify, *_ = _smoke_quality_statements()
    probes = {
        "tools": [
            "hostbootstrap-source-quality --help >/dev/null",
            "hostbootstrap-readability --help >/dev/null",
            'rc=0; out="$(hostbootstrap-quality 2>&1)" || rc=$?',
        ],
        "verify": [_VERIFY_AS_ROOT],
    }
    for name, statements in (("tools", tools), ("verify", verify)):
        lowered = [
            statement.replace(_SETPRIV, "") for statement in statements if _SETPRIV in statement
        ]
        assert lowered == probes[name]
        assert [statements.count(probe) for probe in probes[name]] == [1] * len(probes[name])
    assert verify.count('test "${out}" = "Verified ${n} copied inputs"') == 2
    machine = (
        f'for tool in {" ".join(_QUALITY_TOOLS)}; do kind="$(file -bL "$(command -v "${{tool}}")")"; '
        'case "$(uname -m):${kind}" in x86_64:*"ELF 64-bit"*"x86-64"*) ;; '
        'aarch64:*"ELF 64-bit"*"ARM aarch64"*) ;; '
        """*) printf '%s\\n' "${tool}: ${kind}"; exit 1 ;; esac; done"""
    )
    assert machine in "; ".join(tools)


def test_smoke_probes_prepare_their_subject_before_refusing_it() -> None:
    """The bad subject of each refusal exists before its probe, and is undone before the next one."""
    repo = Path(__file__).resolve().parent.parent
    holdout = json.loads(
        (repo / "quality/policy/readability-holdout.json").read_text(encoding="utf-8")
    )
    sample = next(record for record in holdout if record["id"] == "nested-statement-predicate")
    _tools, verify, census, readability, release = _smoke_quality_statements()
    catalog = f"{_READABILITY} --catalog quality/policy"
    prepared = {
        "verify": (
            verify,
            [
                'cp -R "${root}/quality" "${copy}/quality"',
                "printf ' ' >> \"${copy}/quality/policy/readability.json\"",
                'rc=0; out="$(hostbootstrap-source-quality verify --root "${copy}"'
                ' < "${root}/source-manifest.json" 2>&1)" || rc=$?',
                'rm -rf "${copy}"',
            ],
        ),
        "census": (
            census,
            [
                _INVENTORY_CONTROL,
                "printf '%s\\n' 'module Fresh where' > src/Fresh.hs",
                _INVENTORY_REFUSAL,
                "rm -f src/Fresh.hs",
                "printf '%s\\n' 'lib' 'exe:consumer-tool' > components.txt",
                _INVENTORY_REFUSAL,
                "printf '%s\\n' 'lib' > components.txt",
            ],
        ),
        "readability": (
            readability,
            [
                f'out="$({catalog}/readability.json)"',
                f"{_MODULE}'{sample['source']}' > src/Consumer.hs",
                f'rc=0; out="$({catalog}/readability.json 2>&1)" || rc=$?',
                f"{_MODULE}'subject :: Int' 'subject = 0' > src/Consumer.hs",
                f'rc=0; out="$({catalog}/absent.json 2>&1)" || rc=$?',
            ],
        ),
        "release": (
            release,
            [
                'cp "${root}/quality/policy/example-consumer.yaml" "${work}/quality/profile.yaml"',
                _DOCS,
                _STALE_PROFILE,
                _DOCS,
            ],
        ),
    }
    assert {
        name: _happens_in_order(statements, expected)
        for name, (statements, expected) in prepared.items()
    } == dict.fromkeys(prepared, True)


def test_smoke_failing_rule_is_the_calibrated_holdout_sample() -> None:
    """The module the smoke feeds the readability check is the shipped policy's own rejected sample."""
    repo = Path(__file__).resolve().parent.parent
    smoke = (repo / "docker/compatibility-smoke.Dockerfile").read_text(encoding="utf-8")
    records = json.loads(
        (repo / "quality/policy/readability-holdout.json").read_text(encoding="utf-8")
    )
    sample = [record for record in records if record["id"] == "nested-statement-predicate"]
    assert len(sample) == 1
    record = sample[0]
    assert record["outcome"] == "rejected"
    assert record["source"] in smoke
    assert f"{record['rule']} {record['level']} (outstanding)" in smoke


def test_smoke_runs_quality_probes_before_the_derived_consumer_plan() -> None:
    """The quality questions follow the style-tool step, and the derived plan stays last."""
    repo = Path(__file__).resolve().parent.parent
    body = (repo / "docker/compatibility-smoke.Dockerfile").read_text(encoding="utf-8")
    labels = [
        "compatibility smoke: the style tools the base guarantees both start",
        "compatibility smoke: the quality tools start as root",
        "compatibility smoke: the copied inputs verify against the source manifest",
        "compatibility smoke: the census admits a clean consumer",
        "compatibility smoke: the readability check passes a clean module",
        "compatibility smoke: the shipped quality release is ",
        "compatibility smoke: a derived consumer resolves a complete build plan",
    ]
    positions = [body.index(label) for label in labels]
    assert positions == sorted(positions)
    assert all(body.count(label) == 1 for label in labels)
