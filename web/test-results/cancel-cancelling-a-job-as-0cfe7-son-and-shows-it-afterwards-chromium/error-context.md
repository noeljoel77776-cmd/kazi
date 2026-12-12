# Instructions

- Following Playwright test failed.
- Explain why, be concise, respect Playwright best practices.
- Provide a snippet of code with the fix, if possible.

# Test info

- Name: cancel.spec.ts >> cancelling a job asks for a reason and shows it afterwards
- Location: e2e/cancel.spec.ts:8:5

# Error details

```
Test timeout of 45000ms exceeded.
```

```
Error: locator.click: Test timeout of 45000ms exceeded.
Call log:
  - waiting for getByRole('button', { name: /^(Cancel job|Sitisha kazi)$/ })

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
  5  |  * Cancelling asks why, from a list, like a ride-hailing app — and the job
  6  |  * then says who cancelled and the reason.
  7  |  */
  8  | test("cancelling a job asks for a reason and shows it afterwards", async ({ page }) => {
  9  |   const token = await signIn(page, CUSTOMER_PHONE);
  10 |   const headers = { authorization: `Bearer ${token}` };
  11 |   const job = await (
  12 |     await page.request.post(`${API}/jobs`, {
  13 |       headers,
  14 |       data: {
  15 |         // A trade no dev worker has, so the test pings nobody's phone.
  16 |         description: "E2E cancel check — fridge not cooling",
  17 |         service_slug: "appliance-repair",
  18 |         task: "Fridge repair (cancel test)",
  19 |         estimated_duration: "1 hour",
  20 |         budget_min: 10000,
  21 |         budget_max: 20000,
  22 |         lat: -6.77,
  23 |         lng: 39.26,
  24 |         address_label: "Home",
  25 |         mode: "bid",
  26 |         scheduled_for: "2099-01-01T09:00:00Z",
  27 |       },
  28 |     })
  29 |   ).json();
  30 |   expect(job.id, JSON.stringify(job)).toBeTruthy();
  31 | 
  32 |   await page.goto(`/jobs/${job.id}`);
> 33 |   await page.getByRole("button", { name: /^(Cancel job|Sitisha kazi)$/ }).click();
     |                                                                           ^ Error: locator.click: Test timeout of 45000ms exceeded.
  34 |   const dialog = page.getByRole("dialog");
  35 |   await expect(dialog.getByText(/Why are you cancelling|Kwa nini unasitisha/)).toBeVisible();
  36 | 
  37 |   const confirm = dialog.getByRole("button", { name: /^(Cancel job|Sitisha kazi)$/ });
  38 |   await expect(confirm).toBeDisabled();
  39 | 
  40 |   // "Something else" needs words before it can be sent.
  41 |   await dialog.getByRole("button", { name: /Something else|Sababu nyingine/ }).click();
  42 |   await expect(confirm).toBeDisabled();
  43 |   await dialog.getByRole("textbox").fill("Sorted it with a neighbour");
  44 |   await expect(confirm).toBeEnabled();
  45 | 
  46 |   // A listed reason needs nothing more.
  47 |   await dialog.getByRole("button", { name: /I don't need it any more|Sihitaji tena/ }).click();
  48 |   await confirm.click();
  49 | 
  50 |   await expect(dialog).toBeHidden();
  51 |   await expect(page.getByText(/^(You cancelled|Uliisitisha)$/)).toBeVisible();
  52 |   await expect(page.getByText("I don't need it any more")).toBeVisible();
  53 | });
  54 | 
```