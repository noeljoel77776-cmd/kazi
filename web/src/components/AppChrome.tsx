"use client";

import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { type ReactNode, useEffect } from "react";
import { useSession, useT } from "@/lib/session";
import { C } from "@/lib/copy";
import { Footer } from "./Footer";
import { useFeature } from "@/lib/features";
import { Icon } from "./Icon";

const SUN =
  "M12 2v2M12 20v2M2 12h2M20 12h2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M19.1 4.9l-1.4 1.4M6.3 17.7l-1.4 1.4M16.5 12a4.5 4.5 0 1 1-9 0 4.5 4.5 0 0 1 9 0z";

const NAV = [
  {
    href: "/",
    label: ["Home", "Nyumbani"] as const,
    d: "M3 10.5 12 3l9 7.5M5 9.5V21h14V9.5",
  },
  {
    href: "/jobs",
    label: ["Jobs", "Kazi"] as const,
    d: "M4 7.5h16v13H4zM8 7.5V4h8v3.5M9 13h6",
  },
  {
    href: "/workers",
    label: ["Workers", "Wafanyakazi"] as const,
    d: "M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM4.5 21c.8-4 3.9-6 7.5-6s6.7 2 7.5 6",
  },
  {
    href: "/account",
    label: ["Account", "Akaunti"] as const,
    d: "M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM4.5 21c.8-4 3.9-6 7.5-6s6.7 2 7.5 6",
  },
];

/** Routes that render without the app chrome. */
const BARE = ["/signin"];

export function AppChrome({ children }: { children: ReactNode }) {
  const pathname = usePathname();
  const router = useRouter();
  const { user, loading } = useSession();

  const bare = BARE.some((p) => pathname.startsWith(p));

  // Everything except the landing page and sign-in needs an account.
  useEffect(() => {
    if (loading || bare) return;
    if (!user && pathname !== "/") router.replace("/signin");
  }, [loading, bare, user, pathname, router]);

  if (bare) return <>{children}</>;

  return (
    <div className="flex min-h-screen flex-col bg-bg">
      <TopBar />
      <main className="mx-auto w-full max-w-6xl flex-1 px-4 pt-4 sm:px-6">
        <FeatureGate pathname={pathname}>{children}</FeatureGate>
      </main>
      {/* The footer sells KAZI to a stranger. Someone already signed in has
          bought it; on their own screens it is noise that pushes the real
          content up the page. */}
      {!user && (
        <div className="pb-28 md:pb-0">
          <Footer />
        </div>
      )}
      {user && <BottomNav />}
    </div>
  );
}

function TopBar() {
  const { user, lang, setLang, theme, toggleTheme, isAgent, isAdmin } = useSession();
  const t = useT();
  const pathname = usePathname();

  const chip = (on: boolean) =>
    `min-h-[32px] min-w-[40px] rounded-full px-3 font-sans text-xs font-extrabold ${
      on ? "bg-surface text-ink shadow-[var(--shadow)]" : "text-ink3"
    }`;

  return (
    <header className="sticky top-0 z-30 border-b border-line bg-bg/90 backdrop-blur">
      <div className="mx-auto flex w-full max-w-6xl items-center gap-4 px-4 py-3 sm:px-6">
        <Link href="/" className="flex items-baseline gap-[6px] no-underline">
          <span className="font-display text-2xl font-extrabold leading-none tracking-[-0.035em] text-brand">
            KAZI
          </span>
          <span className="mb-[3px] h-[5px] w-[5px] rounded-full bg-accent" />
        </Link>

        {user && (
          <nav className="ml-4 hidden items-center gap-1 md:flex">
            {NAV.map((item) => {
              const active =
                item.href === "/" ? pathname === "/" : pathname.startsWith(item.href);
              return (
                <Link
                  key={item.href}
                  href={item.href}
                  className={`rounded-lg px-3 py-2 font-sans text-sm font-bold no-underline ${
                    active ? "bg-brand-soft text-brand" : "text-ink2 hover:text-ink"
                  }`}
                >
                  {t(item.label)}
                </Link>
              );
            })}
            {isAgent && (
              <Link
                href="/agent"
                className={`rounded-lg px-3 py-2 font-sans text-sm font-bold no-underline ${
                  pathname.startsWith("/agent") ? "bg-brand-soft text-brand" : "text-ink2"
                }`}
              >
                {t(["Trust & safety", "Usalama"] as const)}
              </Link>
            )}
            {isAdmin && (
              <Link
                href="/admin"
                className={`rounded-lg px-3 py-2 font-sans text-sm font-bold no-underline ${
                  pathname.startsWith("/admin") ? "bg-brand-soft text-brand" : "text-ink2"
                }`}
              >
                {t(["Admin", "Uongozi"] as const)}
              </Link>
            )}
          </nav>
        )}

        <div className="ml-auto flex items-center gap-2">
          <div className="flex rounded-full border border-line bg-surface2 p-[3px]">
            <button onClick={() => setLang("en")} className={chip(lang === "en")}>
              EN
            </button>
            <button onClick={() => setLang("sw")} className={chip(lang === "sw")}>
              SW
            </button>
          </div>
          <button
            onClick={toggleTheme}
            aria-label="Toggle theme"
            className="grid h-10 w-10 place-items-center rounded-full border border-line bg-surface text-ink shadow-[var(--shadow)]"
          >
            <Icon d={SUN} size={16} width={2} />
          </button>
          {user && (
            <Link
              href="/account"
              className="grid h-10 w-10 place-items-center rounded-full bg-brand-soft font-display text-sm font-extrabold text-brand no-underline"
            >
              {user.initials}
            </Link>
          )}
        </div>
      </div>
    </header>
  );
}

function BottomNav() {
  const pathname = usePathname();
  const t = useT();
  return (
    <nav className="fixed inset-x-0 bottom-0 z-30 flex border-t border-line bg-surface px-2 pb-[env(safe-area-inset-bottom)] pt-2 md:hidden">
      {NAV.map((item) => {
        const active =
          item.href === "/" ? pathname === "/" : pathname.startsWith(item.href);
        return (
          <Link
            key={item.href}
            href={item.href}
            className={`flex min-h-[52px] flex-1 flex-col items-center gap-1 rounded-xl px-1 py-[7px] no-underline ${
              active ? "text-brand" : "text-ink3"
            }`}
          >
            <Icon d={item.d} size={21} width={active ? 2.5 : 2} />
            <span className="font-sans text-[10.5px] font-bold">{t(item.label)}</span>
          </Link>
        );
      })}
    </nav>
  );
}

/** Which switch, if any, governs a route. */
const GATED: { prefix: string; key: string }[] = [
  { prefix: "/workers", key: "web.workers" },
  { prefix: "/jobs/new", key: "web.post_job" },
  { prefix: "/jobs", key: "web.jobs" },
];

/**
 * Hides a page an administrator has switched off.
 *
 * Staff always pass. Turning the web off is precisely the action that would
 * otherwise strand the only person able to turn it back on, so `/admin` and
 * `/agent` are never gated and an agent or administrator sees the site as
 * normal. A kill switch you cannot undo is a trap.
 */
function FeatureGate({
  pathname,
  children,
}: {
  pathname: string;
  children: ReactNode;
}) {
  const { isAgent, isAdmin } = useSession();
  const webOn = useFeature("web.enabled");
  const gate = GATED.find((g) => pathname.startsWith(g.prefix));
  const pageOn = useFeature(gate?.key ?? "web.enabled");
  const t = useT();

  const staff = isAgent || isAdmin;
  const blocked = !staff && (!webOn || (gate ? !pageOn : false));

  if (!blocked) return <>{children}</>;

  return (
    <div className="mx-auto max-w-md py-20 text-center">
      <h1 className="font-display text-2xl font-bold tracking-[-0.02em]">
        {webOn
          ? t(["This page is closed right now", "Ukurasa huu umefungwa kwa sasa"] as const)
          : t(["KAZI is closed on the web right now", "KAZI imefungwa kwenye tovuti kwa sasa"] as const)}
      </h1>
      <p className="mt-3 font-sans text-[14.5px] leading-[1.6] text-ink2">
        {webOn
          ? t([
              "Nothing is wrong with your account. Try again shortly.",
              "Hakuna tatizo na akaunti yako. Jaribu tena baadaye.",
            ] as const)
          : t([
              "Everything still works in the KAZI app on your phone.",
              "Kila kitu bado kinafanya kazi kwenye programu ya KAZI kwenye simu yako.",
            ] as const)}
      </p>
    </div>
  );
}
