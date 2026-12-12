# Instructions

- Following Playwright test failed.
- Explain why, be concise, respect Playwright best practices.
- Provide a snippet of code with the fix, if possible.

# Test info

- Name: uploads.spec.ts >> a worker submits an identity document and sees it under review
- Location: e2e/uploads.spec.ts:90:5

# Error details

```
Error: expect(locator).toBeVisible() failed

Locator: locator('figure img').first()
Expected: visible
Timeout: 20000ms
Error: element(s) not found

Call log:
  - Expect "toBeVisible" locator('figure img').first() with timeout 20000ms
  - waiting for locator('figure img').first()

```

```yaml
- banner:
  - link "KAZI":
    - /url: /
  - navigation:
    - link "Home":
      - /url: /work
    - link "Jobs":
      - /url: /jobs
    - link "Account":
      - /url: /account
  - button "Notifications": "2"
  - group "Language / Lugha":
    - button "EN" [pressed]
    - button "SW"
  - button "Toggle theme"
  - link "Account":
    - /url: /account
    - text: AM
- main:
  - heading "Account" [level=1]
  - text: AM +
  - paragraph: Amina Mwakalinga
  - paragraph: "+255712000001"
  - text: Phone verified customer worker
  - heading "Preferences" [level=2]
  - text: Language
  - button "English"
  - button "Kiswahili"
  - text: Appearance
  - button "Light"
  - button "Dark"
  - heading "Saved locations" [level=2]
  - button "Add"
  - paragraph: Mwai Kibaki Road, Mikocheni
  - paragraph: Mwai Kibaki Road, Mikocheni
  - text: Default
  - heading "Payment method" [level=2]
  - button "Add"
  - paragraph: No payment methods yet.
  - heading "Get verified" [level=2]
  - paragraph: Send a photo of your ID. An agent checks it — nothing is decided automatically.
  - paragraph: Under review
  - paragraph: Submitted 10/12/2026 · 1 document(s)
  - paragraph: identity verified — approved
  - link "Notifications 2 new":
    - /url: /notifications
  - button "Log out"
- alert
```

# Test source

```ts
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
  24  |   await page.getByRole("button", { name: /Not listed|Haipo/ }).click();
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
> 102 |   await expect(page.locator("figure img").first()).toBeVisible({ timeout: 20_000 });
      |                                                    ^ Error: expect(locator).toBeVisible() failed
  103 | 
  104 |   await page.getByRole("button", { name: /Submit for review|Wasilisha/ }).click();
  105 |   await expect(page.getByText(/Under review|Inakaguliwa/)).toBeVisible({
  106 |     timeout: 20_000,
  107 |   });
  108 | });
  109 | 
```