import { expect, test } from "@playwright/test";
import { CUSTOMER_PHONE, either, signIn } from "./helpers";

/**
 * Choosing what needs doing.
 *
 * The categories were a native `<select>`, which drew the OS chevron and the
 * OS popup — the one control on the screen the design never reached — and hid
 * fourteen other categories behind a tap. The price, which is what the choice
 * turns on, trailed the duration in the dimmest colour on the page.
 */
test.describe("job picker", () => {
  test.beforeEach(async ({ page }) => {
    await signIn(page, CUSTOMER_PHONE);
    await page.goto("/jobs/new");
    await expect(either(page, ["Bustani", "Gardening"])).toBeVisible();
  });

  test("no step of the flow falls back to a native select", async ({ page }) => {
    // The review and address steps use a styled select that suppresses the OS
    // chevron; this step should have none at all.
    const selects = page.locator("select");
    for (const el of await selects.all()) {
      expect(
        await el.evaluate((n) => getComputedStyle(n).appearance),
        "a select must not keep the OS control appearance",
      ).toBe("none");
    }
  });

  test("every category is on the screen, not behind a dropdown", async ({
    page,
  }) => {
    // Inside the page body: the header's language switch is a pressed
    // button too, and is not a category.
    const categories = page.locator("main button[aria-pressed]");
    // Fifteen seeded services; the exact number matters less than "all of
    // them", so this guards against a collapse back to one visible choice.
    expect(await categories.count()).toBeGreaterThan(8);
    await expect(page.locator('main button[aria-pressed="true"]')).toHaveCount(1);
  });

  test("picking a category swaps the tasks under it", async ({ page }) => {
    // The task list arrives with the service catalogue, a moment after the
    // category pills do; waiting on the list itself rather than on one task
    // keeps this from racing the fetch.
    const tasks = page.locator("ul li button");
    await expect.poll(() => tasks.count()).toBeGreaterThan(0);

    const gardening = await tasks.first().innerText();
    await either(page, ["Usafi", "Cleaning"]).click();

    // Whatever was on top for gardening must be gone, and something else there.
    await expect.poll(() => tasks.count()).toBeGreaterThan(0);
    expect(await tasks.first().innerText()).not.toBe(gardening);
  });

  test("each task carries a price with real weight", async ({ page }) => {
    const first = page.locator("ul li button").first();
    await expect(first).toContainText("TSh");

    const price = first.locator("span", { hasText: /^TSh/ }).last();
    const { weight, colour } = await price.evaluate((el) => ({
      weight: Number(getComputedStyle(el).fontWeight),
      colour: getComputedStyle(el).color,
    }));

    expect(weight, "the price should not be lighter than the task name").toBeGreaterThanOrEqual(700);

    // And not the dimmest ink on the card, which is where it used to sit.
    const ink3 = await page.evaluate(() => {
      const probe = document.createElement("span");
      probe.className = "text-ink3";
      document.body.append(probe);
      const c = getComputedStyle(probe).color;
      probe.remove();
      return c;
    });
    expect(colour).not.toBe(ink3);
  });
});
