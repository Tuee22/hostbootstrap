import { defineConfig } from "@playwright/test";
import base from "./playwright.config";

// The control configuration: every pin, project and the request project of playwright.config.ts, but the
// three browser projects run controls/mocked-create-note.spec.ts instead of tests/browser.spec.ts. The case
// titles are unchanged, so discovery admits the same nine cases; only what answers the browser differs.
export default defineConfig({
  ...base,
  projects: (base.projects ?? []).map((project) =>
    project.name === "request" ? project : { ...project, testDir: "controls", testMatch: "mocked-create-note.spec.ts" },
  ),
});
