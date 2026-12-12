import { expect, test } from "@playwright/test";
import { API, CUSTOMER_PHONE, signIn } from "./helpers";

/**
 * Cancelling asks why, from a list, like a ride-hailing app — and the job
 * then says who cancelled and the reason.
 */
test("cancelling a job asks for a reason and shows it afterwards", async ({ page }) => {
  const token = await signIn(page, CUSTOMER_PHONE);
  const headers = { authorization: `Bearer ${token}` };
  const job = await (
    await page.request.post(`${API}/jobs`, {
      headers,
      data: {
        // A trade no dev worker has, so the test pings nobody's phone.
        description: "E2E cancel check — fridge not cooling",
        service_slug: "appliance-repair",
        task: "Fridge repair (cancel test)",
        estimated_duration: "1 hour",
        budget_min: 10000,
        budget_max: 20000,
        lat: -6.77,
        lng: 39.26,
        address_label: "Home",
        mode: "bid",
        scheduled_for: "2099-01-01T09:00:00Z",
      },
    })
  ).json();
  expect(job.id, JSON.stringify(job)).toBeTruthy();

  await page.goto(`/jobs/${job.id}`);
  await page.getByRole("button", { name: /^(Cancel job|Sitisha kazi)$/ }).click();
  const dialog = page.getByRole("dialog");
  await expect(dialog.getByText(/Why are you cancelling|Kwa nini unasitisha/)).toBeVisible();

  const confirm = dialog.getByRole("button", { name: /^(Cancel job|Sitisha kazi)$/ });
  await expect(confirm).toBeDisabled();

  // "Something else" needs words before it can be sent.
  await dialog.getByRole("button", { name: /Something else|Sababu nyingine/ }).click();
  await expect(confirm).toBeDisabled();
  await dialog.getByRole("textbox").fill("Sorted it with a neighbour");
  await expect(confirm).toBeEnabled();

  // A listed reason needs nothing more.
  await dialog.getByRole("button", { name: /I don't need it any more|Sihitaji tena/ }).click();
  await confirm.click();

  await expect(dialog).toBeHidden();
  await expect(page.getByText(/^(You cancelled|Uliisitisha)$/)).toBeVisible();
  await expect(page.getByText("I don't need it any more")).toBeVisible();
});
