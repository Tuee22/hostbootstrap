# syntax=docker/dockerfile:1
# check=skip=InvalidDefaultArgInFrom
#
# The real-consumer compatibility smoke for a newly built or freshly published base tag.
#
# The base-image-and-warm-store phase runs this consumer once against the fresh
# local image ID before publication and once against the exact pulled digest. It
# asks the one question
# the smoke exists to answer: is this image usable by a project that builds FROM it?
#
# It asks that question of a package the base has never seen. Resolving
# /opt/basecontainer/haskell-deps — the warm store's own package set — is close
# to tautological: it re-resolves the very description whose resolution produced
# the store, so it would succeed on an image no derived project could use. The
# consumer written below is a separate package with its own name, version and
# dependency list, and it names the dependency shape a real derived project has
# rather than the store's.
#
# The base also ships the common quality release: the shared quality tools and the audited
# manifest of the source they were built from. The probes after the style-tool step observe it
# directly. The tools start as root and as another uid, every copied input verifies, the shipped
# inventory and readability check refuse controlled bad inputs by name, and the release is the
# one the shipped package declares.
#
# It is deliberately NOT the demo's Dockerfile. That one needs the
# `hostbootstrap-builder` named build context, the `hostbootstrap-build-config`
# secret, and a `check-code` step whose one RUN presents the
# `hostbootstrap-build-channel`, `hostbootstrap-build-verification` and
# `hostbootstrap-build-coordinator` secrets. Driving it would require the Python
# bootstrapper to mint build authority, a second authority surface the
# architecture exists to prevent. The demo's own authenticated build is exercised
# by the worked-demo phase, through the coordinator that owns it.
#
# Build with:
#   docker build -f docker/compatibility-smoke.Dockerfile --build-arg BASE_IMAGE=<reference> .

ARG BASE_IMAGE
FROM ${BASE_IMAGE}

# The compiler and the package tool the base exists to carry.
RUN set -eu; \
    ghc --version; \
    cabal --version; \
    echo "compatibility smoke: the toolchain starts"

# The same toolchain is reachable by an arbitrary non-root uid, as a container leg
# that runs as the host's uid needs it to be.
RUN set -eu; \
    setpriv --reuid=65534 --regid=65534 --clear-groups -- ghc --numeric-version; \
    setpriv --reuid=65534 --regid=65534 --clear-groups -- cabal --numeric-version; \
    echo "compatibility smoke: the toolchain starts as a non-root uid"

# The warm store: $CABAL_DIR is set, a store directory keyed to this image's own
# compiler exists, and at least one package is registered in it. A store keyed
# to another compiler fails here.
RUN set -eu; \
    test -d "${CABAL_DIR:?CABAL_DIR is not set in the published base}"; \
    set -- "${CABAL_DIR}/store/ghc-$(ghc --numeric-version)-"*; \
    test -d "$1"; \
    set -- "$1"/package.db/*.conf; \
    test -f "$1"; \
    echo "compatibility smoke: the warm store matches the compiler and holds packages"

# The code-check doctrine treats the presence of the formatter and the linter as
# part of what the base guarantees. They also run in the host source gate
# (`_style_gates` in hostbootstrap/cli.py), in the base build's sample check and
# in every derived project's container check-code, so an image without them
# would fail those places rather than here; they are started here.
RUN set -eu; \
    fourmolu --version; \
    hlint --version; \
    echo "compatibility smoke: the style tools the base guarantees both start"

# The common quality release the base ships. Each probe that expects a refusal is paired with a
# control that succeeds on the same subject, and each asserts the exit status and the diagnostic
# text itself, so a tool that merely fails, or fails for another reason, fails the smoke. The
# base is published only if it carries the release, so an older tag fails here until it is
# republished.
#
# The quality tools start as root and as an arbitrary non-root uid, and each is a native binary
# for the machine this image runs on.
RUN set -eu; \
    root="${BASECONTAINER_QUALITY_ROOT:?the base ships no quality release}"; \
    test -f "${root}/source-manifest.json"; \
    hostbootstrap-source-quality --help >/dev/null; \
    hostbootstrap-readability --help >/dev/null; \
    rc=0; out="$(hostbootstrap-quality 2>&1)" || rc=$?; \
    test "${rc}" -eq 1; \
    case "${out}" in *"Usage: hostbootstrap-quality docs --root"*) ;; *) printf '%s\n' "${out}"; exit 1 ;; esac; \
    setpriv --reuid=65534 --regid=65534 --clear-groups -- hostbootstrap-source-quality --help >/dev/null; \
    setpriv --reuid=65534 --regid=65534 --clear-groups -- hostbootstrap-readability --help >/dev/null; \
    rc=0; out="$(setpriv --reuid=65534 --regid=65534 --clear-groups -- hostbootstrap-quality 2>&1)" || rc=$?; \
    test "${rc}" -eq 1; \
    case "${out}" in *"Usage: hostbootstrap-quality docs --root"*) ;; *) printf '%s\n' "${out}"; exit 1 ;; esac; \
    for tool in hostbootstrap-source-quality hostbootstrap-quality hostbootstrap-readability; do \
      kind="$(file -bL "$(command -v "${tool}")")"; \
      case "$(uname -m):${kind}" in \
        x86_64:*"ELF 64-bit"*"x86-64"*) ;; \
        aarch64:*"ELF 64-bit"*"ARM aarch64"*) ;; \
        *) printf '%s\n' "${tool}: ${kind}"; exit 1 ;; \
      esac; \
    done; \
    echo "compatibility smoke: the quality tools start as root and as a non-root uid and match the image machine"

# Every shipped input verifies against the audited manifest, and one changed byte is refused by
# name. The verifier needs no Git metadata, as in this image.
RUN set -eu; \
    root="${BASECONTAINER_QUALITY_ROOT:?the base ships no quality release}"; \
    n="$(jq length "${root}/source-manifest.json")"; \
    test "${n}" -gt 0; \
    out="$(hostbootstrap-source-quality verify --root "${root}" < "${root}/source-manifest.json")"; \
    test "${out}" = "Verified ${n} copied inputs"; \
    out="$(setpriv --reuid=65534 --regid=65534 --clear-groups -- hostbootstrap-source-quality verify --root "${root}" < "${root}/source-manifest.json")"; \
    test "${out}" = "Verified ${n} copied inputs"; \
    copy="$(mktemp -d)"; \
    cp -R "${root}/quality" "${copy}/quality"; \
    printf ' ' >> "${copy}/quality/policy/readability.json"; \
    rc=0; out="$(hostbootstrap-source-quality verify --root "${copy}" < "${root}/source-manifest.json" 2>&1)" || rc=$?; \
    test "${rc}" -eq 1; \
    case "${out}" in *"quality/policy/readability.json: copied bytes disagree with the audited source manifest"*) ;; *) printf '%s\n' "${out}"; exit 1 ;; esac; \
    rm -rf "${copy}"; \
    echo "compatibility smoke: the copied inputs verify against the source manifest and a changed byte is refused"

# A consumer package is audited by the shipped inventory: a clean package is admitted, a source no
# component owns is refused by path, and a roster naming a component the package lacks is refused
# by name. The consumer is built here, from the base alone.
RUN set -eu; \
    root="${BASECONTAINER_QUALITY_ROOT:?the base ships no quality release}"; \
    rm -rf /tmp/quality-consumer; \
    mkdir -p /tmp/quality-consumer/src /tmp/quality-consumer/quality/policy; \
    cd /tmp/quality-consumer; \
    git init -q; \
    printf '%s\n' 'cabal-version: 2.4' 'name: consumer' 'version: 0.1.0.0' 'build-type: Simple' '' 'library' '  default-language: Haskell2010' \
      '  hs-source-dirs: src' '  exposed-modules: Consumer' '  build-depends: base' > consumer.cabal; \
    printf '%s\n' 'lib' > components.txt; \
    printf '%s\n' 'module Consumer (subject) where' '' 'subject :: Int' 'subject = 0' > src/Consumer.hs; \
    cp "${root}/quality/policy/readability.json" quality/policy/readability.json; \
    out="$(hostbootstrap-source-quality inventory --root /tmp/quality-consumer --package consumer.cabal --components components.txt 2>/dev/null)"; \
    case "${out}" in *'"consumer.cabal"'*'"src/Consumer.hs"'*) ;; *) printf '%s\n' "${out}"; exit 1 ;; esac; \
    printf '%s\n' 'module Fresh where' > src/Fresh.hs; \
    rc=0; out="$(hostbootstrap-source-quality inventory --root /tmp/quality-consumer --package consumer.cabal --components components.txt 2>&1)" || rc=$?; \
    test "${rc}" -eq 1; \
    case "${out}" in *"source has no owning component: src/Fresh.hs"*) ;; *) printf '%s\n' "${out}"; exit 1 ;; esac; \
    rm -f src/Fresh.hs; \
    printf '%s\n' 'lib' 'exe:consumer-tool' > components.txt; \
    rc=0; out="$(hostbootstrap-source-quality inventory --root /tmp/quality-consumer --package consumer.cabal --components components.txt 2>&1)" || rc=$?; \
    test "${rc}" -eq 1; \
    case "${out}" in *"missing component: exe:consumer-tool"*) ;; *) printf '%s\n' "${out}"; exit 1 ;; esac; \
    printf '%s\n' 'lib' > components.txt; \
    echo "compatibility smoke: the census admits a clean consumer and refuses a fresh source and a missing component"

# The shipped readability check passes the clean consumer, rejects a module that breaks a common
# rule, and refuses to run without the policy catalog. The breaking module is the calibrated
# holdout sample of the shipped policy, so the rule that fires is the one the policy rejects.
RUN set -eu; \
    root="${BASECONTAINER_QUALITY_ROOT:?the base ships no quality release}"; \
    cd /tmp/quality-consumer; \
    out="$(hostbootstrap-readability --root /tmp/quality-consumer --package consumer.cabal --catalog quality/policy/readability.json)"; \
    case "${out}" in *"1 analyzed inputs"*) ;; *) printf '%s\n' "${out}"; exit 1 ;; esac; \
    printf '%s\n' 'module Consumer (subject) where' '' 'subject = do { value <- load; if (if p then (if q then (if r then yes else no) else no) else no) then emit value else skip }' > src/Consumer.hs; \
    rc=0; out="$(hostbootstrap-readability --root /tmp/quality-consumer --package consumer.cabal --catalog quality/policy/readability.json 2>&1)" || rc=$?; \
    test "${rc}" -eq 1; \
    case "${out}" in *"READ003 Hard (outstanding)"*) ;; *) printf '%s\n' "${out}"; exit 1 ;; esac; \
    printf '%s\n' 'module Consumer (subject) where' '' 'subject :: Int' 'subject = 0' > src/Consumer.hs; \
    rc=0; out="$(hostbootstrap-readability --root /tmp/quality-consumer --package consumer.cabal --catalog quality/policy/absent.json 2>&1)" || rc=$?; \
    test "${rc}" -eq 2; \
    case "${out}" in "configuration error"*) ;; *) printf '%s\n' "${out}"; exit 1 ;; esac; \
    echo "compatibility smoke: the readability check passes a clean module, rejects a rule violation and refuses a missing policy"

# The shipped policy release is the release the package declares: a profile that names it passes
# the release check, and a stale release is refused with the release this image expects. The tree
# is empty, so the control ends on the missing governed contract and not on a clean pass; what
# differs between the two runs is the release check alone. The release this image ships is
# recorded by the last line of the step.
RUN set -eu; \
    root="${BASECONTAINER_QUALITY_ROOT:?the base ships no quality release}"; \
    release="$(sed -n 's/^version:[[:space:]]*//p' "${root}/quality/hostbootstrap-quality.cabal")"; \
    test -n "${release}"; \
    work="$(mktemp -d)"; \
    mkdir -p "${work}/documents" "${work}/DEVELOPMENT_PLAN" "${work}/quality"; \
    cp "${root}/quality/policy/example-consumer.yaml" "${work}/quality/profile.yaml"; \
    rc=0; out="$(hostbootstrap-quality docs --root "${work}" 2>&1)" || rc=$?; \
    test "${rc}" -eq 1; \
    case "${out}" in *"unknown policy release"*) printf '%s\n' "${out}"; exit 1 ;; *"has no governed contract at"*) ;; *) printf '%s\n' "${out}"; exit 1 ;; esac; \
    sed 's/^release:.*/release: "0.0.0.0"/' "${root}/quality/policy/example-consumer.yaml" > "${work}/quality/profile.yaml"; \
    rc=0; out="$(hostbootstrap-quality docs --root "${work}" 2>&1)" || rc=$?; \
    test "${rc}" -eq 1; \
    case "${out}" in *"unknown policy release 0.0.0.0; expected ${release}"*) ;; *) printf '%s\n' "${out}"; exit 1 ;; esac; \
    rm -rf "${work}"; \
    echo "compatibility smoke: the shipped quality release is ${release} on $(uname -m)"

# A derived project resolves a complete build plan on this image. Resolution
# alone is the check: a full build would measure the store's contents rather
# than its usability, and would put a multi-minute compile inside a publication
# gate. The plan is allowed to reuse store artifacts where they match and to
# resolve normally where they do not — that is the warm store's stated contract,
# an opportunistic cache rather than a lock, so a plan that names downloads is a
# pass and a plan that cannot be produced at all is the failure this catches.
RUN set -eu; \
    mkdir -p /tmp/compatibility-smoke/src; \
    printf '%s\n' \
      'cabal-version: 2.4' \
      'name: hostbootstrap-compatibility-smoke' \
      'version: 0.1.0.0' \
      'build-type: Simple' \
      '' \
      'library' \
      '  default-language: Haskell2010' \
      '  hs-source-dirs: src' \
      '  exposed-modules: ConsumerProbe' \
      '  build-depends:' \
      '      base' \
      '    , bytestring' \
      '    , containers' \
      '    , dhall' \
      '    , filepath' \
      '    , optparse-applicative' \
      '    , edit-distance' \
      '    , text' \
      > /tmp/compatibility-smoke/hostbootstrap-compatibility-smoke.cabal; \
    printf '%s\n' \
      'module ConsumerProbe (probe) where' \
      '' \
      'probe :: Int' \
      'probe = 0' \
      > /tmp/compatibility-smoke/src/ConsumerProbe.hs; \
    printf '%s\n' \
      'packages: .' \
      'optimization: 2' \
      > /tmp/compatibility-smoke/cabal.project; \
    cd /tmp/compatibility-smoke; \
    cabal build --dry-run all; \
    echo "compatibility smoke: a derived consumer resolves a complete build plan"
