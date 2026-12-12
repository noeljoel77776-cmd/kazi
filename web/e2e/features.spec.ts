import { expect, test } from "@playwright/test";
import { API, CUSTOMER_PHONE, signIn } from "./helpers";

/**
 * Turning parts of KAZI off, and the property that makes it safe to do.
 *
 * The switch that disables the website is the one that could strand the person
 * who has to re-enable it, so staff always pass the gate.
 */
const ADMIN = { email: "neema@kazi.co.tz", password: "kazi-admin-2026" };

async function setFeature(page: import("@playwright/test").Page, key: string, on: boolean) {
  const auth = await page.request.post(`${API}/auth/password`, { data: ADMIN });
  const { access_token } = await auth.json();
  const res = await page.request.put(`${API}/admin/features`, {
    headers: { authorization: `Bearer ${access_token}` },
    data: { features: { [key]: on } },
  });
  expect(res.ok()).toBeTruthy();
}

test.afterEach(async ({ page }) => {
  // Never leave the site switched off for the next spec, or for a human.
  await setFeature(page, "web.enabled", true);
  await setFeature(page, "web.workers", true);
});

test("a visitor sees a closed notice when the web is switched off", async ({ page }) => {
  // Signed-in customers being signed out is covered in web-closed.spec.
  await setFeature(page, "web.enabled", false);
  await page.goto("/");

  await expect(page.getByText(/closed on the web|imefungwa kwenye tovuti/i).first()).toBeVisible();
  // And is pointed somewhere that still works, rather than left guessing.
  await expect(page.getByRole("link", { name: /App Store/ }).first()).toBeVisible();
});

test("staff keep working when the web is switched off", async ({ page }) => {
  await setFeature(page, "web.enabled", false);

  // With the web off the sign-in page is the staff form and nothing else.
  await page.goto("/signin");
  await expect(page.getByRole("heading", { name: /Staff sign in/ })).toBeVisible();
  await page.locator("#email").fill(ADMIN.email);
  await page.locator("#password").fill(ADMIN.password);
  await page.getByRole("button", { name: /Sign in|Ingia/ }).click();
  // Staff land in their console — the only part of the site open to them.
  await page.waitForURL("**/admin**", { timeout: 20000 });

  // The whole point: the switch stays reachable.
  await page.goto("/admin?s=settings");
  await expect(page.getByText(/What is switched on|Kilichowashwa/)).toBeVisible();
  await expect(page.getByText(/closed on the web/i)).toHaveCount(0);
});

test("a single page can be closed without the rest", async ({ page }) => {
  await setFeature(page, "web.workers", false);
  await signIn(page, CUSTOMER_PHONE);

  await page.goto("/workers");
  await expect(page.getByText(/page is closed|ukurasa huu umefungwa/i)).toBeVisible();

  // Everything else is untouched.
  await page.goto("/");
  await expect(page.getByText(/page is closed|closed on the web/i)).toHaveCount(0);
});
