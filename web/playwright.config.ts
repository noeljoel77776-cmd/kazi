import { defineConfig, devices } from "@playwright/test";

/**
 * Real-browser tests.
 *
 * Deliberately not jsdom: every UI bug found in this app so far was a CSS
 * cascade failure — an unlayered `a` and `button` reset outranking every
 * Tailwind utility — which only shows up with the stylesheet actually compiled
 * and the cascade actually applied. Several specs below assert computed styles
 * and contrast ratios for that reason.
 *
 * Assumes the API is on :4000 and reachable; `webServer` starts the web app.
 */
export default defineConfig({
  testDir: "./e2e",
  fullyParallel: false,
  workers: 1,
  reporter: [["list"]],
  timeout: 45_000,
  expect: { timeout: 10_000 },
  use: {
    baseURL: "http://127.0.0.1:3100",
    trace: "retain-on-failure",
    screenshot: "only-on-failure",
  },
  projects: [{ name: "chromium", use: { ...devices["Desktop Chrome"] } }],
  webServer: {
    command: "npm run dev",
    url: "http://127.0.0.1:3100",
    reuseExistingServer: true,
    timeout: 120_000,
  },
});
