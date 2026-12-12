import { expect, test } from "@playwright/test";
import { API, CUSTOMER_PHONE, WORKER_PHONE, signIn } from "./helpers";

/**
 * Photos and documents, end to end in a real browser.
 *
 * The parts worth driving through the UI rather than the API: that a picked
 * file actually reaches storage and comes back as something the page can
 * render, and that the signed URL an `<img>` is given actually loads — which
 * is the whole reason the link carries its own signature.
 */

/** A real 2×2 PNG, so the server's sniffing is exercised on actual bytes. */
const PNG = Buffer.from(
  "iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAFElEQVR4nGP8z8DwnwEJMKEL0EcAAFhqAgV1trkFAAAAAElFTkSuQmCC",
  "base64",
);

test("a photo picked on the review step is uploaded and shown", async ({ page }) => {
  await signIn(page, CUSTOMER_PHONE);
  await page.goto("/jobs/new");

  // Straight to the review step by picking a listed task.
  await page.getByRole("button", { name: /Not listed|Haipo/ }).click();
  await page
    .getByRole("textbox")
    .fill("Bomba la jikoni linavuja maji, nahitaji fundi leo.");
  await page.getByRole("button", { name: /Analyse|Chambua/ }).click();

  const picker = page.getByTestId("media-input-job_photo");
  await expect(picker).toBeAttached({ timeout: 20_000 });
  await picker.setInputFiles({ name: "leak.png", mimeType: "image/png", buffer: PNG });

  const thumb = page.locator("figure img").first();
  await expect(thumb).toBeVisible({ timeout: 20_000 });

  // The picture is really there: the browser decoded it, and the link the API
  // minted was accepted without any header of its own.
  await expect
    .poll(() => thumb.evaluate((el: HTMLImageElement) => el.naturalWidth))
    .toBeGreaterThan(0);
});

test("a file that is not an image is refused with a readable reason", async ({ page }) => {
  await signIn(page, CUSTOMER_PHONE);
  await page.goto("/jobs/new");
  await page.getByRole("button", { name: /Not listed|Haipo/ }).click();
  await page.getByRole("textbox").fill("Nahitaji msaada wa usafi.");
  await page.getByRole("button", { name: /Analyse|Chambua/ }).click();

  const picker = page.getByTestId("media-input-job_photo");
  await expect(picker).toBeAttached({ timeout: 20_000 });
  await picker.setInputFiles({
    name: "notes.txt",
    // Declared as an image; the bytes say otherwise, and the bytes decide.
    mimeType: "image/png",
    buffer: Buffer.from("just some text"),
  });

  // Scoped by text, not by role: Next renders its own empty `role="alert"`
  // route announcer on every page.
  await expect(page.getByText(/Unsupported file type/i)).toBeVisible();
  await expect(page.locator("figure img")).toHaveCount(0);
});

test("an unsigned media URL is refused", async ({ page }) => {
  const access = await signIn(page, CUSTOMER_PHONE);

  const upload = await page.request.post(`${API}/media`, {
    headers: { authorization: `Bearer ${access}` },
    multipart: {
      kind: "job_photo",
      file: { name: "p.png", mimeType: "image/png", buffer: PNG },
    },
  });
  expect(upload.ok()).toBeTruthy();
  const asset = await upload.json();

  // With the signature: fine. Without it: no amount of being signed in helps,
  // because the link is the permission.
  const signed = await page.request.get(`${API}${asset.url}`);
  expect(signed.status()).toBe(200);

  const bare = await page.request.get(`${API}/media/${asset.id}`, {
    headers: { authorization: `Bearer ${access}` },
  });
  expect(bare.status()).toBe(401);
});

test("a worker submits an identity document and sees it under review", async ({ page }) => {
  await signIn(page, WORKER_PHONE);
  await page.goto("/account");

  const heading = page.getByRole("heading", { name: /Get verified|Thibitishwa/ });
  await expect(heading).toBeVisible({ timeout: 20_000 });

  // `reset_demo.py` withdraws anything still pending, so the form is the
  // expected state here — only one request may be open per worker.
  const picker = page.getByTestId("media-input-verification_document");
  await expect(picker).toBeAttached({ timeout: 20_000 });
  await picker.setInputFiles({ name: "id.png", mimeType: "image/png", buffer: PNG });
  await expect(page.locator("figure img").first()).toBeVisible({ timeout: 20_000 });

  await page.getByRole("button", { name: /Submit for review|Wasilisha/ }).click();
  await expect(page.getByText(/Under review|Inakaguliwa/)).toBeVisible({
    timeout: 20_000,
  });
});
