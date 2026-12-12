"use client";

import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { type ReactNode, useEffect, useState } from "react";
import { useSession, useT } from "@/lib/session";
import { C } from "@/lib/copy";
import { Footer } from "./Footer";
import { NotificationBell } from "./Notifications";
import { LiveProvider, useLiveEvent, useSynced } from "@/lib/live";
import { useFeature, useWebClosed } from "@/lib/features";
import { webClosing } from "@/lib/api";
import { OffersProvider, useOffers } from "@/lib/offers";
import { LangToggle } from "./LangToggle";
import { Icon } from "./Icon";
import { RequestAlert } from "./RequestCard";

const MOON = "M20.5 14.5A8.5 8.5 0 0 1 9.5 3.5a8.5 8.5 0 1 0 11 11z";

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
    d: "M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0zM12 12.5a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM6.2 18.4c1.2-2 3.3-3.1 5.8-3.1s4.6 1.1 5.8 3.1",
  },
];

/**
 * What a worker sees: their own home is the work dashboard, and there is no
 * list of workers to hire — worker accounts take jobs, they do not post them.
 */
const WORKER_NAV = [
  { ...NAV[0], href: "/work" },
  ...NAV.filter((n) => n.href === "/jobs" || n.href === "/account"),
];

/** Whether a nav item is the page being shown ("/work" must not match "/workers"). */
function isActive(href: string, pathname: string) {
  if (href === "/") return pathname === "/";
  return pathname === href || pathname.startsWith(href + "/");
}

/** What staff see instead of Home / Jobs: they run KAZI rather than use it. */
const STAFF_NAV = NAV.filter((n) => n.href === "/workers" || n.href === "/account");

/** Routes that render without the app chrome. */
const BARE = ["/signin", "/register"];

/** Sections of the landing page, linked from the signed-out header. */
const MARKETING = [
  { href: "/#services", label: ["Services", "Huduma"] as const },
  { href: "/#how", label: ["How it works", "Inavyofanya kazi"] as const },
  { href: "/#workers", label: ["Work on KAZI", "Fanya kazi"] as const },
  { href: "/#faq", label: ["FAQ", "Maswali"] as const },
];

export function AppChrome({ children }: { children: ReactNode }) {
  const pathname = usePathname();
  const router = useRouter();
  const { user, loading, isAgent, isAdmin, isWorker, signOut } = useSession();
  const isStaff = isAgent || isAdmin;
  const webClosed = useWebClosed();

  const bare = BARE.some((p) => pathname.startsWith(p));

  // The website switched off: customers and workers are signed out and left
  // on the home page. /signin stays reachable by address for staff, who must
  // be able to switch it back on; nothing links there while it is closed.
  // Staff, with the website off: the consoles are the whole site. Customer
  // pages (jobs, workers, posting) are closed to them too.
  const webOn = useFeature("web.enabled");
  useEffect(() => {
    if (webOn || loading || !user || !isStaff) return;
    if (!/^\/(admin|agent)/.test(pathname)) router.replace(isAdmin ? "/admin" : "/agent");
  }, [webOn, loading, user, isStaff, isAdmin, pathname, router]);

  useEffect(() => {
    if (!webClosed || loading) return;
    if (user) {
      void signOut().finally(() => router.replace("/"));
      return;
    }
    if (pathname !== "/" && !pathname.startsWith("/signin")) router.replace("/");
  }, [webClosed, loading, user, pathname, router, signOut]);

  // Everything except the landing page and sign-in needs an account.
  useEffect(() => {
    if (loading || bare) return;
    // Closed: the effect above sends everyone home, not to sign in.
    if (webClosed || webClosing()) return;
    if (!user && pathname !== "/") {
      const next = pathname + window.location.search;
      router.replace(`/signin?next=${encodeURIComponent(next)}`);
      return;
    }
    // A new or rejected account registers before anything else. Pending
    // accounts may look around; the API refuses them anything that hires or
    // works, and the banner below says why.
    if (user && !isStaff && (user.identity_status === "unsubmitted" || user.identity_status === "rejected")) {
      router.replace("/register");
    }
    // Staff run KAZI; they do not hire or work on it. Their home is the console.
    if (user && isStaff && (pathname === "/" || pathname.startsWith("/work") && !pathname.startsWith("/workers") || pathname === "/jobs/new" || pathname === "/register")) {
      router.replace(isAdmin ? "/admin" : "/agent");
    }
    // Workers take jobs; they do not post them (the API refuses it too). The
    // customer home, the posting form and the hire list are not theirs.
    if (user && isWorker && !isStaff && (pathname === "/" || pathname === "/jobs/new" || pathname === "/workers")) {
      router.replace("/work");
    }
  }, [loading, bare, user, pathname, router, isStaff, isAdmin, isWorker, webClosed]);

  if (bare) return <>{children}</>;
  // Nothing but the home page while closed — not even for a frame — and
  // nothing but the consoles for staff.
  if (webClosed && pathname !== "/") return null;
  if (!webOn && user && isStaff && !/^\/(admin|agent)/.test(pathname)) return null;

  // The signed-out landing page lays out its own full-bleed sections.
  const landing = !user && pathname === "/";
  return (
    <LiveProvider>
      <AccountSync />
    <OffersProvider>
    <div className="flex min-h-screen flex-col bg-bg">
      <SiteNotice />
      <TopBar />
      <main
        className={
          landing
            ? "w-full flex-1"
            : `mx-auto w-full flex-1 px-4 pt-6 sm:px-6 sm:pt-8 ${/^\/(admin|agent)/.test(pathname) ? "max-w-[1440px]" : "max-w-6xl"} ${user ? "pb-28 md:pb-16" : "pb-16"}`
        }
      >
        {user && !isStaff && user.status === "suspended" && <SuspendedBanner reason={user.suspended_reason} />}
        {user && !isStaff && user.identity_status === "pending" && <PendingBanner />}
        <FeatureGate pathname={pathname}>{children}</FeatureGate>
      </main>
      {/* The footer sells KAZI to a stranger. Someone already signed in has
          bought it; on their own screens it is noise that pushes the real
          content up the page. */}
      {!user && (
        <div>
          <Footer />
        </div>
      )}
      {user && <BottomNav />}
      {user && <RequestAlert />}
    </div>
    </OffersProvider>
    </LiveProvider>
  );
}

function TopBar() {
  const { user, theme, toggleTheme, isAgent, isAdmin, isWorker } = useSession();
  const webClosed = useWebClosed();
  const isStaff = isAgent || isAdmin;
  const t = useT();
  const pathname = usePathname();
  const [scrolled, setScrolled] = useState(false);

  useEffect(() => {
    const onScroll = () => setScrolled(window.scrollY > 8);
    onScroll();
    window.addEventListener("scroll", onScroll, { passive: true });
    return () => window.removeEventListener("scroll", onScroll);
  }, []);


  const tab = (active: boolean) =>
    `flex items-center gap-2 rounded-full px-[14px] py-[9px] font-sans text-[13.5px] font-bold no-underline transition-colors hover:no-underline ${
      active
        ? "bg-surface text-ink shadow-[var(--shadowSm)]"
        : "text-ink2 hover:text-ink"
    }`;

  const staffLinks = [
    ...(isAgent
      ? [
          {
            href: "/agent",
            label: ["Trust & safety", "Usalama"] as const,
            d: "M12 3 4.5 6v5.5c0 4.6 3.2 8.4 7.5 9.5 4.3-1.1 7.5-4.9 7.5-9.5V6L12 3zM9 12l2 2 4-4",
          },
        ]
      : []),
    ...(isAdmin
      ? [
          {
            href: "/admin",
            label: ["Admin", "Uongozi"] as const,
            d: "M4 20h16M6 16V9M12 16V5M18 16v-4",
          },
        ]
      : []),
  ];

  return (
    <header
      className={`sticky top-0 z-30 transition-[background-color,border-color,box-shadow] duration-200 ${
        scrolled
            ? "border-b border-line bg-bg/80 shadow-[0_1px_0_rgba(0,0,0,0.02)] backdrop-blur-xl backdrop-saturate-150"
            : "border-b border-transparent bg-bg/0"
      }`}
    >
      <div className={`mx-auto flex h-[68px] w-full items-center gap-3 px-4 sm:px-6 ${/^\/(admin|agent)/.test(pathname) ? "max-w-[1440px]" : "max-w-6xl"}`}>
        <Link href="/" className="flex items-baseline gap-[5px] no-underline hover:no-underline">
          <span className="font-display text-[26px] font-extrabold leading-none tracking-[-0.04em] text-brand">
            KAZI
          </span>
          <span className="mb-[3px] h-[6px] w-[6px] rounded-full bg-accent" />
        </Link>

        {user ? (
          <nav className="ml-5 hidden items-center gap-1 rounded-full border border-line bg-surface2/70 p-1 md:flex">
            {(isStaff ? [...staffLinks, ...STAFF_NAV] : isWorker ? WORKER_NAV : NAV).map((item) => {
              const active = isActive(item.href, pathname);
              return (
                <Link key={item.href} href={item.href} className={tab(active)}>
                  <Icon d={item.d} size={16} width={active ? 2.4 : 2} />
                  {t(item.label)}
                </Link>
              );
            })}
          </nav>
        ) : (
          <nav className="ml-8 hidden items-center gap-1 lg:flex">
            {MARKETING.map((item) => (
              <Link
                key={item.href}
                href={item.href}
                className="rounded-full px-[14px] py-2 font-sans text-[14px] font-semibold text-ink2 no-underline transition-colors hover:bg-surface2 hover:text-ink hover:no-underline"
              >
                {t(item.label)}
              </Link>
            ))}
          </nav>
        )}

        <div className="ml-auto flex items-center gap-2">
          {/* Workers only work: the Hire side is for customer accounts. */}
          {user && !isStaff && !isWorker && <ModeSwitch />}
          {user && isStaff && (
            <span className="hidden rounded-full bg-ink px-3 py-[6px] font-sans text-[12px] font-extrabold uppercase tracking-[0.06em] text-bg sm:inline">
              {isAdmin ? t(["Admin", "Msimamizi"] as const) : t(["Agent", "Wakala"] as const)}
            </span>
          )}
          {/* Staff too: an SOS reaches them here, with directions to it. */}
          {user && <NotificationBell />}
          <LangToggle className={user ? "hidden sm:flex" : ""} />
          <button
            onClick={toggleTheme}
            aria-label="Toggle theme"
            className={`${user ? "hidden sm:grid" : "grid"} h-[38px] w-[38px] place-items-center rounded-full border border-line bg-surface text-ink2 shadow-[var(--shadowSm)] transition-colors hover:text-ink`}
          >
            <Icon d={theme === "dark" ? SUN : MOON} size={16} width={2} />
          </button>
          {user ? (
            <Link
              href="/account"
              aria-label={t(["Account", "Akaunti"] as const)}
              className="grid h-[38px] w-[38px] place-items-center rounded-full bg-brand font-display text-[13px] font-extrabold text-brand-ink no-underline ring-2 ring-brand-soft transition hover:no-underline hover:ring-4"
            >
              {user.initials}
            </Link>
          ) : webClosed ? (
            // No way in while the website is off — only the way to the app.
            <a href="/#download" className="kz-btn kz-btn-primary kz-btn-sm no-underline hover:no-underline">
              {t(["Get the app", "Pata programu"] as const)}
            </a>
          ) : (
            <>
              <Link href="/signin" className="kz-btn kz-btn-quiet kz-btn-sm hidden sm:inline-flex">
                {t(["Sign in", "Ingia"] as const)}
              </Link>
              <Link href="/signin" className="kz-btn kz-btn-primary kz-btn-sm">
                {t(["Get started", "Anza"] as const)}
              </Link>
            </>
          )}
        </div>
      </div>
    </header>
  );
}

function BottomNav() {
  const pathname = usePathname();
  const t = useT();
  const { isAgent, isAdmin, isWorker } = useSession();
  const items =
    isAgent || isAdmin
      ? [
          ...(isAdmin ? [{ href: "/admin", label: ["Console", "Uongozi"] as const, d: "M4 20h16M6 16V9M12 16V5M18 16v-4" }] : []),
          ...(isAgent ? [{ href: "/agent", label: ["Safety", "Usalama"] as const, d: "M12 3 4.5 6v5.5c0 4.6 3.2 8.4 7.5 9.5 4.3-1.1 7.5-4.9 7.5-9.5V6L12 3zM9 12l2 2 4-4" }] : []),
          ...STAFF_NAV,
        ]
      : isWorker
        ? WORKER_NAV
        : NAV;
  return (
    <nav className="fixed inset-x-0 bottom-0 z-30 flex border-t border-line bg-surface/90 px-2 pb-[max(env(safe-area-inset-bottom),6px)] pt-[6px] backdrop-blur-xl md:hidden">
      {items.map((item) => {
        const active = isActive(item.href, pathname);
        return (
          <Link
            key={item.href}
            href={item.href}
            className={`flex min-h-[52px] flex-1 flex-col items-center gap-1 rounded-xl px-1 py-[6px] no-underline hover:no-underline ${
              active ? "text-brand" : "text-ink3"
            }`}
          >
            <span
              className={`grid h-7 w-12 place-items-center rounded-full transition-colors ${
                active ? "bg-brand-soft" : ""
              }`}
            >
              <Icon d={item.d} size={20} width={active ? 2.4 : 2} />
            </span>
            <span className="font-sans text-[10.5px] font-bold">{t(item.label)}</span>
          </Link>
        );
      })}
    </nav>
  );
}

/**
 * Hire / Work: one account can do both, so the switch is always in reach.
 * "Work" opens the worker dashboard, or the form to become a worker.
 */
function ModeSwitch() {
  const t = useT();
  const pathname = usePathname();
  const working = pathname === "/work" || pathname.startsWith("/work/");
  const waiting = useOffers().offers.length;
  const seg = (on: boolean) =>
    `flex min-h-[32px] items-center gap-[6px] rounded-full px-3 font-sans text-[13px] font-bold no-underline transition-colors hover:no-underline ${
      on ? "bg-brand text-brand-ink shadow-[var(--shadowSm)] hover:text-brand-ink" : "text-ink2 hover:text-ink"
    }`;
  return (
    <div className="flex rounded-full border border-line bg-surface2 p-[3px]" role="group" aria-label={t(["Mode", "Hali"] as const)}>
      <Link href="/" className={seg(!working)} aria-current={!working ? "page" : undefined}>
        <Icon d="M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM4.5 21c.8-4 3.9-6 7.5-6s6.7 2 7.5 6" size={14} width={2.2} />
        {t(["Hire", "Ajiri"] as const)}
      </Link>
      <Link href="/work" className={seg(working)} aria-current={working ? "page" : undefined}>
        <Icon d="M4 7.5h16v13H4zM8 7.5V4h8v3.5M4 12h16" size={14} width={2.2} />
        {t(["Work", "Fanya kazi"] as const)}
        {waiting > 0 && (
          <span
            aria-label={t([`${waiting} waiting`, `${waiting} yanasubiri`] as const)}
            className="grid h-[18px] min-w-[18px] place-items-center rounded-full bg-danger px-1 font-sans text-[10.5px] font-extrabold leading-none text-on-danger"
          >
            {waiting}
          </span>
        )}
      </Link>
    </div>
  );
}

/**
 * A suspended account stays signed in, read-only, so the person can read why,
 * see their jobs and pay for finished work. Taking or posting jobs is refused.
 */
/** Profile or work settings changed on another device: this session follows at once. */
function AccountSync() {
  const { refreshUser } = useSession();
  useSynced(["profile", "worker"], () => void refreshUser());
  return null;
}

function SuspendedBanner({ reason }: { reason: string | null }) {
  const t = useT();
  const { refreshUser } = useSession();
  // Reinstated (or suspended) elsewhere: the banner follows at once.
  useLiveEvent(["account"], () => void refreshUser());
  return (
    <div role="alert" className="mb-6 flex items-start gap-3 rounded-2xl border border-danger/40 bg-danger-soft px-4 py-3">
      <Icon d="M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zM5.6 5.6l12.8 12.8" size={18} width={2.2} className="mt-[1px] flex-none text-danger" />
      <div className="font-sans text-[13.5px] leading-[1.55]">
        <p className="font-extrabold text-danger">{t(["Your account is suspended", "Akaunti yako imesimamishwa"] as const)}</p>
        {reason && <p className="mt-0.5 font-semibold text-ink">{t([`Reason: ${reason}`, `Sababu: ${reason}`] as const)}</p>}
        <p className="mt-1 text-ink2">
          {t([
            "You cannot take or post jobs until KAZI reinstates it. You can still see your jobs and pay for finished work. To appeal, email msaada@kazi.co.tz.",
            "Huwezi kuchukua wala kutuma kazi hadi KAZI iirudishe. Bado unaweza kuona kazi zako na kulipia kazi iliyokamilika. Kukata rufaa, tuma barua pepe msaada@kazi.co.tz.",
          ] as const)}
        </p>
      </div>
    </div>
  );
}

function PendingBanner() {
  const t = useT();
  return (
    <div role="status" className="mb-6 flex items-start gap-3 rounded-2xl border border-accent/50 bg-accent-soft px-4 py-3">
      <Icon d="M12 7.5V12l3 2M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0z" size={18} width={2.2} className="mt-[1px] flex-none text-accent-ink" />
      <p className="font-sans text-[14px] font-semibold text-ink">
        {t([
          "Your registration is being reviewed. You can browse KAZI now; hiring and working open as soon as our team approves you.",
          "Usajili wako unakaguliwa. Unaweza kutazama KAZI sasa; kuajiri na kufanya kazi kutafunguka timu yetu ikikuidhinisha.",
        ] as const)}
      </p>
    </div>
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
  // The home page stays up with the website off: it explains the app and
  // offers the store downloads, with every way in removed (see Landing).
  const home = pathname === "/";
  const blocked = !staff && ((!webOn && !home) || (gate ? !pageOn : false));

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

/** The banner an administrator sets in Settings, shown to everyone. */
function SiteNotice() {
  const [notice, setNotice] = useState<{ message: string; tone: string } | null>(null);
  const [hidden, setHidden] = useState(false);
  useEffect(() => {
    const base = process.env.NEXT_PUBLIC_API_URL ?? "http://127.0.0.1:4000/api/v1";
    fetch(`${base}/platform/notice`)
      .then((r) => (r.ok ? r.json() : null))
      .then(setNotice)
      .catch(() => {});
  }, []);
  if (!notice?.message || hidden) return null;
  const tone =
    notice.tone === "danger" ? "bg-danger text-on-danger" : notice.tone === "warning" ? "bg-accent text-[#2b1d00]" : "bg-brand text-brand-ink";
  return (
    <div role="status" className={`${tone} relative px-10 py-2 text-center font-sans text-[13.5px] font-semibold`}>
      {notice.message}
      <button onClick={() => setHidden(true)} aria-label="Dismiss" className="absolute right-3 top-1/2 -translate-y-1/2 px-2 opacity-80 hover:opacity-100">
        ✕
      </button>
    </div>
  );
}
