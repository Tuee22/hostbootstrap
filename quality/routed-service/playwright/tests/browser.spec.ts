import { expect } from "@playwright/test";
import { routedTest } from "../routed";

// The create-note journey on the three browser engines: type a note, save it, see it listed, reload
// and see it again. The page lists a note only after the service stored it and read it back, so the
// visible text is evidence of the deployed route and not of the page alone.
const notes = [
  { variant: "ascii", text: "hello routed world" },
  { variant: "unicode", text: "café ✓ routed" },
];

for (const { variant, text } of notes) {
  routedTest("create-note", variant, async ({ page, routed }) => {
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
