# Instructions

- Following Playwright test failed.
- Explain why, be concise, respect Playwright best practices.
- Provide a snippet of code with the fix, if possible.

# Test info

- Name: history.spec.ts >> history pages through every finished job and searches on the server
- Location: e2e/history.spec.ts:8:5

# Error details

```
Test timeout of 45000ms exceeded.
```

```
Error: locator.click: Test timeout of 45000ms exceeded.
Call log:
  - waiting for getByRole('button', { name: /^(History|Zilizopita)$/ })
    - locator resolved to <button aria-pressed="false" class="min-h-[38px] flex-none rounded-full px-4 font-sans text-[13.5px] font-bold transition-colors text-ink2 hover:text-ink">History</button>
  - attempting click action
    - waiting for element to be visible, enabled and stable
    - element is not stable
  - retrying click action
    - waiting for element to be visible, enabled and stable
  - element was detached from the DOM, retrying

```

# Page snapshot

```yaml
- generic [active] [ref=e1]:
  - generic [ref=e2]:
    - banner [ref=e3]:
      - generic [ref=e4]:
        - link "KAZI" [ref=e5] [cursor=pointer]:
          - /url: /
        - navigation [ref=e8]:
          - link "Home" [ref=e9] [cursor=pointer]:
            - /url: /
          - link "Jobs" [ref=e12] [cursor=pointer]:
            - /url: /jobs
          - link "Workers" [ref=e15] [cursor=pointer]:
            - /url: /workers
          - link "Account" [ref=e18] [cursor=pointer]:
            - /url: /account
        - generic [ref=e21]:
          - group "Mode" [ref=e22]:
            - link "Hire" [ref=e23] [cursor=pointer]:
              - /url: /
            - link "Work" [ref=e26] [cursor=pointer]:
              - /url: /work
          - button "Notifications" [ref=e30] [cursor=pointer]
          - group "Language / Lugha" [ref=e33]:
            - button "EN" [pressed] [ref=e34] [cursor=pointer]
            - button "SW" [ref=e35] [cursor=pointer]
          - button "Toggle theme" [ref=e36] [cursor=pointer]
          - link "Account" [ref=e39] [cursor=pointer]:
            - /url: /account
            - text: FH
    - main [ref=e40]:
      - generic [ref=e41]:
        - heading "This page is closed right now" [level=1] [ref=e42]
        - paragraph [ref=e43]: Nothing is wrong with your account. Try again shortly.
  - button "Open Next.js Dev Tools" [ref=e49] [cursor=pointer]
  - alert [ref=e53]
```

# Test source

```ts
  1  | import { expect, test } from "@playwright/test";
  2  | import { API, CUSTOMER_PHONE, signIn } from "./helpers";
  3  | 
  4  | /**
  5  |  * History is the whole record: the server searches and pages it, and the list
  6  |  * loads more as it scrolls. It used to stop at the newest hundred jobs.
  7  |  */
  8  | test("history pages through every finished job and searches on the server", async ({ page }) => {
  9  |   const token = await signIn(page, CUSTOMER_PHONE);
  10 |   const summary = await (
  11 |     await page.request.get(`${API}/jobs/history?limit=1`, { headers: { authorization: `Bearer ${token}` } })
  12 |   ).json();
  13 |   test.skip(summary.total <= 20, "needs more than one page of history in the dev data");
  14 | 
  15 |   await page.goto("/jobs");
> 16 |   await page.getByRole("button", { name: /^(History|Zilizopita)$/ }).click();
     |                                                                      ^ Error: locator.click: Test timeout of 45000ms exceeded.
  17 | 
  18 |   // The chip counts the whole history, not the loaded page.
  19 |   await expect(page.getByRole("button", { name: new RegExp(`^(All|Zote) ${summary.counts.all}$`) })).toBeVisible();
  20 |   const cards = page.locator('a[href^="/jobs/"]:not([href="/jobs/new"])');
  21 |   await expect(cards).toHaveCount(20);
  22 | 
  23 |   // Scrolling to the foot fetches the next page.
  24 |   const next = page.waitForResponse((r) => r.url().includes("/jobs/history") && r.url().includes("offset=20"));
  25 |   await page.mouse.wheel(0, 20000);
  26 |   await next;
  27 |   await expect.poll(() => cards.count()).toBeGreaterThan(20);
  28 | 
  29 |   // Search reaches jobs that were never loaded: the oldest one.
  30 |   const oldest = (
  31 |     await (
  32 |       await page.request.get(`${API}/jobs/history?sort=oldest&limit=1`, {
  33 |         headers: { authorization: `Bearer ${token}` },
  34 |       })
  35 |     ).json()
  36 |   ).items[0];
  37 |   await page.getByLabel(/Search history|Tafuta historia/).fill(oldest.reference);
  38 |   await expect(cards).toHaveCount(1);
  39 |   await expect(cards.first()).toHaveAttribute("href", `/jobs/${oldest.id}`);
  40 | });
  41 | 
```