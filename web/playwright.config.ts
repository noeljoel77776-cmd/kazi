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
    // `localhost`, not `127.0.0.1`: the API allows both now, but they are
    // distinct CORS origins and only one of them is the app's own default.
    baseURL: "http://localhost:3100",
    trace: "retain-on-failure",
    screenshot: "only-on-failure",
  },
  projects: [{ name: "chromium", use: { ...devices["Desktop Chrome"] } }],
  webServer: {
    // The built app, not `next dev`. Testing the artifact that ships is the
    // better default anyway, and on this machine the dev server's HMR socket
    // fails in Chromium, which leaves the client unhydrated — every spec would
    // be asserting against server-rendered HTML that never came alive.
    command: "npm run build && npm run start",
    url: "http://localhost:3100",
    reuseExistingServer: true,
    timeout: 180_000,
  },
});
