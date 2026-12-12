"use client";

import { useSession } from "@/lib/session";

/**
 * EN | SW. On every screen someone meets before they are inside the app —
 * sign-in and registration had no way to change language at all.
 */
export function LangToggle({ className = "" }: { className?: string }) {
  const { lang, setLang } = useSession();
  const chip = (on: boolean) =>
    `min-h-[30px] min-w-[38px] rounded-full px-[10px] font-sans text-[11.5px] font-extrabold tracking-[0.02em] transition-colors ${
      on ? "bg-surface text-ink shadow-[var(--shadowSm)]" : "text-ink3 hover:text-ink2"
    }`;
  return (
    <div role="group" aria-label="Language / Lugha" data-testid="lang-toggle" className={`flex rounded-full border border-line bg-surface2 p-[3px] ${className}`}>
      <button onClick={() => setLang("en")} aria-pressed={lang === "en"} className={chip(lang === "en")}>
        EN
      </button>
      <button onClick={() => setLang("sw")} aria-pressed={lang === "sw"} className={chip(lang === "sw")}>
        SW
      </button>
    </div>
  );
}
