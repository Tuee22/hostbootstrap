# syntax=docker/dockerfile:1
# check=skip=InvalidDefaultArgInFrom
#
# The idiomatic hostbootstrap-demo project container — the reference shape every
# derived project copies (see documents/engineering/derived_dockerfile.md). The
# body runs in this order. It inherits the warm-store base, then installs the
# coordinator-selected builder and the secret-supplied config. It runs the
# authenticated `check-code` quality gate, then the warning-clean Cabal build
# of the project source (checked, not shipped). It builds the web bundle
# (purescript-bridge -> spago -> esbuild). The final layer materializes the
# builder bytes as the runtime binary, with the config, both public keys and the
# bundle, and requires each to be non-empty. tini is PID 1 under plain
# `docker run`; the chart's pod `command` replaces this ENTRYPOINT, so there
# the demo binary is PID 1.
#
# Only the build coordinator (build #3) builds this image: it supplies the
# `hostbootstrap-builder` named context, the four BuildKit secrets
# (`hostbootstrap-build-config`, `-channel`, `-verification`, `-coordinator`)
# and the two 64-hex key arguments below. A bare `docker build` lacks them and
# fails by design; see
# documents/engineering/derived_dockerfile.md#the-check-code-gate.
#
# Build context is the REPO ROOT (so the L0-direct demo can reach
# hostbootstrap-core's source).

ARG BASE_IMAGE
FROM ${BASE_IMAGE}

# The handoff and activation verification keys are public, and are shipped
# intentionally: each is installed beside /usr/local/bin/hostbootstrap-demo as
# hostbootstrap-demo.handoff.pub and hostbootstrap-demo.activation.pub. They are
# provisioned independently of source, config, and the signed handoff envelope;
# build #3 supplies the exact public halves.
ARG HANDOFF_VERIFICATION_KEY_HEX
ARG ACTIVATION_VERIFICATION_KEY_HEX

WORKDIR /workspace
# The demo is L0-direct: it needs hostbootstrap-core's source (the in-repo
# cabal.project references ../core/hostbootstrap-core).
COPY core/hostbootstrap-core /workspace/core/hostbootstrap-core
COPY quality /workspace/quality
COPY demo /workspace/demo
# The committed style contract, at the root both tools search upward to. Without
# it the in-image `check-code` below would run the formatter and linter on
# whatever their installed versions default to, which is the property the
# contract exists to remove — and a base rebuild could then change what passes
# with no repository change at all.
COPY fourmolu.yaml /workspace/fourmolu.yaml
COPY .hlint.yaml /workspace/.hlint.yaml

WORKDIR /workspace/demo
# The coordinator-selected builder is an integrity-bound named build context;
# it is not confidential and can exceed BuildKit's 500 KiB secret limit.  The
# canonical image-build config remains a secret. The builder is installed at
# a distinct libexec path before
# any source-generated binary can authorize the gate, and the signed channel
# binds their exact bytes. The final runtime entrypoint path is deliberately
# absent until the source-built binary is materialized in the final layer.
COPY --from=hostbootstrap-builder hostbootstrap-demo /usr/local/libexec/hostbootstrap-demo
RUN --mount=type=secret,id=hostbootstrap-build-config,required=true \
    chmod 0755 /usr/local/libexec/hostbootstrap-demo \
    && install -m 0644 /run/secrets/hostbootstrap-build-config /usr/local/libexec/hostbootstrap-demo.dhall \
    && install -m 0644 /run/secrets/hostbootstrap-build-config /usr/local/bin/hostbootstrap-demo.dhall \
    && test "${#HANDOFF_VERIFICATION_KEY_HEX}" -eq 64 \
    && test "${#ACTIVATION_VERIFICATION_KEY_HEX}" -eq 64 \
    && python3 -c "import binascii,sys; open('/usr/local/libexec/hostbootstrap-demo.handoff.pub','wb').write(binascii.unhexlify(sys.argv[1]))" "${HANDOFF_VERIFICATION_KEY_HEX}" \
    && python3 -c "import binascii,sys; open('/usr/local/libexec/hostbootstrap-demo.activation.pub','wb').write(binascii.unhexlify(sys.argv[1]))" "${ACTIVATION_VERIFICATION_KEY_HEX}" \
    && install -m 0644 /usr/local/libexec/hostbootstrap-demo.handoff.pub /usr/local/bin/hostbootstrap-demo.handoff.pub \
    && install -m 0644 /usr/local/libexec/hostbootstrap-demo.activation.pub /usr/local/bin/hostbootstrap-demo.activation.pub \
    && chmod 0644 /usr/local/libexec/hostbootstrap-demo.handoff.pub /usr/local/libexec/hostbootstrap-demo.activation.pub

# The mandatory code-check quality gate accepts only the signed, one-RUN secret
# presentation. The signed build channel and the `hostbootstrap-build-verification`
# secret are mounted for this one RUN only and are not persisted in the image.
RUN --mount=type=secret,id=hostbootstrap-build-channel,required=true \
    --mount=type=secret,id=hostbootstrap-build-verification,required=true \
    --mount=type=secret,id=hostbootstrap-build-coordinator,required=true \
    /usr/local/libexec/hostbootstrap-demo check-code

# Build the source-produced binary only after the independently selected
# builder has authenticated and passed the warning-clean gate.
RUN cabal build -j1 --enable-tests --enable-benchmarks all --ghc-options=-Werror \
    && built_binary="$(cabal list-bin --enable-tests --enable-benchmarks exe:hostbootstrap-demo)" \
    && test -s "${built_binary}"

# The web build: compile the Halogen SPA from the bridge-generated PureScript
# types and bundle it. The bridge codegen is re-homed into the build-image chain
# step (it runs before this image build and stages the generated sources into the
# context), so there is no `web bridge` verb — the command surface is fixed
# (development_plan_standards § P).
RUN cd web \
    && spago build \
    && esbuild --bundle --minify --outfile=public/app.js src/index.js

# The authenticated builder is already a source-built, digest-bound executable.
# Keep the in-image Cabal product as a checked build result, materialize the
# authenticated bytes at the ordinary runtime path in the final layer, and
# remove the build-only authority. BuildKit can otherwise export a large
# directly copied or linked executable as an empty snapshot even though an
# in-layer test -s succeeds.
RUN built_binary="$(cabal list-bin --enable-tests --enable-benchmarks exe:hostbootstrap-demo)" \
    && test -s "${built_binary}" \
    && dd if=/usr/local/libexec/hostbootstrap-demo of=/usr/local/bin/hostbootstrap-demo bs=4M status=none \
    && dd if=/usr/local/libexec/hostbootstrap-demo.dhall of=/usr/local/bin/hostbootstrap-demo.dhall status=none \
    && dd if=/usr/local/libexec/hostbootstrap-demo.handoff.pub of=/usr/local/bin/hostbootstrap-demo.handoff.pub status=none \
    && dd if=/usr/local/libexec/hostbootstrap-demo.activation.pub of=/usr/local/bin/hostbootstrap-demo.activation.pub status=none \
    && dd if=web/public/app.js of=web/public/app.runtime.js status=none \
    && rm web/public/app.js \
    && mv web/public/app.runtime.js web/public/app.js \
    && chmod 0755 /usr/local/bin/hostbootstrap-demo \
    && chmod 0644 /usr/local/bin/hostbootstrap-demo.dhall \
        /usr/local/bin/hostbootstrap-demo.handoff.pub \
        /usr/local/bin/hostbootstrap-demo.activation.pub \
        web/public/app.js \
    && rm /usr/local/libexec/hostbootstrap-demo \
    && rm /usr/local/libexec/hostbootstrap-demo.dhall \
    && rm /usr/local/libexec/hostbootstrap-demo.handoff.pub \
    && rm /usr/local/libexec/hostbootstrap-demo.activation.pub \
    && test -s /usr/local/bin/hostbootstrap-demo \
    && test -s /usr/local/bin/hostbootstrap-demo.dhall \
    && test "$(stat -c %s /usr/local/bin/hostbootstrap-demo.handoff.pub)" -eq 32 \
    && test "$(stat -c %s /usr/local/bin/hostbootstrap-demo.activation.pub)" -eq 32 \
    && test -s web/public/app.js

ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/hostbootstrap-demo"]
