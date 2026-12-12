# Instructions

- Following Playwright test failed.
- Explain why, be concise, respect Playwright best practices.
- Provide a snippet of code with the fix, if possible.

# Test info

- Name: job-picker.spec.ts >> job picker >> every category is on the screen, not behind a dropdown
- Location: e2e/job-picker.spec.ts:31:7

# Error details

```
Error: expect(locator).toBeVisible() failed

Locator: getByRole('button', { name: /Bustani|Gardening/ })
Expected: visible
Timeout: 10000ms
Error: element(s) not found

Call log:
  - Expect "toBeVisible" getByRole('button', { name: /Bustani|Gardening/ }) with timeout 10000ms
  - waiting for getByRole('button', { name: /Bustani|Gardening/ })

```

```yaml
- banner:
  - link "KAZI":
    - /url: /
  - navigation:
    - link "Home":
      - /url: /
    - link "Jobs":
      - /url: /jobs
    - link "Workers":
      - /url: /workers
    - link "Account":
      - /url: /account
  - group "Mode":
    - link "Hire":
      - /url: /
    - link "Work":
      - /url: /work
  - button "Notifications"
  - group "Language / Lugha":
    - button "EN" [pressed]
    - button "SW"
  - button "Toggle theme"
  - link "Account":
    - /url: /account
    - text: FH
- main:
  - heading "This page is closed right now" [level=1]
  - paragraph: Nothing is wrong with your account. Try again shortly.
- alert
```

# Test source

```ts
  1  | import { expect, test } from "@playwright/test";
  2  | import { CUSTOMER_PHONE, either, signIn } from "./helpers";
  3  | 
  4  | /**
  5  |  * Choosing what needs doing.
  6  |  *
  7  |  * The categories were a native `<select>`, which drew the OS chevron and the
  8  |  * OS popup — the one control on the screen the design never reached — and hid
  9  |  * fourteen other categories behind a tap. The price, which is what the choice
  10 |  * turns on, trailed the duration in the dimmest colour on the page.
  11 |  */
  12 | test.describe("job picker", () => {
  13 |   test.beforeEach(async ({ page }) => {
  14 |     await signIn(page, CUSTOMER_PHONE);
  15 |     await page.goto("/jobs/new");
> 16 |     await expect(either(page, ["Bustani", "Gardening"])).toBeVisible();
     |                                                          ^ Error: expect(locator).toBeVisible() failed
  17 |   });
  18 | 
  19 |   test("no step of the flow falls back to a native select", async ({ page }) => {
  20 |     // The review and address steps use a styled select that suppresses the OS
  21 |     // chevron; this step should have none at all.
  22 |     const selects = page.locator("select");
  23 |     for (const el of await selects.all()) {
  24 |       expect(
  25 |         await el.evaluate((n) => getComputedStyle(n).appearance),
  26 |         "a select must not keep the OS control appearance",
  27 |       ).toBe("none");
  28 |     }
  29 |   });
  30 | 
  31 |   test("every category is on the screen, not behind a dropdown", async ({
  32 |     page,
  33 |   }) => {
  34 |     // Inside the page body: the header's language switch is a pressed
  35 |     // button too, and is not a category.
  36 |     const categories = page.locator("main button[aria-pressed]");
  37 |     // Fifteen seeded services; the exact number matters less than "all of
  38 |     // them", so this guards against a collapse back to one visible choice.
  39 |     expect(await categories.count()).toBeGreaterThan(8);
  40 |     await expect(page.locator('main button[aria-pressed="true"]')).toHaveCount(1);
  41 |   });
  42 | 
  43 |   test("picking a category swaps the tasks under it", async ({ page }) => {
  44 |     // The task list arrives with the service catalogue, a moment after the
  45 |     // category pills do; waiting on the list itself rather than on one task
  46 |     // keeps this from racing the fetch.
  47 |     const tasks = page.locator("ul li button");
  48 |     await expect.poll(() => tasks.count()).toBeGreaterThan(0);
  49 | 
  50 |     const gardening = await tasks.first().innerText();
  51 |     await either(page, ["Usafi", "Cleaning"]).click();
  52 | 
  53 |     // Whatever was on top for gardening must be gone, and something else there.
  54 |     await expect.poll(() => tasks.count()).toBeGreaterThan(0);
  55 |     expect(await tasks.first().innerText()).not.toBe(gardening);
  56 |   });
  57 | 
  58 |   test("each task carries a price with real weight", async ({ page }) => {
  59 |     const first = page.locator("ul li button").first();
  60 |     await expect(first).toContainText("TSh");
  61 | 
  62 |     const price = first.locator("span", { hasText: /^TSh/ }).last();
  63 |     const { weight, colour } = await price.evaluate((el) => ({
  64 |       weight: Number(getComputedStyle(el).fontWeight),
  65 |       colour: getComputedStyle(el).color,
  66 |     }));
  67 | 
  68 |     expect(weight, "the price should not be lighter than the task name").toBeGreaterThanOrEqual(700);
  69 | 
  70 |     // And not the dimmest ink on the card, which is where it used to sit.
  71 |     const ink3 = await page.evaluate(() => {
  72 |       const probe = document.createElement("span");
  73 |       probe.className = "text-ink3";
  74 |       document.body.append(probe);
  75 |       const c = getComputedStyle(probe).color;
  76 |       probe.remove();
  77 |       return c;
  78 |     });
  79 |     expect(colour).not.toBe(ink3);
  80 |   });
  81 | });
  82 | 
```