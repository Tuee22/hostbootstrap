import { expect } from "@playwright/test";
import { routedTest } from "../routed";

// The API journeys, driven with Playwright's request client and no browser: a note read back equal to
// what was created, an invalid note refused with 422, and two requests no route answers, both 404.
routedTest("readback-note", "default", async ({ request, routed }) => {
  const created = await request.post("/api/notes", { data: { text: "readback routed note" } });
  routed.saw(created);
  expect(created.status()).toBe(201);
  const { id } = await created.json();
  routed.passed("created");

  const read = await request.get(`/api/notes/${id}`);
  expect(read.status()).toBe(200);
  expect((await read.json()).text).toBe("readback routed note");
  routed.passed("read-back-equal");
});

routedTest("refuse-invalid", "empty-note", async ({ request, routed }) => {
  const refused = await request.post("/api/notes", { data: { text: "" } });
  routed.saw(refused);
  expect(refused.status()).toBe(422);
  routed.passed("refused-invalid");
});

routedTest("refuse-closed", "closed-neighbour", async ({ request, routed }) => {
  const replaced = await request.put("/api/notes", { data: { text: "no route" } });
  routed.saw(replaced);
  expect(replaced.status()).toBe(404);
  expect((await request.get("/nope")).status()).toBe(404);
  routed.passed("refused-closed");
});
