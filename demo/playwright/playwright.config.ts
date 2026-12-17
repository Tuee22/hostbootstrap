import { defineConfig, devices } from "@playwright/test";

// The e2e target is the chart's web Service, published at the Kind node's NodePort 30080. The test
// harness runs this project from a client container joined to the `kind` network and sets BASE_URL
// (the node's `http://<node>:30080`), ROUTED_RUN (the run the service's own journal is read against),
// EXPECTED_MESSAGE and ROUTED_ROW (the variant's served message and id), and, only on a lane with an
// accelerator daemon, EXPECTED_ACCELERATOR_BACKEND.
//
// Everything a run must not vary is pinned here. The supervisor reads back only forbidOnly, which
// echoes into the listing, so a change that turns it off is refused before any case starts; the
// offline suite holds the other lines whole and compares them with the recorded listings. One worker
// and no retries keep a case's requests together in the service's journal, serialize the engines
// against the demo's single accelerator session, and make a retry impossible to hide. The report goes
// to standard output as JSON; the artifacts go under /tmp.
//
// The three browser projects run browser.spec.ts on the engines the base image installs
// (`playwright install --with-deps chromium firefox webkit`), so the base image is the source of the
// browsers and this needs no extra download at validation time. The request project runs
// request.spec.ts with Playwright's request client and no browser.
export default defineConfig({
  testDir: "tests",
  forbidOnly: true,
  retries: 0,
  workers: 1,
  fullyParallel: false,
  outputDir: "/tmp/routed-output",
  reporter: [["json"]],
  use: {
    baseURL: process.env.BASE_URL,
  },
  projects: [
    { name: "chromium", testMatch: "browser.spec.ts", use: { ...devices["Desktop Chrome"] } },
    { name: "firefox", testMatch: "browser.spec.ts", use: { ...devices["Desktop Firefox"] } },
    { name: "webkit", testMatch: "browser.spec.ts", use: { ...devices["Desktop Safari"] } },
    { name: "request", testMatch: "request.spec.ts" },
  ],
});
