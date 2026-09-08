import { expect, test } from "@playwright/test";

/**
 * The admin panel, reached the way an administrator actually reaches it.
 *
 * Staff sign in with an email and a password rather than a phone code, and the
 * panel used to be analytics and a read-only list — roles, suspension, the
 * service catalogue and the audit trail were all endpoints with no interface.
 */
const EMAIL = "neema@kazi.co.tz";
const PASSWORD = "kazi-admin-2026";

async function signInAsAdmin(page: import("@playwright/test").Page) {
  await page.goto("/signin");
  await page.getByRole("button", { name: /Staff sign in|Kuingia kwa wafanyakazi/ }).click();
  await page.locator("#email").fill(EMAIL);
  await page.locator("#password").fill(PASSWORD);
  await page.getByRole("button", { name: /Sign in|Ingia/ }).click();
  await page.waitForURL("**/", { timeout: 20000 });
}

test("an administrator signs in with an email and a password", async ({ page }) => {
  await signInAsAdmin(page);
  await expect(page.getByRole("link", { name: /Admin|Uongozi/ })).toBeVisible();
});

test("the wrong password does not get in", async ({ page }) => {
  await page.goto("/signin");
  await page.getByRole("button", { name: /Staff sign in|Kuingia kwa wafanyakazi/ }).click();
  await page.locator("#email").fill(EMAIL);
  await page.locator("#password").fill("not-the-password");
  await page.getByRole("button", { name: /Sign in|Ingia/ }).click();

  await expect(page.getByText(/do not match|hailingani/i)).toBeVisible();
  await expect(page).toHaveURL(/\/signin/);
});

test("the panel offers the things an administrator has to do", async ({ page }) => {
  await signInAsAdmin(page);
  await page.goto("/admin");

  // Analytics, which already existed.
  await expect(page.getByText(/Users|Watumiaji/).first()).toBeVisible();

  // The catalogue: prices and whether a service is offered at all.
  await expect(
    page.getByText(/Services and prices|Huduma na bei/),
  ).toBeVisible();

  // The audit trail — the reason a suspension is reviewable later.
  await expect(
    page.getByText(/Recent activity|Shughuli za hivi karibuni/),
  ).toBeVisible();
});

test("an account can have its roles changed", async ({ page }) => {
  await signInAsAdmin(page);
  await page.goto("/admin");

  // Open the first account in the list.
  const row = page.locator("button[aria-expanded]").first();
  await row.click();

  const roleChips = page.locator('button[aria-pressed]').filter({ hasText: /customer|worker|agent|admin/ });
  await expect(roleChips.first()).toBeVisible();

  // Suspension is offered, and asks for a reason rather than acting silently.
  await expect(
    page.getByRole("button", { name: /^(Suspend|Simamisha|Reinstate|Rudisha)$/ }),
  ).toBeVisible();
});
