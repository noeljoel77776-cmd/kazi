import { expect, test } from "@playwright/test";
import { API, CUSTOMER_PHONE, signIn } from "./helpers";

/**
 * History is the whole record: the server searches and pages it, and the list
 * loads more as it scrolls. It used to stop at the newest hundred jobs.
 */
test("history pages through every finished job and searches on the server", async ({ page }) => {
  const token = await signIn(page, CUSTOMER_PHONE);
  const summary = await (
    await page.request.get(`${API}/jobs/history?limit=1`, { headers: { authorization: `Bearer ${token}` } })
  ).json();
  test.skip(summary.total <= 20, "needs more than one page of history in the dev data");

  await page.goto("/jobs");
  await page.getByRole("button", { name: /^(History|Zilizopita)$/ }).click();

  // The chip counts the whole history, not the loaded page.
  await expect(page.getByRole("button", { name: new RegExp(`^(All|Zote) ${summary.counts.all}$`) })).toBeVisible();
  const cards = page.locator('a[href^="/jobs/"]:not([href="/jobs/new"])');
  await expect(cards).toHaveCount(20);

  // Scrolling to the foot fetches the next page.
  const next = page.waitForResponse((r) => r.url().includes("/jobs/history") && r.url().includes("offset=20"));
  await page.mouse.wheel(0, 20000);
  await next;
  await expect.poll(() => cards.count()).toBeGreaterThan(20);

  // Search reaches jobs that were never loaded: the oldest one.
  const oldest = (
    await (
      await page.request.get(`${API}/jobs/history?sort=oldest&limit=1`, {
        headers: { authorization: `Bearer ${token}` },
      })
    ).json()
  ).items[0];
  await page.getByLabel(/Search history|Tafuta historia/).fill(oldest.reference);
  await expect(cards).toHaveCount(1);
  await expect(cards.first()).toHaveAttribute("href", `/jobs/${oldest.id}`);
});
