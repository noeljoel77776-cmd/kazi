import { expect, type Page } from "@playwright/test";

export const API = process.env.KAZI_API ?? "http://127.0.0.1:4000/api/v1";

/** Seeded customer with a saved address in Mikocheni. */
export const CUSTOMER_PHONE = "+255712345678";
/** Seeded gardener, nearest to that address. */
export const WORKER_PHONE = "+255712000001";

/**
 * Signs in through the API and plants the tokens, rather than driving the OTP
 * form on every spec. The form itself is covered by its own test.
 */
export async function signIn(page: Page, phone: string) {
  const start = await page.request.post(`${API}/auth/phone/start`, {
    data: { phone },
  });
  expect(start.ok(), `phone/start failed — is the API running on ${API}?`).toBeTruthy();
  const { dev_code } = await start.json();

  const verify = await page.request.post(`${API}/auth/phone/verify`, {
    data: { phone, code: dev_code },
  });
  expect(verify.ok()).toBeTruthy();
  const tokens = await verify.json();

  // Planted before the first navigation, not after. Loading the app signed out
  // first meant its own 401 could call `tokens.clear()` and wipe the token
  // that had just been written, which made every spec intermittently start
  // logged out.
  await page.addInitScript(
    ([access, refresh]) => {
      window.localStorage.setItem("kazi.access", access as string);
      window.localStorage.setItem("kazi.refresh", refresh as string);
    },
    [tokens.access_token, tokens.refresh_token],
  );
  return tokens.access_token as string;
}

/** Forces a theme regardless of the OS preference the browser reports. */
export async function setTheme(page: Page, theme: "light" | "dark") {
  await page.evaluate((t) => {
    document.documentElement.setAttribute("data-theme", t as string);
  }, theme);
}

/** WCAG relative-luminance contrast ratio between two computed colours. */
export async function contrastRatio(page: Page, a: string, b: string) {
  return page.evaluate(
    ([c1, c2]) => {
      const lum = (rgb: string) => {
        const [r, g, b] = rgb
          .match(/\d+(\.\d+)?/g)!
          .slice(0, 3)
          .map(Number)
          .map((v) => {
            const s = v / 255;
            return s <= 0.03928 ? s / 12.92 : Math.pow((s + 0.055) / 1.055, 2.4);
          });
        return 0.2126 * r + 0.7152 * g + 0.0722 * b;
      };
      const l1 = lum(c1 as string);
      const l2 = lum(c2 as string);
      return (Math.max(l1, l2) + 0.05) / (Math.min(l1, l2) + 0.05);
    },
    [a, b],
  );
}

/**
 * Matches a control by its label in either language.
 *
 * The seeded customer's locale is Swahili, so specs match both rather than
 * pinning copy that an account preference decides. Scoped to buttons because
 * that is what these controls are, and it keeps the label from also matching
 * the same word elsewhere on the page.
 */
export function either(page: import("@playwright/test").Page, labels: string[]) {
  const escaped = labels.map((l) => l.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"));
  return page.getByRole("button", { name: new RegExp(escaped.join("|")) });
}
