import { expect, test } from "@playwright/test";
import { contrastRatio, setTheme } from "./helpers";

/**
 * Guards the cascade.
 *
 * `globals.css` resets `a` and `button`. Written unlayered those resets outrank
 * every Tailwind utility, because unlayered declarations beat all cascade
 * layers and Tailwind emits utilities inside `@layer utilities`. That silently
 * broke `bg-*`, `border-*` and `text-*` on every link and button in the app:
 * filter chips rendered as bare text with no selected state, and muted footer
 * links came out brand green. Nothing failed loudly — it only looked wrong.
 */
test.describe("cascade layers", () => {
  test("utilities beat the base reset on a button", async ({ page }) => {
    await page.goto("/");

    const probe = await page.evaluate(() => {
      const el = document.createElement("button");
      el.className = "bg-brand border border-line text-ink";
      document.body.append(el);
      const cs = getComputedStyle(el);
      const out = {
        background: cs.backgroundColor,
        borderWidth: cs.borderTopWidth,
        color: cs.color,
        brand: getComputedStyle(document.documentElement)
          .getPropertyValue("--brand")
          .trim(),
      };
      el.remove();
      return out;
    });

    expect(
      probe.background,
      "an unlayered `button { background: none }` would win here",
    ).not.toBe("rgba(0, 0, 0, 0)");
    expect(
      probe.borderWidth,
      "an unlayered `button { border: 0 }` would win here",
    ).toBe("1px");
    expect(probe.color).not.toBe("rgba(0, 0, 0, 0)");
  });

  test("utilities beat the base reset on a link", async ({ page }) => {
    await page.goto("/");

    const { color, ink } = await page.evaluate(() => {
      const el = document.createElement("a");
      el.className = "text-ink";
      el.textContent = "probe";
      document.body.append(el);
      const color = getComputedStyle(el).color;
      el.remove();
      return {
        color,
        ink: getComputedStyle(document.documentElement)
          .getPropertyValue("--ink")
          .trim(),
      };
    });

    // `--ink` as rgb(): an unlayered `a { color: var(--brand) }` would show
    // brand green here instead.
    const expected = await page.evaluate((hex) => {
      const el = document.createElement("span");
      el.style.color = hex as string;
      document.body.append(el);
      const rgb = getComputedStyle(el).color;
      el.remove();
      return rgb;
    }, ink);

    expect(color).toBe(expected);
  });
});

/**
 * The inverse call to action sits on brand green. Coloured with `text-brand` it
 * resolved to a pale green in dark mode — 2.9:1 against white, below the 4.5:1
 * needed for its 15px label — so it uses theme-independent `on-brand` tokens.
 */
test.describe("inverse call to action", () => {
  for (const theme of ["light", "dark"] as const) {
    test(`is legible in ${theme} mode`, async ({ page }) => {
      await page.goto("/");
      await setTheme(page, theme);

      const cta = page.locator("a.bg-on-brand").first();
      await expect(cta).toBeVisible();

      const { color, background, radius } = await cta.evaluate((el) => {
        const cs = getComputedStyle(el);
        return {
          color: cs.color,
          background: cs.backgroundColor,
          radius: parseFloat(cs.borderTopLeftRadius),
        };
      });

      const ratio = await contrastRatio(page, color, background);
      expect(ratio, `label contrast in ${theme} mode`).toBeGreaterThanOrEqual(4.5);

      // A pill, matching its twin in the landing footer.
      expect(radius).toBeGreaterThan(20);
    });
  }
});
