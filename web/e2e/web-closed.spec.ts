import { expect, test } from "@playwright/test";
import { API, CUSTOMER_PHONE } from "./helpers";

async function adminToken(request: import("@playwright/test").APIRequestContext) {
  const res = await request.post(`${API}/auth/password`, {
    data: { email: "neema@kazi.co.tz", password: "kazi-admin-2026" },
  });
  return (await res.json()).access_token as string;
}

async function setWeb(request: import("@playwright/test").APIRequestContext, on: boolean) {
  const token = await adminToken(request);
  const res = await request.put(`${API}/admin/features`, {
    headers: { authorization: `Bearer ${token}` },
    data: { features: { "web.enabled": on } },
  });
  expect(res.ok(), await res.text()).toBeTruthy();
}

/**
 * Switching the website off signs customers out and leaves only the home
 * page — no sign-in, no browsing, no posting. Staff can still get in.
 */
test("closing the website signs people out and hides every way in", async ({ page, request }) => {
  // Signed in once, by hand: the shared helper re-plants the tokens on every
  // page load, which would sign the customer straight back in after the site
  // signs them out.
  const start = await (await request.post(`${API}/auth/phone/start`, { data: { phone: CUSTOMER_PHONE } })).json();
  const pair = await (
    await request.post(`${API}/auth/phone/verify`, { data: { phone: CUSTOMER_PHONE, code: start.dev_code } })
  ).json();
  await page.goto("/");
  await page.evaluate(
    ([a, r]) => {
      localStorage.setItem("kazi.access", a);
      localStorage.setItem("kazi.refresh", r);
    },
    [pair.access_token, pair.refresh_token],
  );
  // The account page: open whatever the per-page switches say.
  await page.goto("/account");
  await expect(page).toHaveURL(/\/account/);
  await expect(page.getByText("+255712345678").first()).toBeVisible();

  try {
    await setWeb(request, false);
    // The open tab notices within its next check (≤ 20 s) — or at once on focus.
    await page.evaluate(() => document.dispatchEvent(new Event("visibilitychange"))).catch(() => {});
    await expect(page).toHaveURL(/\/$/, { timeout: 25_000 });
    await expect(page.getByText(/KAZI is closed on the web right now/).first()).toBeVisible();
    expect(await page.evaluate(() => localStorage.getItem("kazi.access"))).toBeNull();

    // No way in anywhere on the page.
    await expect(page.locator('a[href^="/signin"]')).toHaveCount(0);
    await expect(page.locator('a[href^="/jobs"], a[href^="/workers"]')).toHaveCount(0);
    await expect(page.getByRole("button", { name: /Get a fair price|Pata bei/ })).toHaveCount(0);

    // Typing an address does not get round it.
    await page.goto("/workers");
    await expect(page).toHaveURL(/\/$/);

    // Staff still can, by typing the sign-in address.
    await page.goto("/signin");
    await expect(page.getByRole("heading", { name: /Staff sign in/ })).toBeVisible();
    await expect(page.getByText(/Your phone number/)).toHaveCount(0);

    // Signed in as staff, only the console is reachable.
    await page.fill("#email", "neema@kazi.co.tz");
    await page.fill("#password", "kazi-admin-2026");
    await page.keyboard.press("Enter");
    await expect(page).toHaveURL(/\/admin/, { timeout: 15_000 });
    for (const path of ["/jobs", "/workers", "/jobs/new", "/"]) {
      await page.goto(path);
      await expect(page).toHaveURL(/\/admin/, { timeout: 10_000 });
    }

    // The home page offers the app instead of a way in.
    await page.evaluate(() => localStorage.clear());
    await page.goto("/");
    await expect(page.getByRole("link", { name: /App Store/ }).first()).toBeVisible();
    await expect(page.getByRole("link", { name: /Google Play/ }).first()).toBeVisible();
    await expect(page.getByRole("link", { name: /^(Get the app|Pata programu)$/ })).toBeVisible();
  } finally {
    await setWeb(request, true);
  }
});
