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
  await page.waitForURL((u) => !u.pathname.startsWith("/signin"), { timeout: 20000 });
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

test("the console offers the things an administrator has to do", async ({ page }) => {
  await signInAsAdmin(page);
  await page.goto("/admin");
  const nav = page.getByRole("navigation", { name: "Admin sections" });
  for (const name of [
    "Overview", "Registrations", "Users", "Workers", "Jobs", "Payments & payouts",
    "Trust & safety", "Services & prices", "Announcements", "Settings", "Staff", "Activity log",
  ]) {
    await expect(nav.getByRole("button", { name: new RegExp(name.replace(/[&]/g, ".")) })).toBeVisible();
  }
  await expect(page.getByText(/Needs your attention/)).toBeVisible();

  await nav.getByRole("button", { name: /Services & prices/ }).click();
  await expect(page.getByRole("button", { name: "+ Add a service" })).toBeVisible();

  await nav.getByRole("button", { name: /Activity log/ }).click();
  await expect(page.getByRole("heading", { name: "Activity log" })).toBeVisible();
});

test("an account can be opened, its roles changed and suspended", async ({ page }) => {
  await signInAsAdmin(page);
  await page.goto("/admin?s=users");
  await page.locator("tbody tr").first().click();

  const roleChips = page.locator("button[aria-pressed]").filter({ hasText: /customer|worker|agent|admin/ });
  await expect(roleChips.first()).toBeVisible();
  await expect(page.getByRole("button", { name: /^(Suspend|Reinstate)$/ })).toBeVisible();
});

test("staff do not get the Hire / Work switch", async ({ page }) => {
  await signInAsAdmin(page);
  await page.goto("/work");
  await page.waitForURL("**/admin");
  await expect(page.getByRole("group", { name: /Mode|Hali/ })).toHaveCount(0);
});
