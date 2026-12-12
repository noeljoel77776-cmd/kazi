"use client";

import { usePathname, useRouter, useSearchParams } from "next/navigation";
import { Suspense, useCallback, useEffect, useState } from "react";
import { admin } from "./adminApi";
import { Catalog } from "./Catalog";
import { Jobs } from "./Jobs";
import { FilterBar, FlashProvider, Pick, Search, SectionHead } from "./kit";
import { Money } from "./Money";
import { Activity, Broadcast, Settings, Staff } from "./Operations";
import { Overview } from "./Overview";
import { People, PersonDrawer } from "./People";
import { Plans } from "./Plans";
import { Fulfil } from "./Fulfil";
import { Safety } from "./Safety";
import { Trust } from "./Trust";
import { Workers } from "./Workers";
import { Icon } from "@/components/Icon";
import { RegistrationQueue } from "@/components/RegistrationQueue";
import { useLiveEvent } from "@/lib/live";
import { useSession, useT } from "@/lib/session";

/**
 * The staff console, shared by administrators (`/admin`) and agents (`/agent`).
 *
 * One screen per kind of work, chosen in the sidebar and kept in the address
 * (`?s=jobs`), so a link to "the payouts screen" can be shared and the back
 * button behaves. Agents get the sections marked `agent`: the queues of
 * people and reports, not the money, the catalogue or the settings — the API
 * enforces the same split.
 */

const SECTIONS = [
  { key: "overview", agent: false, label: ["Overview", "Muhtasari"], d: "M4 20h16M6 16V9M12 16V5M18 16v-4", badge: null },
  { key: "safety", agent: true, label: ["Safety", "Usalama wa haraka"], d: "M12 9v4m0 3h.01M10.3 3.9 2.6 17.2A2 2 0 0 0 4.3 20h15.4a2 2 0 0 0 1.7-2.8L13.7 3.9a2 2 0 0 0-3.4 0z", badge: "sos" },
  { key: "fulfil", agent: true, label: ["Take jobs", "Chukua kazi"], d: "M4 7.5h16v13H4zM8 7.5V4h8v3.5M12 11v6M9 14h6", badge: null },
  { key: "registrations", agent: true, label: ["Registrations", "Usajili"], d: "M9 12l2 2 4-4M12 3 4.5 6v5.5c0 4.6 3.2 8.4 7.5 9.5 4.3-1.1 7.5-4.9 7.5-9.5V6L12 3z", badge: "registrations" },
  { key: "users", agent: false, label: ["Users", "Watumiaji"], d: "M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM4.5 21c.8-4 3.9-6 7.5-6s6.7 2 7.5 6", badge: null },
  { key: "workers", agent: false, label: ["Workers", "Wafanyakazi"], d: "M4 7.5h16v13H4zM8 7.5V4h8v3.5M4 12h16", badge: null },
  { key: "jobs", agent: false, label: ["Jobs", "Kazi"], d: "M4 7.5h16v13H4zM8 7.5V4h8v3.5M9 13h6", badge: "stuck_jobs" },
  { key: "money", agent: false, label: ["Payments & payouts", "Malipo"], d: "M2.5 7h19v10h-19zM15 12a3 3 0 1 1-6 0 3 3 0 0 1 6 0z", badge: "payouts" },
  { key: "trust", agent: true, label: ["Trust & safety", "Usalama"], d: "M12 3 4.5 6v5.5c0 4.6 3.2 8.4 7.5 9.5 4.3-1.1 7.5-4.9 7.5-9.5V6L12 3z", badge: "trust" },
  { key: "plans", agent: false, label: ["Subscriptions", "Usajili wa mipango"], d: "M12 3l2.6 5.3 5.9.9-4.3 4.1 1 5.8L12 16.4 6.8 19.1l1-5.8L3.5 9.2l5.9-.9z", badge: null },
  { key: "catalog", agent: false, label: ["Services & prices", "Huduma na bei"], d: "M3.5 7.5 12 3l8.5 4.5v9L12 21l-8.5-4.5zM3.5 7.5 12 12l8.5-4.5M12 12v9", badge: null },
  { key: "broadcast", agent: false, label: ["Announcements", "Matangazo"], d: "M4 10v4h3l6 4V6L7 10H4zM16.5 8.5a5 5 0 0 1 0 7", badge: null },
  { key: "settings", agent: false, label: ["Settings", "Mipangilio"], d: "M4 7h10M18 7h2M4 17h4M12 17h8M14 4.5v5M8 14.5v5", badge: null },
  { key: "staff", agent: false, label: ["Staff", "Wafanyakazi wa KAZI"], d: "M16 11a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM8 11a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM2.5 20c.6-3 2.8-4.5 5.5-4.5s4.9 1.5 5.5 4.5M13.5 16c.7-.4 1.6-.5 2.5-.5 2.7 0 4.9 1.5 5.5 4.5", badge: null },
  { key: "activity", agent: false, label: ["Activity log", "Kumbukumbu"], d: "M12 7.5V12l3 2M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0z", badge: null },
] as const;
type Key = (typeof SECTIONS)[number]["key"];

export type StaffRole = "admin" | "agent";

export function StaffConsole({ role }: { role: StaffRole }) {
  return (
    <Suspense fallback={null}>
      <FlashProvider>
        <Console role={role} />
      </FlashProvider>
    </Suspense>
  );
}

function Console({ role }: { role: StaffRole }) {
  const t = useT();
  const { isAdmin, isAgent, loading } = useSession();
  const router = useRouter();
  const pathname = usePathname();
  const params = useSearchParams();
  const sections = role === "admin" ? SECTIONS : SECTIONS.filter((s) => s.agent);
  const allowed = role === "admin" ? isAdmin : isAgent || isAdmin;
  const section = (sections.some((s) => s.key === params.get("s")) ? params.get("s") : sections[0].key) as Key;
  const [counts, setCounts] = useState<Record<string, number>>({});

  const go = useCallback(
    (key: string, extra?: Record<string, string>) => {
      const q = new URLSearchParams({ s: key, ...(extra ?? {}) });
      router.push(`${pathname}?${q.toString()}`);
      window.scrollTo({ top: 0 });
    },
    [router, pathname],
  );

  // The badges in the sidebar: how much is waiting in each queue.
  useEffect(() => {
    if (!allowed) return;
    const load = () =>
      void admin
        .queues()
        .then((q) =>
          setCounts({
            ...q,
            trust: q.disputes + q.complaints + q.flagged_reviews + q.fraud_alerts + q.worker_verifications,
          }),
        )
        .catch(() => {});
    load();
    const id = setInterval(load, 30_000);
    const onSafety = () => load();
    window.addEventListener("kazi:safety", onSafety);
    return () => {
      clearInterval(id);
      window.removeEventListener("kazi:safety", onSafety);
    };
  }, [allowed, section]);
  // An SOS raised, taken on or closed: the badge and the banner change now.
  useLiveEvent(["safety"], () => window.dispatchEvent(new Event("kazi:safety")));
  const [person, setPerson] = useState<string | null>(null);

  if (loading) return null;
  if (!allowed) {
    return (
      <div className="mx-auto max-w-md py-20 text-center">
        <h1 className="font-display text-[24px] font-extrabold text-ink">{t(role === "admin" ? (["Administrators only", "Wasimamizi pekee"] as const) : (["KAZI staff only", "Wafanyakazi wa KAZI pekee"] as const))}</h1>
        <p className="mt-2 font-sans text-[14px] text-ink2">{t(["This console is for KAZI staff.", "Ukurasa huu ni wa wafanyakazi wa KAZI."] as const)}</p>
      </div>
    );
  }

  return (
    <div className="lg:grid lg:grid-cols-[230px_minmax(0,1fr)] lg:gap-8">
      {/* Sidebar on desktop, a scrolling strip on phones */}
      <aside className="-mx-4 mb-6 lg:sticky lg:top-[88px] lg:mx-0 lg:mb-0 lg:self-start">
        <p className="mb-3 hidden px-3 font-sans text-[11.5px] font-bold uppercase tracking-[0.1em] text-ink3 lg:block">
          {t(role === "admin" ? (["Admin console", "Uongozi"] as const) : (["Agent console", "Kazi za afisa"] as const))}
        </p>
        <nav aria-label="Admin sections" className="flex gap-1 overflow-x-auto px-4 pb-1 lg:flex-col lg:overflow-visible lg:px-0">
          {sections.map((s) => {
            const on = s.key === section;
            const n = s.badge ? counts[s.badge] ?? 0 : 0;
            return (
              <button
                key={s.key}
                onClick={() => go(s.key)}
                aria-current={on ? "page" : undefined}
                ref={on ? (el) => el?.scrollIntoView({ block: "nearest", inline: "center" }) : undefined}
                className={`flex flex-none items-center gap-3 whitespace-nowrap rounded-xl px-3 py-[10px] text-left font-sans text-[14px] font-semibold transition-colors ${
                  on ? "bg-brand text-brand-ink shadow-[var(--shadowSm)]" : "text-ink2 hover:bg-surface2 hover:text-ink"
                }`}
              >
                <Icon d={s.d} size={17} width={on ? 2.4 : 2} />
                <span className="flex-1">{t(s.label)}</span>
                {n > 0 && (
                  <span className={`grid h-5 min-w-5 place-items-center rounded-full px-[6px] text-[11px] font-extrabold ${on ? "bg-brand-ink text-brand" : "bg-danger text-on-danger"}`}>
                    {n}
                  </span>
                )}
              </button>
            );
          })}
        </nav>
      </aside>

      <div className="min-w-0">
        {/* An SOS nobody has taken on is the most important thing on any screen. */}
        {(counts.sos ?? 0) > 0 && section !== "safety" && (
          <button
            onClick={() => go("safety")}
            className="mb-5 flex w-full items-center gap-3 rounded-2xl bg-danger px-5 py-4 text-left text-on-danger shadow-[var(--shadowSm)]"
          >
            <span className="h-3 w-3 flex-none animate-pulse rounded-full bg-white" aria-hidden />
            <span className="flex-1 font-sans text-[15px] font-extrabold">
              {counts.sos === 1 ? "Someone on a job pressed SOS" : `${counts.sos} people on jobs pressed SOS`} — nobody is handling it yet
            </span>
            <span className="font-sans text-[14px] font-bold underline">Open the safety desk →</span>
          </button>
        )}
        {section === "safety" && (
          <>
            <Safety onPerson={role === "admin" ? setPerson : undefined} />
            {role === "admin" && <PersonDrawer id={person} onClose={() => setPerson(null)} />}
          </>
        )}
        {section === "fulfil" && <Fulfil />}
        {section === "overview" && <Overview go={go} />}
        {section === "registrations" && <Registrations />}
        {section === "users" && <People initialQuery={params.get("q") ?? ""} open={params.get("open") ?? undefined} />}
        {section === "workers" && <Workers />}
        {section === "jobs" && <Jobs key={`${params.get("status")}-${params.get("stuck")}`} initialStatus={params.get("status") ?? ""} initialStuck={params.get("stuck") === "1"} />}
        {section === "money" && <Money />}
        {section === "trust" && <Trust role={role} />}
        {section === "plans" && <Plans />}
        {section === "catalog" && <Catalog />}
        {section === "broadcast" && <Broadcast />}
        {section === "settings" && <Settings />}
        {section === "staff" && <Staff />}
        {section === "activity" && <Activity />}
      </div>
    </div>
  );
}

/** New accounts' citizenship document and home, waiting for a decision — and the decisions already made. */
function Registrations() {
  const [status, setStatus] = useState<"pending" | "approved" | "rejected">("pending");
  const [q, setQ] = useState("");
  return (
    <div>
      <SectionHead
        title="Registrations"
        subtitle="Nobody can hire or work until their citizenship document and home location are approved here. Check the document, the pin, and how far the pin is from where their phone was."
      />
      <FilterBar>
        <Search value={q} onChange={setQ} placeholder="Search name, phone, place or document number" />
        <Pick label="Status" value={status} onChange={setStatus} options={[["pending", "Waiting for review"], ["approved", "Approved"], ["rejected", "Rejected"]]} />
      </FilterBar>
      <RegistrationQueue bare status={status} query={q} />
    </div>
  );
}
