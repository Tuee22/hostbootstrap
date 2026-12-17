import { defineConfig, devices } from "@playwright/test";

// The routed service project's client configuration. Everything a run must not vary is pinned here and
// read back by the contract from discovery: forbidOnly echoes into the listing, so a change that turns
// it off is refused before any case starts. One worker and no retries keep a case's requests together
// in the service's journal and make a retry impossible to hide. The report goes to standard output as
// JSON; the artifacts go under /tmp because the project is mounted read-only.
//
// BASE_URL is the service's own authority, http://routed-service:8080 on the run network. The three
// browser projects run browser.spec.ts on the engines the base image installs, and the request project
// runs request.spec.ts with Playwright's request client and no browser.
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
