# Instructions

- Following Playwright test failed.
- Explain why, be concise, respect Playwright best practices.
- Provide a snippet of code with the fix, if possible.

# Test info

- Name: uploads.spec.ts >> a photo picked on the review step is uploaded and shown
- Location: e2e/uploads.spec.ts:19:5

# Error details

```
Test timeout of 45000ms exceeded.
```

```
Error: locator.click: Test timeout of 45000ms exceeded.
Call log:
  - waiting for getByRole('button', { name: /Not listed|Haipo/ })
    - locator resolved to <button class="flex min-h-[54px] w-full items-center justify-center gap-2 rounded-2xl border-[1.5px] border-dashed border-line bg-surface/60 font-sans text-[14.5px] font-bold text-ink transition-colors hover:border-brand hover:bg-brand-soft hover:text-brand">…</button>
  - attempting click action
    - waiting for element to be visible, enabled and stable
    - element is visible, enabled and stable
    - scrolling into view if needed
    - done scrolling
    - element is not visible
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
  1   | import { expect, test } from "@playwright/test";
  2   | import { API, CUSTOMER_PHONE, WORKER_PHONE, signIn } from "./helpers";
  3   | 
  4   | /**
  5   |  * Photos and documents, end to end in a real browser.
  6   |  *
  7   |  * The parts worth driving through the UI rather than the API: that a picked
  8   |  * file actually reaches storage and comes back as something the page can
  9   |  * render, and that the signed URL an `<img>` is given actually loads — which
  10  |  * is the whole reason the link carries its own signature.
  11  |  */
  12  | 
  13  | /** A real 2×2 PNG, so the server's sniffing is exercised on actual bytes. */
  14  | const PNG = Buffer.from(
  15  |   "iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAFElEQVR4nGP8z8DwnwEJMKEL0EcAAFhqAgV1trkFAAAAAElFTkSuQmCC",
  16  |   "base64",
  17  | );
  18  | 
  19  | test("a photo picked on the review step is uploaded and shown", async ({ page }) => {
  20  |   await signIn(page, CUSTOMER_PHONE);
  21  |   await page.goto("/jobs/new");
  22  | 
  23  |   // Straight to the review step by picking a listed task.
> 24  |   await page.getByRole("button", { name: /Not listed|Haipo/ }).click();
      |                                                                ^ Error: locator.click: Test timeout of 45000ms exceeded.
  25  |   await page
  26  |     .getByRole("textbox")
  27  |     .fill("Bomba la jikoni linavuja maji, nahitaji fundi leo.");
  28  |   await page.getByRole("button", { name: /Analyse|Chambua/ }).click();
  29  | 
  30  |   const picker = page.getByTestId("media-input-job_photo");
  31  |   await expect(picker).toBeAttached({ timeout: 20_000 });
  32  |   await picker.setInputFiles({ name: "leak.png", mimeType: "image/png", buffer: PNG });
  33  | 
  34  |   const thumb = page.locator("figure img").first();
  35  |   await expect(thumb).toBeVisible({ timeout: 20_000 });
  36  | 
  37  |   // The picture is really there: the browser decoded it, and the link the API
  38  |   // minted was accepted without any header of its own.
  39  |   await expect
  40  |     .poll(() => thumb.evaluate((el: HTMLImageElement) => el.naturalWidth))
  41  |     .toBeGreaterThan(0);
  42  | });
  43  | 
  44  | test("a file that is not an image is refused with a readable reason", async ({ page }) => {
  45  |   await signIn(page, CUSTOMER_PHONE);
  46  |   await page.goto("/jobs/new");
  47  |   await page.getByRole("button", { name: /Not listed|Haipo/ }).click();
  48  |   await page.getByRole("textbox").fill("Nahitaji msaada wa usafi.");
  49  |   await page.getByRole("button", { name: /Analyse|Chambua/ }).click();
  50  | 
  51  |   const picker = page.getByTestId("media-input-job_photo");
  52  |   await expect(picker).toBeAttached({ timeout: 20_000 });
  53  |   await picker.setInputFiles({
  54  |     name: "notes.txt",
  55  |     // Declared as an image; the bytes say otherwise, and the bytes decide.
  56  |     mimeType: "image/png",
  57  |     buffer: Buffer.from("just some text"),
  58  |   });
  59  | 
  60  |   // Scoped by text, not by role: Next renders its own empty `role="alert"`
  61  |   // route announcer on every page.
  62  |   await expect(page.getByText(/Unsupported file type/i)).toBeVisible();
  63  |   await expect(page.locator("figure img")).toHaveCount(0);
  64  | });
  65  | 
  66  | test("an unsigned media URL is refused", async ({ page }) => {
  67  |   const access = await signIn(page, CUSTOMER_PHONE);
  68  | 
  69  |   const upload = await page.request.post(`${API}/media`, {
  70  |     headers: { authorization: `Bearer ${access}` },
  71  |     multipart: {
  72  |       kind: "job_photo",
  73  |       file: { name: "p.png", mimeType: "image/png", buffer: PNG },
  74  |     },
  75  |   });
  76  |   expect(upload.ok()).toBeTruthy();
  77  |   const asset = await upload.json();
  78  | 
  79  |   // With the signature: fine. Without it: no amount of being signed in helps,
  80  |   // because the link is the permission.
  81  |   const signed = await page.request.get(`${API}${asset.url}`);
  82  |   expect(signed.status()).toBe(200);
  83  | 
  84  |   const bare = await page.request.get(`${API}/media/${asset.id}`, {
  85  |     headers: { authorization: `Bearer ${access}` },
  86  |   });
  87  |   expect(bare.status()).toBe(401);
  88  | });
  89  | 
  90  | test("a worker submits an identity document and sees it under review", async ({ page }) => {
  91  |   await signIn(page, WORKER_PHONE);
  92  |   await page.goto("/account");
  93  | 
  94  |   const heading = page.getByRole("heading", { name: /Get verified|Thibitishwa/ });
  95  |   await expect(heading).toBeVisible({ timeout: 20_000 });
  96  | 
  97  |   // `reset_demo.py` withdraws anything still pending, so the form is the
  98  |   // expected state here — only one request may be open per worker.
  99  |   const picker = page.getByTestId("media-input-verification_document");
  100 |   await expect(picker).toBeAttached({ timeout: 20_000 });
  101 |   await picker.setInputFiles({ name: "id.png", mimeType: "image/png", buffer: PNG });
  102 |   await expect(page.locator("figure img").first()).toBeVisible({ timeout: 20_000 });
  103 | 
  104 |   await page.getByRole("button", { name: /Submit for review|Wasilisha/ }).click();
  105 |   await expect(page.getByText(/Under review|Inakaguliwa/)).toBeVisible({
  106 |     timeout: 20_000,
  107 |   });
  108 | });
  109 | 
```