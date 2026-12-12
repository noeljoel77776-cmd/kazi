# Instructions

- Following Playwright test failed.
- Explain why, be concise, respect Playwright best practices.
- Provide a snippet of code with the fix, if possible.

# Test info

- Name: web-closed.spec.ts >> closing the website signs people out and hides every way in
- Location: e2e/web-closed.spec.ts:24:5

# Error details

```
Error: expect(locator).toBeVisible() failed

Locator: getByText('+255712345678').first()
Expected: visible
Timeout: 10000ms
Error: element(s) not found

Call log:
  - Expect "toBeVisible" getByText('+255712345678').first() with timeout 10000ms
  - waiting for getByText('+255712345678').first()

```

```yaml
- alert
- complementary:
  - link "KAZI":
    - /url: /
  - heading "Find someone. Get it done." [level=2]
  - paragraph: Verified workers for household and manual jobs across Dar es Salaam. Clear prices. Safe payment.
  - list:
    - listitem: Workers checked by real people
    - listitem: A fair price before you book
    - listitem: Pay only when the job is done
  - paragraph: Help in English and Swahili · msaada@kazi.co.tz
- group "Language / Lugha":
  - button "EN" [pressed]
  - button "SW"
- link "Back to site":
  - /url: /
- heading "Your phone number" [level=1]
- paragraph: We send a verification code by SMS. No charge.
- text: Phone number +255
- textbox "Phone number":
  - /placeholder: 712 345 678
- paragraph: "Example: 712 345 678"
- text: Your name (new accounts)
- textbox "Your name (new accounts)":
  - /placeholder: Fatma Hamad
- button "Send me the code" [disabled]
- button "Staff sign in"
- paragraph: By continuing you accept the KAZI Terms and Privacy Policy.
```

# Test source

```ts
  1  | import { expect, test } from "@playwright/test";
  2  | import { API, CUSTOMER_PHONE } from "./helpers";
  3  | 
  4  | async function adminToken(request: import("@playwright/test").APIRequestContext) {
  5  |   const res = await request.post(`${API}/auth/password`, {
  6  |     data: { email: "neema@kazi.co.tz", password: "kazi-admin-2026" },
  7  |   });
  8  |   return (await res.json()).access_token as string;
  9  | }
  10 | 
  11 | async function setWeb(request: import("@playwright/test").APIRequestContext, on: boolean) {
  12 |   const token = await adminToken(request);
  13 |   const res = await request.put(`${API}/admin/features`, {
  14 |     headers: { authorization: `Bearer ${token}` },
  15 |     data: { features: { "web.enabled": on } },
  16 |   });
  17 |   expect(res.ok(), await res.text()).toBeTruthy();
  18 | }
  19 | 
  20 | /**
  21 |  * Switching the website off signs customers out and leaves only the home
  22 |  * page — no sign-in, no browsing, no posting. Staff can still get in.
  23 |  */
  24 | test("closing the website signs people out and hides every way in", async ({ page, request }) => {
  25 |   // Signed in once, by hand: the shared helper re-plants the tokens on every
  26 |   // page load, which would sign the customer straight back in after the site
  27 |   // signs them out.
  28 |   const start = await (await request.post(`${API}/auth/phone/start`, { data: { phone: CUSTOMER_PHONE } })).json();
  29 |   const pair = await (
  30 |     await request.post(`${API}/auth/phone/verify`, { data: { phone: CUSTOMER_PHONE, code: start.dev_code } })
  31 |   ).json();
  32 |   await page.goto("/");
  33 |   await page.evaluate(
  34 |     ([a, r]) => {
  35 |       localStorage.setItem("kazi.access", a);
  36 |       localStorage.setItem("kazi.refresh", r);
  37 |     },
  38 |     [pair.access_token, pair.refresh_token],
  39 |   );
  40 |   // The account page: open whatever the per-page switches say.
  41 |   await page.goto("/account");
  42 |   await expect(page).toHaveURL(/\/account/);
> 43 |   await expect(page.getByText("+255712345678").first()).toBeVisible();
     |                                                         ^ Error: expect(locator).toBeVisible() failed
  44 | 
  45 |   try {
  46 |     await setWeb(request, false);
  47 |     // The open tab notices within its next check (≤ 20 s) — or at once on focus.
  48 |     await page.evaluate(() => document.dispatchEvent(new Event("visibilitychange"))).catch(() => {});
  49 |     await expect(page).toHaveURL(/\/$/, { timeout: 25_000 });
  50 |     await expect(page.getByText(/KAZI is closed on the web right now/).first()).toBeVisible();
  51 |     expect(await page.evaluate(() => localStorage.getItem("kazi.access"))).toBeNull();
  52 | 
  53 |     // No way in anywhere on the page.
  54 |     await expect(page.locator('a[href^="/signin"]')).toHaveCount(0);
  55 |     await expect(page.locator('a[href^="/jobs"], a[href^="/workers"]')).toHaveCount(0);
  56 |     await expect(page.getByRole("button", { name: /Get a fair price|Pata bei/ })).toHaveCount(0);
  57 | 
  58 |     // Typing an address does not get round it.
  59 |     await page.goto("/workers");
  60 |     await expect(page).toHaveURL(/\/$/);
  61 | 
  62 |     // Staff still can, by typing the sign-in address.
  63 |     await page.goto("/signin");
  64 |     await expect(page.getByRole("heading", { name: /Staff sign in/ })).toBeVisible();
  65 |     await expect(page.getByText(/Your phone number/)).toHaveCount(0);
  66 | 
  67 |     // Signed in as staff, only the console is reachable.
  68 |     await page.fill("#email", "neema@kazi.co.tz");
  69 |     await page.fill("#password", "kazi-admin-2026");
  70 |     await page.keyboard.press("Enter");
  71 |     await expect(page).toHaveURL(/\/admin/, { timeout: 15_000 });
  72 |     for (const path of ["/jobs", "/workers", "/jobs/new", "/"]) {
  73 |       await page.goto(path);
  74 |       await expect(page).toHaveURL(/\/admin/, { timeout: 10_000 });
  75 |     }
  76 | 
  77 |     // The home page offers the app instead of a way in.
  78 |     await page.evaluate(() => localStorage.clear());
  79 |     await page.goto("/");
  80 |     await expect(page.getByRole("link", { name: /App Store/ }).first()).toBeVisible();
  81 |     await expect(page.getByRole("link", { name: /Google Play/ }).first()).toBeVisible();
  82 |     await expect(page.getByRole("link", { name: /^(Get the app|Pata programu)$/ })).toBeVisible();
  83 |   } finally {
  84 |     await setWeb(request, true);
  85 |   }
  86 | });
  87 | 
```