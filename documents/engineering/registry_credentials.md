# Registry Credential Forwarding

**Status**: Authoritative source
**Supersedes**: N/A
**Referenced by**: [../README.md](../README.md), [../architecture/composition_methodology.md](../architecture/composition_methodology.md), [../architecture/binary_context_config.md](../architecture/binary_context_config.md), [../operations/demo_runbook.md](../operations/demo_runbook.md)

> **Purpose**: Define how the host's Docker Hub credentials are forwarded down the self-reference lift,
> state the exact limits of the current risk-reducing transport, and define the capability-bound target.

## TL;DR

- The outer host selects inline Docker Hub credentials from its Docker config. Discovery matches
  the normalized Docker Hub registry keys and returns an opaque `RegistryAuth` with a redacted
  `Show`. A host without an inline login can pull anonymously.
- The authenticated lift sends the projected Docker config over standard input to the installed
  provider binary. That binary launches Docker through the shared runner and supplies the
  credential in the Docker child's environment.

## Current Status

The demo uses the typed provider operation for build #3 and the published-base pull. Both
commands run after guest bootstrap installs the project binary. The build receives the transferred
context and Dockerfile as guest paths.

For forward lifecycle descent, the root discovers the inline login and binds that value to its
child launch. The admitted provider launch sends a bounded credential prelude over its private
pipe. The provider consumes exactly that prelude before opening the regular handoff, uses a
temporary Docker config, and carries the same credential into nested forward launches. An admitted
container launch forwards the variable to its Docker child when the credential is present. The
container consumes it at startup. An anonymous host uses the ordinary launches. [Composition and network algebra](../../DEVELOPMENT_PLAN/phase-21-composition-and-network-algebra.md)

## Why credentials are not in Dhall

The binary-context contract (see [binary_context_config](../architecture/binary_context_config.md)) says
every project binary at every level reads a sibling `<project>.dhall` describing the whole composition
topology. Credentials must **never** be part of that picture: a `<project>.dhall` is generated, streamed
between contexts, and read for inspection (`context show`), so a credential placed in it would be streamed
into the VM and the cluster and would survive on disk. The library's ordinary generated-config path
respects this boundary because `RegistryAuth` has no Dhall codec. That is not a whole-program proof: its
public `Text` accessor can be fed to a user-defined codec, logger, file write, or environment operation.
Treat “not in Dhall/durable state” as required policy and tested library behavior, not a state Haskell
currently makes impossible.

## The model (`HostBootstrap.Registry`)

| Surface | Contract |
|---|---|
| `RegistryAuth` and `registryConfigPayload` | The opaque value has a redacted `Show`. Its public accessor returns the minimal Docker Hub `config.json` as text. |
| `discoverHostRegistryAuth` | Reads `$DOCKER_CONFIG/config.json` or `~/.docker/config.json` and applies `dockerHubAuthFromConfig` to select exact normalized Docker Hub names with inline credentials. |
| `registryDockerInVM` | Describes a provider build or pull. The authenticated path folds the installed binary's typed Docker operation and sends the credential on standard input. |
| `registryAuthLiftPlan` | Folds one provider and one terminal container. It adds `-e HOSTBOOTSTRAP_REGISTRY_AUTH` to the container launch and supplies the Docker arguments to the provider binary. A config-delivering container reserves standard input for its configuration. |
| `liftSubcommandWithAuth` | Uses the authenticated dispatch when a credential and eligible route are present. Other cases use the ordinary lift. |
| `withForwardedRegistryAuth` | Consumes the forwarded variable in a Linux frame, unsets the variable with `unsetEnv`, and restores the previous Docker config when the action ends. |

## How forwarding crosses each boundary

- **Provider build and pull.** The binary reads the Docker Hub payload on standard input and writes
  a private temporary config. The Docker child's `DOCKER_CONFIG` names that directory. Bracket
  cleanup removes it when the child finishes.
- **Lifecycle provider.** `writeRegistryHandoffAuth` frames the projected credential for the
  provider's private input. `withRegistryHandoffAuth` consumes one credential and hands the
  remaining pipe to the regular handoff. Its typed value goes to the next admitted forward edge.
- **Container lift.** The typed operation or admitted lifecycle process gives the Docker child
  the value of `HOSTBOOTSTRAP_REGISTRY_AUTH` in its environment. The launch carries the variable name in `argv`.
  Inside the container, `withForwardedRegistryAuth` consumes the value into a temporary Docker config
  for nested `kind` and Docker calls.

Registry builds on the shared Lift fold. The private launcher and consumer keep the credential
out of project configuration and constructed `argv`. Docker stores a forwarded environment value
in the container configuration until removal. Abrupt termination can leave a temporary config
directory.

The anonymous consumer pull behavior is separate from maintainer development policy. A logged-out
development session stops under the [publication authority](base_image.md#publication-authority).

## Where the inline token comes from (per-host login)

Discovery reads an **inline** token only. For the ordinary Hub key,
`auths."https://index.docker.io/v1/"`, `dockerHubAuthFromConfig` keeps the matching entry verbatim —
both the `auth` (base64 `username:token`) and any `identitytoken` field — and forwards it. The
filter matches the exact normalised names above and nothing containing `docker.io` otherwise. It
deliberately does **not** resolve credential stores
(`credsStore`/`credHelpers`) — no `docker-credential-*` helper is ever invoked. So the credential must
live inline in `config.json`, which is exactly what a plain `docker login` writes **when no credential
helper is configured**:

- **Linux** and **Windows (standalone Docker CLI, no Docker Desktop)** — a bare `docker.exe`/`docker`
  with no `credsStore` set writes the token inline on `docker login -u <user>` (paste a Docker Hub
  **Personal Access Token**). This is the symmetric, zero-configuration path: the same inline shape is
  discovered and forwarded on both. The Windows CLI is the static binary from
  `https://download.docker.com/win/static/stable/x86_64/` (no daemon, no Docker Desktop needed — `docker
  login` is a registry API call). Prefer a PAT over a password: inline is base64, plaintext at rest.
- **macOS (Docker Desktop → `osxkeychain`)** and **Windows with a helper (`wincred` / Docker Desktop
  `desktop`)** — the helper stores the secret in the OS keystore, leaving `config.json` with the
  `docker.io` key but **no** inline `auth`, so discovery yields `Nothing` and pulls run anonymously. The
  workaround is the `DOCKER_CONFIG` override: point it at a directory whose `config.json` carries a
  plaintext Docker Hub `auths` entry (a PAT), which `discoverHostRegistryAuth` reads in preference to
  `~/.docker/config.json`. See the [demo runbook](../operations/demo_runbook.md) per-substrate notes.

## Required Policy And Current Limits

The following are forbidden:

- a credential field, env-reference, or path in any `<project>.dhall`, `ConfigArtifact`, or `HostConfig`;
- writing the credential to a durable project file in the VM or a container image layer, or mounting the
  host Docker config into a VM or container;
- putting the credential value directly in constructed `argv`;
- requiring a Docker Hub login: with no host login, every pull runs anonymously and the run proceeds.

Current limits of the transport:

- `stdin` and a forwarded environment-variable name keep the value out of constructed `argv`, but an
  environment value is not out of band: OS and Docker inspection can read it, and Docker stores it in the
  container's configuration until the container is removed.
- The temporary `DOCKER_CONFIG` directories are removed by `bracket` cleanup, which uncatchable
  termination skips.

> **Scope note.** This doctrine governs the **host Docker Hub credential** forwarded
> down the lift. It does **not** govern an in-cluster application secret — e.g. the
> `hostbootstrap-demo` `object-store-credentials` Kubernetes Secret (the root
> S3 credentials the `registry:2` s3 driver authenticates with). A k8s Secret is an
> in-cluster runtime resource rather than a `<project>.dhall` field. The demo currently
> hardcodes both values in `demo/src/HostBootstrapDemo/Commands.hs` and renders them into
> a manifest; Kubernetes Secret encoding does not make those source constants secret. See
> [in_cluster_registry.md](in_cluster_registry.md).

## Target Capability Boundary

The target does not expose credential bytes as `Text`. Discovery validates an exact canonical registry
identity and returns an opaque, scope/registry/credential-id-indexed capability. A plan-authorized pull
operation consumes that capability through one broker-owned transport and returns only a redacted
outcome; configuration, logging, and artifact APIs cannot accept it. A replayed, wrong-plan,
wrong-registry, or expired grant is rejected.

OS transport still has an honesty boundary. A supported strong mode must use a substrate mechanism whose
same-privilege visibility and crash cleanup can be stated precisely (for example, an inherited
descriptor/anonymous pipe owned by the child operation). A container receives the payload over such a
descriptor or `stdin`, never through an environment variable, because Docker persists environment values in
the container's configuration. If the substrate cannot meet the requested
confidentiality or cleanup guarantee, planning returns `Unsupported`; documentation must not upgrade
best-effort temporary-file/environment handling into “never exposed” or “always scrubbed.”

## Validation

- `RegistrySpec` checks Docker Hub key selection, redacted output, the exact Incus, Lima, and WSL2
  dispatches, anonymous dispatch, and the configuration-delivery guard.
- The private entry tests run a Docker fixture as a child. They check the requested argv, that
  standard input belongs to the credential reader, the child environment, and temporary config cleanup.
- The lifecycle fixture compares exact host-to-provider and provider-to-container argv with
  both a fixture login and an anonymous launch. It observes the fixture credential in the Docker
  launch environment.
- The demo tests pin the transferred context and Dockerfile on the VM build route. [Composition and network algebra](../../DEVELOPMENT_PLAN/phase-21-composition-and-network-algebra.md)
