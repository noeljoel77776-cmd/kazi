import { expect, test } from "@playwright/test";
import { CUSTOMER_PHONE, either, signIn } from "./helpers";

/**
 * The controls above the worker list.
 *
 * Sort used to live inside the Filters panel, which made the current order
 * invisible until you opened it — and it counted toward the Filters badge, so
 * the badge claimed a hidden filter that was really the default ordering.
 */
test.describe("worker filters", () => {
  test.beforeEach(async ({ page }) => {
    await signIn(page, CUSTOMER_PHONE);
    await page.goto("/workers");
    await expect(either(page, ["Vichujio", "Filters"])).toBeVisible();
  });

  test("the current sort order is on the screen, not behind a panel", async ({
    page,
  }) => {
    const sort = either(page, ["Karibu zaidi", "Nearest"]);
    await expect(sort).toBeVisible();

    await sort.click();
    await either(page, ["Bei nafuu", "Lowest price"]).click();

    // The control now reports the order it is in.
    await expect(either(page, ["Bei nafuu", "Lowest price"])).toBeVisible();
    await expect(either(page, ["Karibu zaidi", "Nearest"])).toHaveCount(0);
  });

  test("the Filters badge counts filters, not the default ordering", async ({
    page,
  }) => {
    const filters = either(page, ["Vichujio", "Filters"]);

    // Changing the order must not make the badge claim a filter.
    await either(page, ["Karibu zaidi", "Nearest"]).click();
    await either(page, ["Nyota nyingi", "Top rated"]).click();
    await expect(filters.locator("span")).toHaveCount(0);

    // A real filter does.
    await filters.click();
    await either(page, ["Waliothibitishwa tu", "Verified workers only"]).click();
    await expect(filters.locator("span")).toHaveText("1");
  });

  test("filter chips show which one is selected", async ({ page }) => {
    await either(page, ["Vichujio", "Filters"]).click();

    // Scoped to the panel: the list/map tabs also report `aria-pressed`, and
    // they are underline tabs with no background by design.
    const panel = page.getByRole("dialog");
    await expect(panel).toBeVisible();
    await expect(panel.locator("[aria-pressed]").first()).toBeVisible();

    // Guards the cascade bug: an unlayered `button` reset once stripped the
    // background off every chip, leaving bare text with no selected state.
    const selected = panel.locator('[aria-pressed="true"]').first();
    const background = await selected.evaluate(
      (el) => getComputedStyle(el).backgroundColor,
    );
    expect(background).not.toBe("rgba(0, 0, 0, 0)");
  });

  test("the list and map views switch", async ({ page }) => {
    const map = either(page, ["Ramani", "Map"]);
    await map.click();
    await expect(page.locator(".leaflet-container")).toBeVisible();

    await either(page, ["Orodha", "List"]).click();
    await expect(page.locator(".leaflet-container")).toHaveCount(0);
  });
});
