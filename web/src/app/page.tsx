"use client";

import dynamic from "next/dynamic";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { PaymentDue, useSpending } from "@/components/SpendingPanel";
import { foldTeams, JobOrTeam } from "@/components/TeamCard";
import { useCallback, useEffect, useState } from "react";
import { Icon, SEARCH } from "@/components/Icon";
import { JobCard } from "@/components/JobCard";
import { Landing } from "@/components/Landing";
import { WorkerCard } from "@/components/WorkerCard";
import { YourDesk } from "@/components/YourDesk";
import { api } from "@/lib/api";
import { saveDraft } from "@/lib/draft";
import { C } from "@/lib/copy";
import { tsh } from "@/lib/domain";
import { serviceName } from "@/lib/labels";
import { useCustomerLocation } from "@/lib/location";
import { useSession, useT } from "@/lib/session";
import type { Job, Service, Worker } from "@/lib/types";

const LiveMap = dynamic(() => import("@/components/landing/LandingMaps").then((m) => m.LiveMap), {
  ssr: false,
  loading: () => <div className="h-full w-full bg-surface2" />,
});

export default function HomePage() {
  const { user, lang, loading, isWorker } = useSession();
  const { coords, ready: locationReady } = useCustomerLocation();
  const t = useT();

  const [services, setServices] = useState<Service[]>([]);
  const [nearby, setNearby] = useState<Worker[]>([]);
  const [allNearby, setAllNearby] = useState<Worker[]>([]);
  const [ask, setAsk] = useState("");
  const router = useRouter();
  const [active, setActive] = useState<Job[]>([]);
  const [unreachable, setUnreachable] = useState(false);
  const spending = useSpending(!!user && !isWorker);

  const load = useCallback(async () => {
    if (!user || !locationReady) return;
    // Without this catch a stopped API rejects inside the effect, so the page
    // renders bare headings over empty grids and throws into the dev overlay.
    try {
      const [svc, jobs] = await Promise.all([
        api.services(),
        api.jobs("customer", true),
      ]);
      setServices(svc);
      setActive(jobs);
      setUnreachable(false);

      const workers = await api
        .workers({ lat: coords.lat, lng: coords.lng })
        .catch(() => []);
      setNearby(workers.slice(0, 3));
      setAllNearby(workers);
    } catch {
      setUnreachable(true);
    }
  }, [user, coords, locationReady]);

  useEffect(() => {
    void load();
  }, [load]);

  if (loading) return <Skeleton />;
  if (!user) return <Landing />;

  return (
    <div className="flex flex-col gap-10">
      <section className="relative overflow-hidden rounded-[28px] border border-line bg-surface shadow-[var(--shadow)]">
        <div className="absolute inset-0 md:left-[40%]">
          <LiveMap
            points={allNearby
              .filter((w) => w.availability === "available")
              .map((w, i) => ({
                id: w.id,
                lat: w.lat,
                lng: w.lng,
                label: w.headline,
                tag: i < 3 && w.skills[0] ? `${w.name.split(" ")[0]} · ${w.skills[0].name_en}` : undefined,
              }))}
            center={[coords.lat, coords.lng + 0.006]}
            zoom={15}
          />
        </div>
        <div aria-hidden className="pointer-events-none absolute inset-0 bg-[linear-gradient(90deg,var(--surface)_0%,var(--surface)_40%,color-mix(in_srgb,var(--surface)_70%,transparent)_56%,transparent_80%)] max-md:bg-[color-mix(in_srgb,var(--surface)_90%,transparent)]" />

        <div className="relative max-w-xl p-6 sm:p-10">
          <p className="font-sans text-[14px] font-semibold text-ink3">{t(greeting())}</p>
          <h1 className="mt-1 font-display text-[32px] font-extrabold leading-[1.1] tracking-[-0.035em] text-ink sm:text-[42px]">
            {t(["Hello", "Habari"] as const)}, {user.full_name.split(" ")[0]}
          </h1>
          <p className="mt-3 font-sans text-[16px] font-medium text-ink2">
            {t(["What needs doing today?", "Nini kifanyike leo?"] as const)}{" "}
            <span className="font-semibold text-brand">
              {allNearby.filter((w) => w.availability === "available").length}{" "}
              {t(["workers are free near you.", "wafanyakazi wako huru karibu nawe."] as const)}
            </span>
          </p>

          <form
            onSubmit={(e) => {
              e.preventDefault();
              if (ask.trim()) saveDraft(ask.trim());
              router.push("/jobs/new");
            }}
            className="mt-6 flex items-center gap-2 rounded-2xl border border-line bg-surface p-2 shadow-[var(--shadow)] transition-[border-color,box-shadow] focus-within:border-brand focus-within:shadow-[var(--shadow),var(--ring)]"
          >
            <Icon d={SEARCH} size={19} width={2.3} className="ml-3 flex-none text-ink3" />
            <input
              value={ask}
              onChange={(e) => setAsk(e.target.value)}
              placeholder={t(["Describe the job in your own words…", "Eleza kazi kwa maneno yako…"] as const)}
              aria-label={t(["Describe the job", "Eleza kazi"] as const)}
              className="min-w-0 flex-1 bg-transparent py-3 font-sans text-[15.5px] font-medium text-ink outline-none placeholder:text-ink3"
            />
            <button
              type="submit"
              className="kz-btn kz-btn-primary min-h-[48px] rounded-xl px-5"
            >
              <span className="hidden sm:inline">{t(["Get a price", "Pata bei"] as const)}</span>
              <Icon d="M5 12h13M13 6l6 6-6 6" size={17} width={2.4} />
            </button>
          </form>

          {services.length > 0 && (
            <div className="mt-4 flex flex-wrap gap-2">
              {services.slice(0, 5).map((s) => (
                <Link
                  key={s.id}
                  href={`/jobs/new?service=${s.slug}`}
                  className="flex items-center gap-[7px] rounded-full border border-line bg-surface px-3 py-[7px] font-sans text-[13px] font-semibold text-ink2 no-underline transition-colors hover:border-brand hover:text-brand hover:no-underline"
                >
                  <Icon d={s.icon_path} size={14} width={2} />
                  {serviceName(s, lang)}
                </Link>
              ))}
            </div>
          )}
        </div>
      </section>

      {user.intent === "work" && !isWorker && user.identity_status === "approved" && (
        <Link
          href="/work"
          className="kz-lift flex items-center gap-4 rounded-2xl border border-brand/40 bg-brand-soft p-5 no-underline hover:no-underline"
        >
          <span className="grid h-12 w-12 flex-none place-items-center rounded-xl bg-brand text-brand-ink">
            <Icon d="M4 7.5h16v13H4zM8 7.5V4h8v3.5M4 12h16" size={22} width={2} />
          </span>
          <span className="min-w-0 flex-1">
            <span className="block font-sans text-[16px] font-bold text-ink">
              {t(["You're verified — set up your worker profile", "Umethibitishwa — weka wasifu wako wa mfanyakazi"] as const)}
            </span>
            <span className="block font-sans text-[14px] font-medium text-ink2">
              {t(["Pick your services and start getting jobs near you.", "Chagua huduma zako na uanze kupata kazi karibu nawe."] as const)}
            </span>
          </span>
          <Icon d="M5 12h13M13 6l6 6-6 6" size={18} width={2.4} className="flex-none text-brand" />
        </Link>
      )}

      {unreachable && (
        <p
          role="status"
          className="rounded-2xl border border-danger/30 bg-danger-soft px-4 py-3 font-sans text-[13.5px] font-semibold text-danger"
        >
          {t([
            "Cannot reach KAZI right now. Check your connection and pull to refresh.",
            "Imeshindwa kufikia KAZI kwa sasa. Angalia mtandao na ujaribu tena.",
          ] as const)}
        </p>
      )}

      <YourDesk />


      {/* Finished work still to pay for: the worker is waiting on it. */}
      <PaymentDue spending={spending} />

      {active.length > 0 && (
        <section>
          <SectionHeading
            title={t(["Active jobs", "Kazi zinazoendelea"] as const)}
            action={
              <Link href="/jobs" className="font-sans text-[13.5px] font-bold text-brand">
                {t(["View all", "Zote"] as const)}
              </Link>
            }
          />
          <div className="grid gap-3 sm:grid-cols-2">
            {foldTeams(active).map((item) => (
              <JobOrTeam key={Array.isArray(item) ? item[0].group_id! : item.id} item={item} lang={lang} />
            ))}
          </div>
        </section>
      )}


      {services.length > 0 && (
      <section>
        <SectionHeading
          title={t(C.popularServices)}
          action={
            <Link href="/jobs/new" className="font-sans text-[13.5px] font-bold text-brand">
              {t(["All services", "Huduma zote"] as const)}
            </Link>
          }
        />
        <div className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-5">
          {services.slice(0, 10).map((s) => (
            <Link
              key={s.id}
              href={`/workers?service=${s.slug}&view=map`}
              className="kz-lift group flex flex-col gap-3 rounded-2xl border border-line bg-surface p-4 no-underline hover:no-underline"
            >
              <span className="grid h-11 w-11 place-items-center rounded-[13px] bg-brand-soft text-brand transition-colors group-hover:bg-brand group-hover:text-brand-ink">
                <Icon d={s.icon_path} />
              </span>
              <span>
                <span className="block font-sans text-[14px] font-bold leading-tight text-ink">
                  {serviceName(s, lang)}
                </span>
                <span className="mt-1 block font-sans text-[12px] font-semibold text-ink3">
                  {t([`from ${tsh(s.base_price)}`, `kutoka ${tsh(s.base_price)}`] as const)}
                </span>
              </span>
            </Link>
          ))}
        </div>
      </section>
      )}

      <section>
        <SectionHeading
          title={t(C.nearbyWorkers)}
          action={
            <Link href="/workers" className="font-sans text-[13.5px] font-bold text-brand">
              {t(["See all", "Zote"] as const)}
            </Link>
          }
        />
        <div className="grid gap-x-5 gap-y-6 pt-2 sm:grid-cols-2 lg:grid-cols-3">
          {nearby.map((w, i) => (
            <WorkerCard key={w.id} worker={w} featured={i === 0} />
          ))}
          {nearby.length === 0 && (
            <p className="font-sans text-sm text-ink3">
              {t(["No workers available right now.", "Hakuna wafanyakazi kwa sasa."] as const)}
            </p>
          )}
        </div>
      </section>
    </div>
  );
}

function greeting() {
  const h = new Date().getHours();
  if (h < 12) return ["Good morning", "Habari za asubuhi"] as const;
  if (h < 17) return ["Good afternoon", "Habari za mchana"] as const;
  return ["Good evening", "Habari za jioni"] as const;
}

function SectionHeading({ title, action }: { title: string; action?: React.ReactNode }) {
  return (
    <div className="mb-4 flex items-baseline justify-between gap-4">
      <h2 className="font-display text-[21px] font-bold tracking-[-0.025em] text-ink">{title}</h2>
      {action}
    </div>
  );
}

function Skeleton() {
  return (
    <div className="flex flex-col gap-6 py-2">
      <div className="kz-shimmer h-[240px] rounded-[28px]" />
      <div className="kz-shimmer h-40 rounded-[28px]" />
    </div>
  );
}
