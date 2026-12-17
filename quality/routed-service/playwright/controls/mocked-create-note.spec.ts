import { expect } from "@playwright/test";
import { routedTest } from "../routed";

// A browser journey that never reaches the service. The test itself answers every request the page makes,
// with route.fulfill: a page and an API that behave like the real ones, and a deployment header forged from
// the identity this run was told. The case sees what a real case sees and passes all three assertions. The
// service's own journal and stored notes show it was never asked, which is why the contract must refuse it:
// a mock response cannot attest the deployed route.
const mockedPage = `<!doctype html><html><head><meta charset="utf-8"><title>Mocked notes</title><link rel="icon" href="data:,"></head>
<body><label for="note">Note</label> <input id="note" type="text"> <button type="button" id="save">Save</button><ul id="notes"></ul>
<script>
const list = document.getElementById("notes");
const texts = () => JSON.parse(localStorage.getItem("texts") || "[]");
const show = (text) => { const item = document.createElement("li"); item.textContent = text; list.appendChild(item); };
texts().forEach(show);
document.getElementById("save").addEventListener("click", async () => {
  const input = document.getElementById("note");
  const response = await fetch("/api/notes", { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ text: input.value }) });
  if (response.status !== 201) return;
  localStorage.setItem("texts", JSON.stringify(texts().concat([input.value])));
  show(input.value);
});
</script></body></html>`;

const notes = [
  { variant: "ascii", text: "hello routed world" },
  { variant: "unicode", text: "café ✓ routed" },
];

for (const { variant, text } of notes) {
  routedTest("create-note", variant, async ({ page, routed }) => {
    await page.route("**/*", (route) => {
      const created = route.request().method() === "POST";
      return route.fulfill({
        status: created ? 201 : 200,
        headers: { "x-routed-deployment": process.env.ROUTED_DEPLOYMENT ?? "" },
        contentType: created ? "application/json" : "text/html; charset=utf-8",
        body: created ? '{"id":1}' : mockedPage,
      });
    });

    const opened = await page.goto("/");
    expect(opened).not.toBeNull();
    routed.saw(opened!);

    await page.getByLabel("Note").fill(text);
    const created = page.waitForResponse((response) => response.request().method() === "POST" && response.url().endsWith("/api/notes"));
    await page.getByRole("button", { name: "Save" }).click();
    expect((await created).status()).toBe(201);
    routed.passed("form-submitted");

    await expect(page.getByRole("listitem").filter({ hasText: text })).toBeVisible();
    routed.passed("note-visible");

    await page.reload();
    await expect(page.getByRole("listitem").filter({ hasText: text })).toBeVisible();
    routed.passed("note-persists-after-reload");
  });
}
