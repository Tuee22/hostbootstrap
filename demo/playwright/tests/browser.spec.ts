import { expect, type Page } from "@playwright/test";
import { routedTest, type Routed } from "../routed";

// The browser journeys of the deployed demo, one case per journey and variant on each engine the base
// image installs. Every case opens the page, reports the first response so the service's deployment is
// on record, and names each assertion it executes. The supervisor closes the run against the service's
// own journal and never against this process's exit.
//
// ROUTED_ROW and EXPECTED_MESSAGE name the variant under test; EXPECTED_ACCELERATOR_BACKEND is set
// only on a lane that has an accelerator daemon, and selects which Accelerator journey is registered.

function required(name: string): string {
  const value = process.env[name];
  if (value === undefined || value === "") {
    throw new Error(`${name} is required`);
  }
  return value;
}

const row = required("ROUTED_ROW");
const message = required("EXPECTED_MESSAGE");
const backend = process.env.EXPECTED_ACCELERATOR_BACKEND ?? "";

async function navigateToDemo(page: Page) {
  try {
    return await page.goto("/");
  } catch (error: unknown) {
    if (!(error instanceof Error) || !error.message.includes("net::ERR_NETWORK_CHANGED")) {
      throw error;
    }
    // Docker network creation/removal elsewhere on a shared host can make
    // Chromium reject one in-flight navigation even though this exact service
    // remains Ready. Retry only that explicit transient, once.
    return await page.goto("/");
  }
}

async function openDemo(page: Page, routed: Routed): Promise<void> {
  const opened = await navigateToDemo(page);
  expect(opened).not.toBeNull();
  routed.saw(opened!);
}

routedTest("overview-content", row, async ({ page, routed }) => {
  await openDemo(page, routed);
  await expect(page.getByRole("heading", { name: "hostbootstrap-demo" })).toBeVisible();
  routed.passed("heading-visible");
  await expect(page.locator("#message")).toHaveText(message);
  routed.passed("message-rendered");
  await expect(page.locator("#overview")).toHaveText("budget 6 cpu / 10 GiB / 80 GiB");
  routed.passed("budget-line");
});

routedTest("budget-content", "default", async ({ page, routed }) => {
  await openDemo(page, routed);
  await page.getByRole("button", { name: "Budget" }).click();
  await expect(page.locator("#fits")).toHaveText("fits: true");
  routed.passed("fits-true");
});

routedTest("status-content", "default", async ({ page, routed }) => {
  await openDemo(page, routed);
  await page.getByRole("button", { name: "Status" }).click();
  await expect(page.locator("#status")).toHaveText("pods 2 x (cpu 1, mem 2)");
  routed.passed("pods-line");
});

routedTest("tabs-navigation", "default", async ({ page, routed }) => {
  await openDemo(page, routed);
  for (const tab of ["Overview", "Budget", "Status", "Accelerator"]) {
    await expect(page.getByRole("button", { name: tab })).toBeVisible();
  }
  routed.passed("four-tabs");
  await expect(page.getByRole("heading", { name: "hostbootstrap-demo" })).toBeVisible();
  routed.passed("heading-visible");
});

// The accelerator add on a lane with a daemon: the result must come from the real JIT-built worker, so
// the exact Float sum, the daemon's backend identity and a non-empty artifact hash are asserted, and a
// fake in-process fallback cannot pass.
if (backend !== "") {
  routedTest("accelerator-add", backend, async ({ page, routed }) => {
    await openDemo(page, routed);
    await page.getByRole("button", { name: "Accelerator" }).click();
    await page.locator("#add-left").fill("1.5");
    await page.locator("#add-right").fill("2.25");
    await page.locator("#add-button").click();
    await expect(page.locator("#add-result")).toHaveText("3.75");
    routed.passed("sum-shown");
    await expect(page.locator("#add-backend")).toHaveText(backend);
    routed.passed("backend-shown");
    await expect(page.locator("#add-artifact")).toHaveText(/^[0-9a-f]{16}$/);
    routed.passed("artifact-shown");
    // The whole API/worker chain is Float32: 2^24 + 1 rounds back to 2^24 (16777216, NOT 16777217).
    // The SPA renders the Float result with PureScript `show`, so a whole result displays as "16777216.0".
    await page.locator("#add-left").fill("16777216");
    await page.locator("#add-right").fill("1");
    await page.locator("#add-button").click();
    await expect(page.locator("#add-result")).toHaveText("16777216.0");
    routed.passed("float32-rounding");
  });
} else {
  // No daemon lane: the web service must NOT compute in process, it reports the no-fallback state.
  routedTest("accelerator-unavailable", "no-lane", async ({ page, routed }) => {
    await openDemo(page, routed);
    await page.getByRole("button", { name: "Accelerator" }).click();
    await page.locator("#add-button").click();
    await expect(page.locator("#add-error")).toHaveText("accelerator daemon unavailable");
    routed.passed("error-shown");
    await expect(page.locator("#add-backend")).toHaveText("unavailable");
    routed.passed("backend-unavailable");
  });
}
