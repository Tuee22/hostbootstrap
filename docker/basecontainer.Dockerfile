# syntax=docker/dockerfile:1.7
#
# Native-architecture hostbootstrap base. Its inputs fall in four classes:
#
#   resolved on the host by hostbootstrap/base_image.py for each build: Go, Node,
#   PureScript, kind, kubectl, Helm, the MinIO client, Pulumi, the AWS CLI URL
#   and the CUDA parent;
#   rolling at `docker build` time inside this file: nvkind `@latest`, Cabal
#   `recommended`, unversioned `fourmolu` and `hlint`, npm globals, Playwright
#   browsers, pip and Poetry, and Rust `stable`;
#   pinned: GHC through `GHC_VERSION` and LLVM through `LLVM_MAJOR`;
#   shipped: the common quality release, copied from the publisher's audited source and
#   verified, not resolved.

ARG BASE_IMAGE
FROM ${BASE_IMAGE}

ARG IMAGE_FLAVOR
ARG TARGETARCH
ARG LLVM_MAJOR
ARG HASKELL_STYLE_TOOLS_DIR
ARG GO_VERSION
ARG GO_DOWNLOAD_URL
ARG NODE_VERSION
ARG NODE_DOWNLOAD_URL
ARG PURESCRIPT_VERSION
ARG PURESCRIPT_DOWNLOAD_URL
ARG KIND_VERSION
ARG KIND_DOWNLOAD_URL
ARG KUBECTL_VERSION
ARG KUBECTL_DOWNLOAD_URL
ARG HELM_VERSION
ARG HELM_DOWNLOAD_URL
ARG PULUMI_VERSION
ARG PULUMI_DOWNLOAD_URL
ARG GHCUP_DOWNLOAD_URL
ARG GHC_VERSION
ARG MC_VERSION
ARG MC_DOWNLOAD_URL
ARG AWS_DOWNLOAD_URL
ARG CABAL_BUILD_JOBS=1
ARG GHC_RTS_OPTS=

ENV DEBIAN_FRONTEND=noninteractive

RUN set -eux; \
    rm -f /etc/apt/sources.list.d/cuda-*.list; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
        build-essential \
        binutils \
        bolt-${LLVM_MAJOR} \
        ca-certificates \
        clang-${LLVM_MAJOR} \
        cmake \
        curl \
        dnsutils \
        docker-compose-v2 \
        docker.io \
        file \
        g++ \
        gcc \
        gdb \
        git \
        gnupg \
        iproute2 \
        iptables \
        jq \
        less \
        libclang-rt-${LLVM_MAJOR}-dev \
        libdnnl-dev \
        libffi-dev \
        libgmp-dev \
        libmimalloc-dev \
        libncurses-dev \
        libnuma-dev \
        libpq-dev \
        libssl-dev \
        libtinfo-dev \
        lld-${LLVM_MAJOR} \
        llvm-${LLVM_MAJOR} \
        llvm-${LLVM_MAJOR}-dev \
        make \
        ninja-build \
        openssh-client \
        perl \
        pkg-config \
        protobuf-compiler \
        python3 \
        python3-dev \
        python-is-python3 \
        python3-pip \
        python3-venv \
        skopeo \
        sudo \
        tini \
        unzip \
        wget \
        xz-utils \
        zlib1g-dev; \
    rm -rf /var/lib/apt/lists/*

RUN set -eux; \
    mkdir -p /workspace /opt/build /opt/cache /opt/cache/go/bin /opt/cache/go/build /opt/cache/go/mod /usr/local/lib; \
    ln -s "/usr/lib/llvm-${LLVM_MAJOR}" /opt/llvm; \
    test -f /opt/llvm/lib/libbolt_rt_instr.a; \
    ln -sf /opt/llvm/lib/libbolt_rt_instr.a /usr/local/lib/libbolt_rt_instr.a

ENV BASECONTAINER_SOURCE_ROOT=/workspace \
    BASECONTAINER_BUILD_ROOT=/opt/build \
    BASECONTAINER_CACHE_ROOT=/opt/cache \
    CABAL_DIR=/opt/cache/cabal \
    PIP_CACHE_DIR=/opt/cache/python/pip \
    POETRY_CACHE_DIR=/opt/cache/python/pypoetry \
    POETRY_VIRTUALENVS_CREATE=false \
    POETRY_VIRTUALENVS_IN_PROJECT=false \
    PYTHONPYCACHEPREFIX=/opt/build/python/pycache \
    NPM_CONFIG_CACHE=/opt/cache/npm \
    NPM_CONFIG_PREFIX=/opt/build/node/global \
    PLAYWRIGHT_BROWSERS_PATH=/ms-playwright \
    CARGO_HOME=/opt/cache/cargo \
    CARGO_TARGET_DIR=/opt/build/rust/target \
    GOROOT=/opt/go \
    GOPATH=/opt/cache/go \
    GOCACHE=/opt/cache/go/build \
    GOMODCACHE=/opt/cache/go/mod \
    GOTOOLCHAIN=local \
    LLVM_CONFIG=/opt/llvm/bin/llvm-config \
    LIBRARY_PATH=/opt/llvm/lib \
    BOLT_RT_INSTR_LIB=/opt/llvm/lib/libbolt_rt_instr.a \
    GHCUP_INSTALL_BASE_PREFIX=/opt/ghcup \
    HASKELL_STYLE_TOOLS_DIR=${HASKELL_STYLE_TOOLS_DIR} \
    CC=clang-${LLVM_MAJOR} \
    CXX=clang++-${LLVM_MAJOR} \
    RUSTUP_TOOLCHAIN=stable \
    CARGO_HTTP_TIMEOUT=120 \
    CARGO_NET_RETRY=5 \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8

ENV PATH=/opt/llvm/bin:/opt/pulumi:/opt/go/bin:/opt/cache/go/bin:/opt/ghcup/.ghcup/bin:/opt/cache/cabal/bin:${HASKELL_STYLE_TOOLS_DIR}:/root/.cabal/bin:/opt/cache/cargo/bin:/opt/build/node/global/bin:/usr/local/bin:/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin

RUN set -eux; \
    tmpdir="$(mktemp -d)"; \
    curl -fsSL "${GO_DOWNLOAD_URL}" -o "${tmpdir}/go.tar.gz"; \
    rm -rf /opt/go; \
    tar -xzf "${tmpdir}/go.tar.gz" -C /opt; \
    rm -rf "${tmpdir}"; \
    v="$(/opt/go/bin/go version)"; \
    case "$v" in *"go${GO_VERSION}"*) ;; *) exit 1 ;; esac

RUN set -eux; \
    CGO_ENABLED=1 /opt/go/bin/go install "github.com/NVIDIA/nvkind/cmd/nvkind@latest"; \
    install -m 0755 /opt/cache/go/bin/nvkind /usr/local/bin/nvkind; \
    /usr/local/bin/nvkind --help >/dev/null

RUN set -eux; \
    export PIP_BREAK_SYSTEM_PACKAGES=1; \
    python -m pip install --ignore-installed --upgrade pip setuptools wheel poetry; \
    python -m pip --version; \
    poetry --version

RUN set -eux; \
    tmpdir="$(mktemp -d)"; \
    curl -fsSL "${NODE_DOWNLOAD_URL}" -o "${tmpdir}/node.tar.xz"; \
    tar -xJf "${tmpdir}/node.tar.xz" -C /usr/local --strip-components=1; \
    rm -f /usr/local/bin/npm /usr/local/bin/npx /usr/local/bin/corepack; \
    printf '%s\n' \
      '#!/bin/sh' \
      'exec /usr/local/bin/node /usr/local/lib/node_modules/npm/bin/npm-cli.js "$@"' \
      > /usr/local/bin/npm; \
    chmod 0755 /usr/local/bin/npm; \
    rm -rf "${tmpdir}"; \
    v="$(node --version)"; \
    test "$v" = "${NODE_VERSION}"; \
    NPM_CONFIG_PREFIX=/usr/local npm install -g npm; \
    npm --version

RUN set -eux; \
    tmpdir="$(mktemp -d)"; \
    curl -fsSL "${PURESCRIPT_DOWNLOAD_URL}" -o "${tmpdir}/purescript.tar.gz"; \
    tar -xzf "${tmpdir}/purescript.tar.gz" -C "${tmpdir}"; \
    install -m 0755 "${tmpdir}/purescript/purs" /usr/local/bin/purs; \
    rm -rf "${tmpdir}"; \
    v="$(purs --version)"; \
    test "$v" = "${PURESCRIPT_VERSION#v}"

RUN set -eux; \
    npm install -g @playwright/test esbuild playwright purs-tidy spago typescript; \
    playwright install --with-deps chromium firefox webkit; \
    rm -rf /root/.npm

RUN set -eux; \
    tmpdir="$(mktemp -d)"; \
    curl -fsSL "${GHCUP_DOWNLOAD_URL}" -o "${tmpdir}/ghcup"; \
    install -m 0755 "${tmpdir}/ghcup" /usr/local/bin/ghcup; \
    curl -fsSL "${KIND_DOWNLOAD_URL}" -o "${tmpdir}/kind"; \
    install -m 0755 "${tmpdir}/kind" /usr/local/bin/kind; \
    v="$(kind version)"; \
    case "$v" in *"${KIND_VERSION}"*) ;; *) exit 1 ;; esac; \
    curl -fsSL "${KUBECTL_DOWNLOAD_URL}" -o "${tmpdir}/kubectl"; \
    install -m 0755 "${tmpdir}/kubectl" /usr/local/bin/kubectl; \
    v="$(kubectl version --client)"; \
    case "$v" in *"${KUBECTL_VERSION}"*) ;; *) exit 1 ;; esac; \
    curl -fsSL "${HELM_DOWNLOAD_URL}" -o "${tmpdir}/helm.tgz"; \
    tar -xzf "${tmpdir}/helm.tgz" -C "${tmpdir}"; \
    install -m 0755 "${tmpdir}/linux-${TARGETARCH}/helm" /usr/local/bin/helm; \
    v="$(helm version --short)"; \
    case "$v" in *"${HELM_VERSION}"*) ;; *) exit 1 ;; esac; \
    curl -fsSL "${MC_DOWNLOAD_URL}" -o "${tmpdir}/mc"; \
    install -m 0755 "${tmpdir}/mc" /usr/local/bin/mc; \
    v="$(mc --version)"; \
    case "$v" in *"${MC_VERSION}"*) ;; *) exit 1 ;; esac; \
    curl -fsSL "${AWS_DOWNLOAD_URL}" -o "${tmpdir}/awscliv2.zip"; \
    unzip -q "${tmpdir}/awscliv2.zip" -d "${tmpdir}"; \
    "${tmpdir}/aws/install" --install-dir /opt/aws-cli --bin-dir /usr/local/bin; \
    aws --version; \
    curl -fsSL "${PULUMI_DOWNLOAD_URL}" -o "${tmpdir}/pulumi.tgz"; \
    tar -xzf "${tmpdir}/pulumi.tgz" -C /opt; \
    v="$(pulumi version)"; \
    test "$v" = "${PULUMI_VERSION}"; \
    rm -rf "${tmpdir}"

# GHC is pinned; Cabal rolls. The compiler is the Cabal store's ABI key — the
# store below lands at /opt/cache/cabal/store/ghc-<version>-<abi>/ — so a base
# whose compiler drifts from the one consumers select ships a store none of them
# can read. The same version is what the Python bootstrapper installs on the
# host and what the VM guest bootstrap pins, so this is one family constant
# rather than a third opinion (development_plan_standards.md § FF).
RUN set -eux; \
    ghcup install ghc "${GHC_VERSION}"; \
    ghcup set ghc "${GHC_VERSION}"; \
    ghcup install cabal recommended; \
    ghcup set cabal recommended; \
    v="$(ghc --numeric-version)"; \
    test "$v" = "${GHC_VERSION}"; \
    cabal --numeric-version

# common quality release: begin
# The shared quality package ships at one immutable release: the publisher's audited source, copied verbatim with its
# manifest from a tree that carries no Git metadata. The verifier is built alone and first, and must accept every
# copied byte before the other two tools are built. `cabal install` would build every executable of the package
# from its source distribution, so the tools are built with `cabal build` and copied from `cabal list-bin`.
# The staged directory exists only while `hostbootstrap base build` or `build-and-push` runs; a bare
# `docker build` stops at the COPY below.
ENV BASECONTAINER_QUALITY_ROOT=/opt/basecontainer/quality

COPY docker/build/quality-release/ ${BASECONTAINER_QUALITY_ROOT}/

RUN set -eux; \
    mkdir -p "${HASKELL_STYLE_TOOLS_DIR}"; \
    chmod -R a+rX "${BASECONTAINER_QUALITY_ROOT}"; \
    cd "${BASECONTAINER_QUALITY_ROOT}"; \
    printf '%s\n' \
      'packages: quality/hostbootstrap-quality.cabal' \
      'package hostbootstrap-quality' \
      '  flags: +source-analysis' \
      > cabal.project; \
    cabal update; \
    GHCRTS="${GHC_RTS_OPTS}" cabal build -j${CABAL_BUILD_JOBS} exe:hostbootstrap-source-quality; \
    install -m 0755 "$(cabal list-bin exe:hostbootstrap-source-quality)" "${HASKELL_STYLE_TOOLS_DIR}/hostbootstrap-source-quality"; \
    hostbootstrap-source-quality verify --root "${BASECONTAINER_QUALITY_ROOT}" < "${BASECONTAINER_QUALITY_ROOT}/source-manifest.json"

RUN set -eux; \
    cd "${BASECONTAINER_QUALITY_ROOT}"; \
    GHCRTS="${GHC_RTS_OPTS}" cabal build -j${CABAL_BUILD_JOBS} exe:hostbootstrap-quality exe:hostbootstrap-readability; \
    for tool in hostbootstrap-quality hostbootstrap-readability; do \
      install -m 0755 "$(cabal list-bin "exe:${tool}")" "${HASKELL_STYLE_TOOLS_DIR}/${tool}"; \
    done; \
    for tool in hostbootstrap-source-quality hostbootstrap-quality hostbootstrap-readability; do \
      ln -sf "${HASKELL_STYLE_TOOLS_DIR}/${tool}" "/usr/local/bin/${tool}"; \
    done; \
    rm -rf "${BASECONTAINER_QUALITY_ROOT}/dist-newstyle" "${BASECONTAINER_QUALITY_ROOT}/cabal.project"; \
    hostbootstrap-readability --help >/dev/null
# common quality release: end

RUN set -eux; \
    mkdir -p "${HASKELL_STYLE_TOOLS_DIR}"; \
    cabal update; \
    cabal install \
        --ignore-project \
        --installdir "${HASKELL_STYLE_TOOLS_DIR}" \
        --install-method=copy \
        --overwrite-policy=always \
        fourmolu \
        hlint; \
    ln -sf "${HASKELL_STYLE_TOOLS_DIR}/fourmolu" /usr/local/bin/fourmolu; \
    ln -sf "${HASKELL_STYLE_TOOLS_DIR}/hlint" /usr/local/bin/hlint

RUN set -eux; \
    tmpdir="$(mktemp -d)"; \
    curl -fsSL https://sh.rustup.rs -o "${tmpdir}/rustup-init.sh"; \
    sh "${tmpdir}/rustup-init.sh" -y --profile minimal --default-toolchain stable; \
    rm -rf "${tmpdir}"; \
    rustup component add llvm-tools-preview rustfmt; \
    rustc --version; \
    rustfmt --version

COPY core/warm-deps/ /opt/basecontainer/haskell-deps/

# Populate one best-effort store. Consumers use their normal cabal.project and
# may resolve/download/compile any missing or incompatible dependency.
RUN set -eux; \
    export GHCRTS="${GHC_RTS_OPTS}"; \
    cd /opt/basecontainer/haskell-deps; \
    cabal update; \
    cabal build all --only-dependencies -j${CABAL_BUILD_JOBS}; \
    cabal build all -j${CABAL_BUILD_JOBS}

COPY fourmolu.yaml /opt/basecontainer/haskell-deps/fourmolu.yaml
COPY .hlint.yaml /opt/basecontainer/haskell-deps/.hlint.yaml

RUN set -eux; \
    fourmolu --version; \
    hlint --version; \
    cd /opt/basecontainer/haskell-deps; \
    fourmolu --mode check core/app daemon/app; \
    hlint core/app daemon/app

# One Dockerfile serves CPU and CUDA parents. This filesystem-only check is the
# documented conditional exception and requires no host GPU.
RUN set -eux; \
    if [ -d /usr/local/cuda/lib64 ]; then \
      printf '/usr/local/cuda/lib64\n' > /etc/ld.so.conf.d/cuda.conf; \
      ldconfig; \
    fi

WORKDIR /workspace
