# Web service acceptance

**Status**: Authoritative source
**Supersedes**: N/A
**Referenced by**: [engineering index](../README.md)

> **Purpose**: Define routed Playwright coverage and the evidence required from every project with a web service.

## TL;DR

Every deployed web service has an executable journey inventory. UI contracts require browser observations.
HTTP-only services use the Playwright request client. The three browser engines exercise the supported UI.

## Current Status

The [service runtime](../../DEVELOPMENT_PLAN/phase-22-service-runtime.md) owns the reusable proof with a
small routed service. Its coverage contract exists. `HostBootstrap.Service.Routed` admits a plan only when the
[service-owned inventory](../../quality/routed-service/inventory.json) agrees with Playwright's discovery and with
the routes the service reports serving, and when every surface it covers has a journey of its own kind that
declares a request on the surface's route, all before any browser starts. It closes a run into one receipt per case
only when the runner's report and the service's own request journal agree, so a missing engine result, a skipped
case or a pass the service never journaled refuses closure. `HostBootstrap.Service.Routed.Wire` decodes the stock
JSON reporter output and the journal. The fixture service and its Playwright project sit beside the inventory, and
`cabal test --offline routed-service-controls --test-show-details=direct` from `quality/routed-service/`
qualifies the uncovered-route and dropped-engine decisions with compiled mutations.

The contract refuses mistakes and local mocks. The case token and the user agent that tie a request to a case are
set by the client, so it does not refuse a spec that mocks the page and then makes real requests carrying the right
token and agent from outside the page; the fixture's specs are scanned for interception, and review holds the rest.

The opt-in live lane is built. Asked for with
`HOSTBOOTSTRAP_ROUTED_SERVICE_LIVE=1 cabal test --offline routed-service-live --test-show-details=direct` from
`quality/routed-service/`, it deploys that fixture on a Linux host with a Docker daemon. It builds the
service image from the published base image, runs it on a private network that publishes no port, reaches it only as
`routed-service:8080` from Chromium, Firefox, WebKit and request-client containers, reads the service's journal and
stored notes back through a separate read-only container and requires nine receipts, one per required case. It must
also refuse a run whose Firefox results are withheld and a run whose browsers answer every request themselves, and
find that no container, network, volume or image labelled for the run remains. Without the variable it reports that
it was not requested and passes. The outputs the core suite decodes are a recording of that deployed topology: the
stock reporter's list and run output from Playwright 1.65.2, the version the published base image carried when they were recorded, over
Chromium, Firefox, WebKit and the request client, and the fixture service's own journal, stored notes and route list. A
reporter of another shape is refused as undecodable, naming the JSON path.

The [worked demo](../../DEVELOPMENT_PLAN/phase-24-worked-demo.md) owns its concrete matrix. Its launcher closes
`e2e-tabs` only through per-engine, per-variant receipts reconciled against the service's own request journal; a
successful Playwright process exit is necessary and never sufficient.

## Validation

Every web service registers its externally observable HTTP, UI and supported realtime behavior, the actors who
can use it, and the project phases that introduce it. Map those contracts to Playwright journeys. The gate
checks coverage in both directions: every promised journey has an executable case and every required case ran
against the built service at its declared route. Services with no browser UI still use Playwright's request
client against their actual HTTP interface. For a UI contract, drive a browser and assert what the user sees. A
project without a web service declares an empty service inventory and validates that against its
component/deployment model.

| Surface, where offered | Required examples |
| --- | --- |
| Navigation and main work | Start from the supported entry URL, navigate by a user-visible control, perform the principal workflow, assert the result, and revisit or reload to check intended persistence. |
| Authentication and authorization | Use real login, logout and expiry paths. Exercise role boundaries, denied operations, user isolation and a second independent browser context. |
| Forms, APIs and state changes | Exercise valid and invalid input, domain errors, stored effects and their readback. Include retries, duplicate requests and recovery when the service promises them. |
| Realtime, failure and lifecycle | Drive the actual connection, observe updates and reconnection, verify degraded or unavailable dependencies and cleanup. Exercise browser-visible handling of server failures. |
| Browser and deployment matrix | Run applicable UI journeys on Chromium, Firefox and WebKit. Enumerate any additional supported device, configuration or service variants and state what behavior differs. Bind engine, project, case and deployment identities in the result. [Playwright projects](https://playwright.dev/docs/test-projects) |

Use stable role/label locators or explicitly owned test IDs, observable readiness and bounded condition-based
waits. Isolate test data, sessions, ports and resources per run. Diagnose using bounded redacted traces in
private output. Live acceptance uses the deployed production path and real dependencies for the asserted
behavior. A local intercepted response can prove a UI reaction in a separately labeled component test.
Port-forwarding past the ingress, mocked login, screenshots alone or an HTTP 200 without the required state
cannot close a routed journey. Refuse unexpected skip, `only`, missing browser, zero collection and unreported
outcomes. A retry is diagnostic until the affected behavior passes the required clean confirmation.
