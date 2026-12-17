import { expect } from "@playwright/test";
import { routedTest } from "../routed";

// The API journeys of the deployed demo, driven with Playwright's request client and no browser: the
// refusal of a malformed accelerator add, the budget the row serves, the shell and its bundle, the
// durable marker absent, written and read back, the methods the marker route refuses, and the paths no
// route answers. Each case reports its first response and names each assertion it executes; the
// supervisor closes the run against the service's own journal and never against this process's exit.
//
// ROUTED_ROW and EXPECTED_MESSAGE name the variant under test.

function required(name: string): string {
  const value = process.env[name];
  if (value === undefined || value === "") {
    throw new Error(`${name} is required`);
  }
  return value;
}

const row = required("ROUTED_ROW");
const message = required("EXPECTED_MESSAGE");

routedTest("accelerator-refusal", "invalid-number", async ({ request, routed }) => {
  const refused = await request.get("/api/accelerator/add?requestId=journey&left=abc&right=1");
  routed.saw(refused);
  expect(refused.status()).toBe(400);
  routed.passed("refused-400");
  expect((await refused.json()).backend).toBe("invalid-request");
  routed.passed("backend-invalid-request");
});

routedTest("budget-api", row, async ({ request, routed }) => {
  const served = await request.get("/api/budget");
  routed.saw(served);
  expect(served.status()).toBe(200);
  const budget = await served.json();
  expect(budget.cpu).toBe(6);
  expect(budget.fits).toBe(true);
  routed.passed("budget-ok");
  expect(budget.message).toBe(message);
  routed.passed("message-served");
});

routedTest("bundle-served", "default", async ({ request, routed }) => {
  const shell = await request.get("/");
  routed.saw(shell);
  expect(shell.status()).toBe(200);
  expect(await shell.text()).toContain('<script src="/app.js">');
  routed.passed("shell-served");
  const bundle = await request.get("/app.js");
  expect(bundle.status()).toBe(200);
  expect(bundle.headers()["content-type"]).toContain("javascript");
  expect((await bundle.body()).length).toBeGreaterThan(0);
  routed.passed("bundle-served");
});

routedTest("marker-lifecycle", "default", async ({ request, routed }) => {
  const absent = await request.get("/api/durable/marker");
  routed.saw(absent);
  expect(absent.status()).toBe(404);
  expect(await absent.text()).toBe("not found");
  routed.passed("marker-absent");
  const written = await request.post("/api/durable/marker");
  expect(written.status()).toBe(200);
  routed.passed("marker-written");
  const read = await request.get("/api/durable/marker");
  expect(read.status()).toBe(200);
  expect(await read.text()).toBe("hostbootstrap-destroy-up-v1");
  routed.passed("marker-read");
});

for (const method of ["PUT", "DELETE"]) {
  routedTest("marker-method-refusal", method.toLowerCase(), async ({ request, routed }) => {
    const refused = await request.fetch("/api/durable/marker", { method });
    routed.saw(refused);
    expect(refused.status()).toBe(405);
    expect(refused.headers()["allow"]).toBe("GET, POST");
    expect(await refused.text()).toBe("method not allowed");
    routed.passed("method-refused");
  });
}

// The private accelerator path is served on a listener of its own, so the public port answers it as
// it answers any path no route names.
const unknown = [
  { variant: "not-found", path: "/no-such-page" },
  { variant: "nested-api", path: "/api/budget/extra" },
  { variant: "private-daemon", path: "/api/accelerator/daemon" },
];

for (const { variant, path } of unknown) {
  routedTest("unknown-route", variant, async ({ request, routed }) => {
    const refused = await request.get(path);
    routed.saw(refused);
    expect(refused.status()).toBe(404);
    expect(await refused.text()).toBe("not found");
    routed.passed("route-refused");
  });
}
