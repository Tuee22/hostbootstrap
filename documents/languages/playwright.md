# Playwright

**Status**: Supporting reference
**Supersedes**: N/A
**Referenced by**: [../README.md](../README.md), [../engineering/derived_dockerfile.md](../engineering/derived_dockerfile.md)

> **Purpose**: Document the Playwright browsers and runtime the base image ships.

The [web service standard](../engineering/web_service_testing.md) owns the required journey coverage and verdict.

The base image installs Playwright globally and runs
`playwright install --with-deps chromium firefox webkit`, so the three
browser engines plus their apt-side runtime dependencies are present in the
image.

Browsers live at `/ms-playwright` (`PLAYWRIGHT_BROWSERS_PATH`). Tests that
expect that path automatically pick them up.

The npm packages are installed globally under `/opt/build/node/global`. A
project-local Playwright config or spec that imports `@playwright/test` without a
local `node_modules` tree runs with
`NODE_PATH=/opt/build/node/global/lib/node_modules` so Node resolves the
base-provided package.

The npm package cache stays in the image at `/opt/cache/npm` (`NPM_CONFIG_CACHE`, see [node.md](node.md)).
The install layer's `rm -rf /root/.npm` removes only npm's default per-user directory, which that setting
leaves unused for the cache; it does not prune the cache.

The `hostbootstrap-demo` worked consumer (`demo/`) runs its end-to-end suite with
this Playwright runtime through the standardized test harness. The Harness-scoped plan's common
current-frame Chain brings up the kind cluster, loads the already-built
`hostbootstrap-demo:local` project image into it, and deploys the web chart pod
(the pod's entrypoint is the demo binary, which runs `service run` — the
`Web` variant — to bind the warp/wai webservice on its configured public port, default `:8080`), so the cluster's
NodePort serves before any case runs. The `e2e-tabs` case in the harness's case
matrix does not bring up its own stack; it only starts the same project image as
a one-off container joined to the Docker `kind` network (`--network kind`). That container receives
`BASE_URL=http://<run-scoped control-plane node>:30080`, the web Service's cluster-internal NodePort reached
by node name on that network; `EXPECTED_MESSAGE` for the active variant; `EXPECTED_ACCELERATOR_BACKEND`
only when the harness's daemon probe has reported a serving backend; and `NODE_PATH` set to
`/opt/build/node/global/lib/node_modules` as above. It then runs `playwright test`
from `/workspace/demo/playwright`. Its `playwright.config.ts` declares one project
per engine, so every spec runs on all three browsers the base image installs
(Chromium, Firefox, WebKit) with no extra download at validation time. The config
sets `workers: 1`, serializing those engine projects because the worked demo
intentionally owns one accelerator daemon/worker session and rejects concurrent
Add requests with its single-flight busy response.

This execution reuse is not by itself evidence of exact test isolation. The harness instantiates the
same plan definition under a distinct `Harness projectId runId` scope and owns
`.test_data/<runId>`, but demo cluster/provider/mount/teardown consumers still derive profile and root
terms independently from config rather than from that retained plan; see
[harness workflow](../architecture/harness_workflow.md).

The current `e2e-tabs` spec also opens the Accelerator tab. When the harness has proved a daemon is
connected, it asserts the real worker's `3.75` result, configured backend, 16-hex artifact hash, and
Float32 rounding (`2^24 + 1 = 2^24`). On a lane without a daemon it instead asserts `accelerator daemon
unavailable`, proving there is no web-computed fallback.

The `e2e-tabs` spec is **polymorphic** across the suite's config variants. The
harness exports `EXPECTED_MESSAGE` per variant, and the spec reads that env var
rather than a hardcoded string: in addition to the tabs and `/api/budget`, it
asserts the SPA `#message` element matches whichever message the active deployment
set. So the demo's two variants (`"Hello, world!"` then `"Hello, Universe!"`) run
the same spec against whatever message each deployment carries — still on all three
browsers.

The demo e2e path resolves Playwright from the project image, which carries the
base image's global installation: it does not pull `mcr.microsoft.com/playwright:*`,
does not run `npm install`, and does not use `npx` during validation.

The routed service fixture under `quality/routed-service/playwright` uses the same runtime and carries no
Node project of its own. Its client container starts from the base image with that directory mounted read-only,
`NODE_PATH` set as above, `BASE_URL` naming the service by its network alias on the run's private network, the run
and deployment identities in the environment and `playwright` as the entrypoint, so `test --list --reporter=json`
discovers every case without starting a browser and `test --reporter=json` runs them. Its `playwright.config.ts`
declares the three engine projects and a `request` project that uses the request client and no browser, and pins
`workers: 1`, `retries: 0`, forbid-only and the JSON reporter. Its `routed.ts` is the only way a spec declares a
case: it titles the case with its journey and variant, attaches a run-bound token header to every request the
page, the context or the request client makes, and prints one terminal observation line at teardown. The
Haskell contract in the [web service standard](../engineering/web_service_testing.md) decodes the stock JSON
report and reconciles those observations with the service's own request journal.

A second configuration, `quality/routed-service/playwright/playwright.controls.config.ts`, keeps every pin and the
request project but points the three engine projects at
`quality/routed-service/playwright/controls/mocked-create-note.spec.ts`. That spec answers every browser request with
a fulfilled route, forges the deployment header and passes the same three interface assertions, under the same case
titles, so discovery admits the same cases. It exists so the live proof can show that a browser which never reached the
service is refused, and it is never part of the ordinary run.
