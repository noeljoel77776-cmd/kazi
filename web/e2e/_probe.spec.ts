import { test } from "@playwright/test";
test("probe", async ({ page }) => {
  await page.addInitScript(() => {
    (window as any).__rejections = [];
    window.addEventListener("unhandledrejection", (e: any) => {
      (window as any).__rejections.push(String(e.reason?.message ?? e.reason));
    });
  });
  await page.goto("/");
  await page.waitForTimeout(4000);
  console.log("REJECTIONS:", await page.evaluate(() => (window as any).__rejections));
  console.log("localStorage works:", await page.evaluate(() => {
    try { window.localStorage.setItem("t", "1"); window.localStorage.removeItem("t"); return "yes"; }
    catch (e: any) { return "NO: " + e.message; }
  }));
  console.log("shimmer still:", await page.locator(".kz-shimmer").count());
});
