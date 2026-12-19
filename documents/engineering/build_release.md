# Build and Release

**Status**: Authoritative source
**Supersedes**: immutable-input and synthetic offline base validation
**Referenced by**: [documents index](../README.md), [base image](base_image.md),
[warm store](warm_store.md), [derived Dockerfile](derived_dockerfile.md)

> **Purpose**: Define the native rolling-base publish workflow and its real-consumer compatibility
> smoke, and the authority protocol for a derived image's attesting build gate.

## Workflow

Agents and maintainers publish one native architecture at a time:

```sh
poetry run hostbootstrap base build-and-push --arch amd64
```

Run the arm64 form on a native arm64 host and Docker engine. `--flavor` narrows to CPU or CUDA;
otherwise both flavors are selected and build concurrently unless `--sequential` is supplied.

The workflow runs these steps once, for all selected flavors together:

1. queries the Docker engine's architecture and refuses unless the requested, host, and engine
   architectures agree, before any source gate or image build;
2. runs the complete [source preflight](#source-preflight);
3. on Linux, measures host CPU and memory, refuses below the supported floor, and sizes a per-build budget
   (see [the host-sized budget](base_image.md#host-sized-warm-store-budget)); off Linux it measures nothing;
4. discovers current compatible upstream versions and URLs for every selected flavor, so a discovery
   failure for either flavor stops the command before any image build.

Then, for each selected flavor, it:

5. cold-builds the rolling tag with plain native `docker build`;
6. resolves the freshly built local image ID and, with the classic builder needed for daemon-local ID
   resolution, cold-builds the compatibility consumer against that immutable local ID, refusing before
   registry mutation if the consumer's build plan cannot be resolved on the new base;
7. pushes the rolling tag;
8. pulls that published tag so a same-named local image cannot mask registry state;
9. resolves the pulled repository digest as an identifier for this workflow;
10. cold-builds `docker/compatibility-smoke.Dockerfile` against that exact digest.

Both compatibility smokes observe the shared quality release the image ships and print the same release line.

Buildx, emulation, and multi-architecture manifest lists are outside this workflow.

## Source preflight

Before any build or push:

```text
Python code check
Python tests (hostbootstrap.test_all, including its coverage threshold)
common quality tool build
source census over the shared quality package and the core package
Haskell formatter over the audited core source roots, including provider-live
Haskell linter over the audited core library and application roots
core Cabal build/test with -Werror
```

The census builds nothing beyond the verifier and runs before any style or Cabal leg. It asks the shared
inventory for every authored input of both packages, admits the shared quality release only when the package's
Cabal version equals the release the repository's profile names, and refuses a source no component owns, a named
formatter exclusion that no longer exists, a core census with no Haskell source, and an input whose bytes changed
since the audit. The style legs then read the audited roots, and the audited quality files with their manifest are
staged under the Git-ignored `docker/build/quality-release/` for the Docker build alone and removed afterwards.

The style legs run before the Cabal legs, so a style regression fails in seconds rather than after a
full build, and each names the root it read. The audited census supplies the formatter and linter roots, and the
named CPP exclusions are canonical in
[where the style tools run](code_check_doctrine.md#where-the-style-tools-run). Both legs read the
committed `fourmolu.yaml` and `.hlint.yaml`, which fix the
tools' configurable options and so remove option drift. They do not fix the tools: `fourmolu` and
`hlint` are unpinned, and a tool upgrade that changes formatting or adds a default hint can still change
the verdict with no repository change; see
[code-check doctrine](code_check_doctrine.md#the-committed-style-contract).

Any failure stops before registry mutation. The in-image Fourmolu/HLint sample check verifies the
rolling tools themselves and does not replace source preflight.

The preflight and its Python and Cabal test inputs are independent of the worked demo. The cold-build
compatibility consumer comes from the publication workflow itself. The demo's Cabal, style, and live
checks run under the worked-demo gate.

## Current Status

The publisher schedules only core and shared-quality jobs before a Docker build: the Python checks and tests, the
shared-tool build and source census, the core Fourmolu and HLint gates, and the core Cabal build and tests. No
publisher test or path guard reads a consumer's files.
The [base-image and warm-store phase](../../DEVELOPMENT_PLAN/phase-23-base-image-and-warm-store.md) owns that
preflight and the boundary fixture. The [worked-demo phase](../../DEVELOPMENT_PLAN/phase-24-worked-demo.md) owns
the consumer's own checks.

The published base tags carry the shared quality release only after the native quality-tool publication sprint of the
[base-image and warm-store phase](../../DEVELOPMENT_PLAN/phase-23-base-image-and-warm-store.md) republishes the amd64
tags and the native arm64 publication sprint of the
[Apple Silicon acceptance phase](../../DEVELOPMENT_PLAN/phase-26-apple-silicon-substrate.md) republishes the arm64 tag.

## Authenticated derived-image gates

`HostBootstrap.Build` defines the authority protocol for a derived image's attesting gate. A separately
provisioned, long-lived Build signing identity is distinct from the handoff project key and the runtime
Activation key. One active coordinator bracket signs a canonical binding containing the installed project
identity, finalized spec and Production-config digests, build identifier, measured source-context digest,
coordinator-binary identity, exact builder-binary identity, and image-build frame. The intended build-engine
consumer delivers that binding and signature through a mounted secret/session file; an absent channel is an
explicit refusal and never falls back to the descriptive image-build config.

The binding's project coordinate and verifier's project input use `BuildProjectName`. The explicit
total `buildProjectNameFromText` assignment marks that descriptive role; `buildProjectNameText`
reads its text. It adds no validity or origin guarantee and accepts the prior descriptive inputs.
Its text display and wire field remain compatible. Existing identifier/frame nonempty checks stay
at canonical verification, in their original order.

The specification coordinate separately uses `BuildSpecDigest`, assigned explicitly at the finalized
codec observation and at each demo binding through `buildSpecDigestFromText`. Its ordinary
`buildSpecDigestText` eliminator preserves the text; it adds no hexadecimal, nonempty or provenance
guarantee. Existing comparison order, wire bytes, display and signature material remain compatible.

The configuration coordinate uses `BuildConfigDigest`, explicitly assigned at the validated config
observation and each demo binding through `buildConfigDigestFromText`. `buildConfigDigestText`
reads its existing text. Both spec/config roles are descriptive and add no format, nonempty or
origin assertion; swapping their opaque values at the canonical verifier is rejected at both slots.
Canonical binding bytes, display, signature material and ordered runtime checks remain compatible.

The identifier field uses `BuildIdentifier`, explicitly assigned through `buildIdentifierFromText`
at both demo binding routes and reconstructed after decoding its existing wire text. The ordinary
`buildIdentifierText` getter preserves that text. Empty values remain DATA; canonical verification's
existing nonempty-ID check stays after coordinator comparison and before the frame check. The
private authority stores the role while public `buildAuthorityBuildId` returns the same descriptive
`Text`; binding/authority display and signed wire bytes remain compatible.

The source observation uses `BuildSourceDigest` through total `buildSourceDigestFromText` assignment
at each demo binding and at the verifier's fresh-measurement boundary. Generic `measureSourceDigest`
continues to return `Text`. The ordinary `buildSourceDigestText` getter and public authority source
getter preserve their text outputs. This descriptive role adds no format or provenance guarantee;
canonical field bytes, source measurement, signatures and the existing source mismatch refusal remain
compatible and in the same verification order.

The coordinator observation uses `CoordinatorDigest` in its binding field, active signing coordinator
and canonical verifier input. `coordinatorDigestFromText` assigns only that descriptive role and
`coordinatorDigestText` reads its text. Generic binary measurements, direct builder bytes, independent
VM builder measurement and coordinator secret-file text keep their existing contracts. The role adds
no format, validity or provenance assertion;the installed key and live bracket still govern signing.
Canonical bytes, signatures, coordinator display and mismatch categories/order remain compatible.

The builder observation uses `BuilderDigest` through total `builderDigestFromText` assignment in
both bindings and at canonical verification's fresh binary-measurement boundary. Generic
`measureBinaryDigest` keeps returning `Text`,including accelerator callers. `builderDigestText`
reads the existing descriptive text without asserting validity or provenance. The direct builder
retains its shared raw coordinator measurement;the VM builder retains its independent observation.
Existing signed bytes,binary mismatch text/order and authority indices remain compatible.

The frame field uses `BuildFrameName` through total `buildFrameNameFromText` assignment in both
demo bindings and after wire decoding. `buildFrameNameText` reads its existing text. The private
frame and phase authority retain the role;public `imageBuildFrameName` still returns `Text`. Empty
names remain DATA and are refused only by the existing canonical check after the identifier check
and before measurement. Wire bytes,signatures,frame/phase display and one-use authority retain their
contracts;the role introduces no additional validity,format or provenance rule.

The verifier's source-root input uses `BuildSourceRoot`,assigned explicitly through
`buildSourceRootFromFilePath` at Command's existing selected context path. `buildSourceRootFilePath`
returns the same `FilePath` at the generic source measurement. The factory is total and adds no
absolute-path,nonempty,normalization or provenance rule. The measuring root is not a binding-wire
field;generic `measureSourceDigest`,source bytes and existing refusal order retain their contracts.

The verifier's selected builder input uses `BuilderPath` through total `builderPathFromFilePath`
assignment at Command's existing executable path. `builderPathFilePath` passes the same `FilePath`
to generic binary measurement. The role adds no validity,absolute-path,normalization or provenance
assertion. Source-root and builder path roles reject transposition at their two canonical inputs;
path descriptions add no wire field. Generic `measureBinaryDigest` and existing binary refusals,
signature material and verification order retain their contracts.

Inside the build, the reusable verifier uses an independently installed public key, independently supplied
project/spec/config/coordinator identities, and fresh measurements of the caller-supplied source-root and
builder paths. It authenticates those selected bytes but does not intrinsically establish that the paths name
the build engine's actual context and the running executable. Successful verification invokes a rank-2
continuation with the matching opaque `ImageBuildFrame` and `BuildInvocationAuthority`; callers do not choose
or retain their phantom identities. Each returned authority can authorize `CheckCodePhase` and `BuildPhase` at
most once each, and
those phase authorities cannot authorize lifecycle commands. A second verification of the same signed file
would create separate in-memory phase state; this protocol layer therefore does not claim global channel
consumption. Build grants authenticate the length-framed binding
under the dedicated `hostbootstrap/build/v1` domain. The verification key is provisioned before a coordinator
opens; it is not exported from the active coordinator or accepted from the channel. The coordinator's public
signing operation holds its live-state lock through signature construction, and an escaped coordinator refuses
after the bracket closes.

Source measurement hashes regular-file relative names and strict content bytes. POSIX names retain their
exact native bytes. Windows UTF-16 names use UTF-8 for valid scalar values and three-byte WTF-8 for an
unpaired code unit, so ordinary shared names have the same bytes on both hosts. Components join with one
`/` byte; entries sort by canonical relative-name bytes, and each name and content retains its length frame.
No case folding or Unicode normalization changes a name. The absolute measuring root, locale, modes,
empty directories and symlink-versus-copy distinction are excluded from the digest.

Filesystem metadata classifies source entries and builder/coordinator paths before content reads;
non-regular entries yield typed unavailability with the affected path. Filesystem traversal and reads,
including installed-key and channel reads, catch `IOException`, allowing asynchronous cancellation to
propagate. Channel framing bounds every declared length as `Word64` before narrowing, while preserving
exact field-count, UTF-8, signature-frame and trailing-byte checks.

This protocol is distinct from an ordinary developer invocation of `check-code`, which remains
sibling-config-gated and non-attesting. The demo's VM and Direct builders create a clean measured context,
resolve the rolling base to its freshly pulled repository digest, measure the selected coordinator and builder,
and sign a fresh binding. Channel, Build public key, coordinator identity, and canonical image-build config
reach Docker only as BuildKit secrets. The selected builder reaches the Dockerfile through the read-only
`hostbootstrap-builder` named build context, avoiding BuildKit's secret-size limit without weakening its measured
binding. The build disables layer-cache reuse. On the VM lane the cleanup opens before the first secret is pushed,
and every guest secret file, the context archive, the extracted context, and the builder context are removed on
every exit path, each removal running independently so one failed `rm` skips none of the others. Inside the image, `check-code` derives `/workspace/demo` and its own
executable path, verifies the grant, and consumes `CheckCodePhase` before the project hook. Only afterward does
the Dockerfile compile and install the source-produced binary. A baked config alone remains non-authoritative.

The coordinator requires the distinct provisioned `<executable>.build.key`; the handoff key is not accepted as
a substitute. Each of these refuses explicitly:

- a missing or malformed Build key or channel;
- changed source, config, or builder bytes;
- a foreign project or coordinator;
- a repeated use of a phase authority.

## Rolling selection and evidence

The published tag is the consumer discovery reference and intentionally moves. The source tree contains
no base-input lock. Rebuilding the same revision can select newer compatible parents, toolchains, and
packages.

A digest is still useful to identify the exact artifact just pulled and to bind the subsequent smoke
against a registry result rather than a stale local tag. That use does not make the digest a permanent
consumer pin and does not turn dynamic inputs into reproducibility evidence.

The compatibility smoke writes a separate Cabal consumer that needs only the selected base reference.
It starts the toolchain as root and as uid 65534, checks for packages registered against the image's
compiler, and starts the style tools. The consumer's `cabal build --dry-run all` must resolve a complete
plan, including dependencies that reach beyond the warm store. Downloads and builds may appear in the
plan. The smoke checks resolution without compiling or linking the consumer. See
[base image](base_image.md#republishing) for the checks.

## Local inspection versus publication

`hostbootstrap base build` may build a local image for inspection. Derived validation of the published
source of truth follows a `build-and-push`, explicit pull, and real-consumer smoke.
Do not silently substitute a same-named local base.

Publishing mutates Docker Hub, and agents perform it as required: the rebuild → republish → pull rule is
standing authority, described under [publication authority](base_image.md#publication-authority). A change
that leaves the base inputs untouched does not call for a publication.

## Evidence and partial failure

Output records selected versions, architecture/flavor, pushed tag, pulled digest, source-gate results,
and compatibility-smoke result. These identify what happened in that run; no committed replay manifest
is produced.

Each flavor is pushed after its build and local-ID smoke succeed. There is no multi-tag transaction, and
the two modes fail differently:

- **Sequential** (`--sequential`, or a single `--flavor`): flavors run one at a time and the command stops
  at the first failure, so later flavors are neither built nor pushed.
- **Concurrent** (both flavors, the default): both flavors run to completion, then the command raises the
  first failure in flavor order (CPU before CUDA). A failure in the other flavor appears only in that
  flavor's line-prefixed output.

A flavor whose whole sequence completed prints one `[<flavor>] published and validated <digest>` line. A
flavor that failed after its push prints no such line; whether its rolling tag changed is visible only in
its prefixed `docker push` output. If one flavor fails, read both and report which rolling tags changed and
which compatibility smokes completed; do not describe the whole set as atomic.

## Validation

Unit seams cover:

- architecture mismatch before mutation;
- dynamic resolver output feeding build arguments;
- source-gate failure before Docker build/push;
- build → local consumer smoke → push → pull → digest identification → published consumer smoke ordering;
- the smoke's use of the dedicated real-consumer Dockerfile, whose only build argument is the base
  reference and which mounts no secret and no named build context.

Live publication evidence — the dated run, the published tag, its resolved digest, and both smoke
results — belongs in the owning development-plan sprint, which for the rolling amd64 base tags is the
[base-image-publication-and-opportunistic-warm-store phase](../../DEVELOPMENT_PLAN/phase-23-base-image-and-warm-store.md)
and for the arm64 tags, published on the Apple Silicon machine, the
[Apple Silicon acceptance phase](../../DEVELOPMENT_PLAN/phase-26-apple-silicon-substrate.md).
This page states only the ordering the sequence must hold.
