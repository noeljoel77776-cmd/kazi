"use client";

import Link from "next/link";
import { useCallback, useEffect, useState } from "react";
import { OfferInbox } from "@/components/Dispatch";
import { BRIEFCASE, CHECK, Icon, PIN, Star } from "@/components/Icon";
import { EarningsPanel } from "@/components/EarningsPanel";
import { JobCard } from "@/components/JobCard";
import { WorkProfileEditor } from "@/components/WorkProfileEditor";
import { EmptyState, PageHeader, PrimaryButton } from "@/components/ui";
import { api, ApiError } from "@/lib/api";
import { serviceName } from "@/lib/labels";
import { useSession, useT } from "@/lib/session";
import type { Address, Job, Service, Worker } from "@/lib/types";
import { useSynced } from "@/lib/live";

/**
 * Working on KAZI: become a worker, or run your work day.
 *
 * Reached from the Hire / Work switch in the header, so any account can move
 * between hiring and working. Both sides need an approved registration — the
 * API refuses otherwise, and this page says so before anyone fills in a form.
 */
export default function WorkPage() {
  const t = useT();
  const { user, isAgent, isAdmin, refreshUser } = useSession();
  const [worker, setWorker] = useState<Worker | null | undefined>(undefined);

  const load = useCallback(async () => {
    setWorker(await api.myWorker().catch(() => null));
  }, []);

  useEffect(() => {
    void load();
  }, [load]);
  useSynced(["worker", "profile"], () => void load());

  if (!user || worker === undefined) {
    return <div className="kz-shimmer h-72 rounded-3xl" />;
  }

  const verified = isAgent || isAdmin || user.identity_status === "approved";

  if (!verified) {
    return (
      <div className="flex flex-col gap-8">
        <PageHeader title={t(["Work on KAZI", "Fanya kazi KAZI"] as const)} />
        <EmptyState
          icon="M12 7.5V12l3 2M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0z"
          title={t(["Working opens once you're verified", "Kazi itafunguka ukithibitishwa"] as const)}
          body={t([
            "Our team is reviewing your registration. As soon as you're approved you can set up your worker profile and start taking jobs.",
            "Timu yetu inakagua usajili wako. Ukiidhinishwa utaweza kuweka wasifu wa mfanyakazi na kuanza kupokea kazi.",
          ] as const)}
        />
      </div>
    );
  }

  return worker ? (
    <Dashboard worker={worker} onChange={setWorker} />
  ) : (
    <BecomeWorker
      onDone={async (w) => {
        setWorker(w);
        await refreshUser();
      }}
    />
  );
}

/* -------------------------------------------------------------------------- */

function BecomeWorker({ onDone }: { onDone: (w: Worker) => void }) {
  const t = useT();
  const { lang } = useSession();
  const [services, setServices] = useState<Service[]>([]);
  const [home, setHome] = useState<Address | null>(null);
  const [picked, setPicked] = useState<string[]>([]);
  const [headline, setHeadline] = useState("");
  const [bio, setBio] = useState("");
  const [radius, setRadius] = useState(10);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    void api.services().then(setServices).catch(() => {});
    void api
      .addresses()
      .then((rows) => setHome(rows.find((a) => a.is_default) ?? rows[0] ?? null))
      .catch(() => {});
  }, []);

  const toggle = (slug: string) =>
    setPicked((p) => (p.includes(slug) ? p.filter((s) => s !== slug) : [...p, slug]));

  async function submit() {
    if (!home) return;
    setBusy(true);
    setError(null);
    try {
      const w = await api.saveWorkerProfile({
        headline: headline.trim(),
        bio: bio.trim() || undefined,
        base_lat: home.lat,
        base_lng: home.lng,
        service_radius_km: radius,
        service_slugs: picked,
      });
      onDone(w);
    } catch (err) {
      setError(err instanceof ApiError ? err.message : t(["Could not save your profile.", "Imeshindwa kuhifadhi wasifu."] as const));
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="mx-auto flex max-w-2xl flex-col gap-8">
      <PageHeader
        title={t(["Become a worker", "Kuwa mfanyakazi"] as const)}
        subtitle={t([
          "Tell customers what you do. Jobs near you are sent straight to your phone — no fee to join, and 92% of every job is yours.",
          "Waambie wateja unachofanya. Kazi za karibu zinakuja moja kwa moja — hakuna ada ya kujiunga, na 92% ya kila kazi ni yako.",
        ] as const)}
      />
      {/* Said before they sign up, not discovered after: the account changes side. */}
      <p className="-mt-4 rounded-2xl border border-accent/40 bg-accent-soft px-4 py-3 font-sans text-[13.5px] font-semibold leading-[1.5] text-accent-ink">
        {t([
          "A worker account takes jobs and cannot post them. To hire someone yourself, use a separate customer account.",
          "Akaunti ya fundi hupokea kazi na haiwezi kutuma kazi. Ili kuajiri mwenyewe, tumia akaunti nyingine ya mteja.",
        ] as const)}
      </p>

      <section className="rounded-3xl border border-line bg-surface p-6 shadow-[var(--shadow)] sm:p-8">
        <h2 className="font-sans text-[17px] font-bold text-ink">{t(["What services do you offer?", "Unatoa huduma gani?"] as const)}</h2>
        <div className="mt-4 flex flex-wrap gap-2">
          {services.map((s) => {
            const on = picked.includes(s.slug);
            return (
              <button
                key={s.id}
                onClick={() => toggle(s.slug)}
                aria-pressed={on}
                className={`flex items-center gap-2 rounded-full border-[1.5px] px-4 py-2 font-sans text-[14px] font-semibold transition-colors ${
                  on ? "border-brand bg-brand text-brand-ink" : "border-line bg-surface text-ink2 hover:border-brand"
                }`}
              >
                <Icon d={on ? CHECK : s.icon_path} size={15} width={on ? 2.8 : 2} />
                {serviceName(s, lang)}
              </button>
            );
          })}
        </div>

        <label className="mt-7 block">
          <span className="mb-2 block font-sans text-[13px] font-bold text-ink">{t(["Headline", "Kichwa"] as const)}</span>
          <input
            value={headline}
            onChange={(e) => setHeadline(e.target.value)}
            maxLength={160}
            placeholder={t(["e.g. Plumber with 8 years' experience", "mf. Fundi bomba mwenye uzoefu wa miaka 8"] as const)}
            className="kz-input"
          />
        </label>

        <label className="mt-5 block">
          <span className="mb-2 block font-sans text-[13px] font-bold text-ink">{t(["About you (optional)", "Kuhusu wewe (si lazima)"] as const)}</span>
          <textarea value={bio} onChange={(e) => setBio(e.target.value)} rows={3} className="kz-input min-h-[96px] py-3" />
        </label>

        <div className="mt-6">
          <div className="flex items-baseline justify-between">
            <span className="font-sans text-[13px] font-bold text-ink">{t(["How far will you travel?", "Utasafiri umbali gani?"] as const)}</span>
            <span className="font-sans text-[14px] font-extrabold text-brand">{radius} km</span>
          </div>
          <input type="range" min={1} max={50} value={radius} onChange={(e) => setRadius(Number(e.target.value))} className="mt-3 w-full accent-[var(--brand)]" />
        </div>

        <div className="mt-6 flex items-start gap-3 rounded-2xl bg-surface2 p-4">
          <Icon d={PIN} size={18} width={2.2} className="mt-[2px] flex-none text-brand" />
          <div>
            <p className="font-sans text-[14px] font-bold text-ink">{t(["You'll work from your registered home", "Utafanya kazi kutoka nyumbani ulipojisajili"] as const)}</p>
            <p className="font-sans text-[13px] font-medium text-ink2">{home ? home.line1 : t(["Loading…", "Inapakia…"] as const)}</p>
          </div>
        </div>

        {error && (
          <p role="alert" className="mt-5 rounded-xl border border-danger/40 bg-danger-soft p-3 font-sans text-[13.5px] font-semibold text-danger">
            {error}
          </p>
        )}

        <PrimaryButton className="mt-7" disabled={busy || !home || picked.length === 0 || headline.trim().length < 3} onClick={() => void submit()}>
          {busy ? t(["Saving…", "Inahifadhi…"] as const) : t(["Start working on KAZI", "Anza kufanya kazi KAZI"] as const)}
        </PrimaryButton>
      </section>
    </div>
  );
}

/* -------------------------------------------------------------------------- */

function Dashboard({ worker, onChange }: { worker: Worker; onChange: (w: Worker) => void }) {
  const t = useT();
  const { lang } = useSession();
  const [open, setOpen] = useState<Job[] | null>(null);
  const [mine, setMine] = useState<Job[]>([]);
  const [switching, setSwitching] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const loadJobs = useCallback(() => {
    void api.openJobs().then(setOpen).catch(() => setOpen([]));
    void api.jobs("worker", true).then(setMine).catch(() => {});
  }, []);

  useEffect(loadJobs, [loadJobs]);

  const available = worker.availability === "available";

  async function toggle() {
    setSwitching(true);
    setError(null);
    try {
      onChange(await api.setAvailability(available ? "offline" : "available"));
    } catch (err) {
      setError(err instanceof ApiError ? err.message : "Could not change availability");
    } finally {
      setSwitching(false);
    }
  }

  return (
    <div className="flex flex-col gap-8">
      <PageHeader
        title={t(["Work dashboard", "Dashibodi ya kazi"] as const)}
        subtitle={worker.headline}
        actions={
          <Link href="/account" className="kz-btn kz-btn-secondary">
            {t(["Prices & verification", "Bei na uthibitisho"] as const)}
          </Link>
        }
      />

      {/* Availability */}
      <section
        className={`flex flex-col gap-5 rounded-3xl border p-6 sm:flex-row sm:items-center sm:justify-between sm:p-8 ${
          available ? "border-brand/40 bg-brand-soft" : "border-line bg-surface"
        }`}
      >
        <div className="flex items-center gap-4">
          <span className={`relative grid h-14 w-14 flex-none place-items-center rounded-2xl ${available ? "bg-brand text-brand-ink" : "bg-surface2 text-ink3"}`}>
            <Icon d={BRIEFCASE} size={24} width={2} />
          </span>
          <div>
            <p className="font-sans text-[18px] font-bold text-ink">
              {available ? t(["You're available for jobs", "Uko tayari kupokea kazi"] as const) : t(["You're offline", "Hauko kazini"] as const)}
            </p>
            <p className="font-sans text-[14px] font-medium text-ink2">
              {available
                ? t(["Customers near you can send you work right now.", "Wateja wa karibu wanaweza kukutumia kazi sasa."] as const)
                : t(["Turn on to start receiving job offers.", "Washa kuanza kupokea ofa za kazi."] as const)}
            </p>
          </div>
        </div>
        <button
          onClick={() => void toggle()}
          disabled={switching}
          role="switch"
          aria-checked={available}
          className={`kz-btn kz-btn-lg ${available ? "kz-btn-secondary" : "kz-btn-primary"}`}
        >
          {available ? t(["Go offline", "Zima"] as const) : t(["Go available", "Washa"] as const)}
        </button>
      </section>
      {error && <p className="font-sans text-[13.5px] font-semibold text-danger">{error}</p>}

      {/* Stats */}
      <dl className="grid grid-cols-2 gap-3 sm:grid-cols-4">
        {(
          [
            [<span key="r" className="flex items-center gap-2"><Star size={18} />{worker.rating_count ? worker.rating.toFixed(1) : "—"}</span>, ["Rating", "Nyota"]],
            [String(worker.completed_jobs), ["Jobs done", "Kazi zilizokamilika"]],
            [String(mine.length), ["Active jobs", "Kazi zinazoendelea"]],
            [String(worker.skills.length), ["Services", "Huduma"]],
          ] as const
        ).map(([v, l]) => (
          <div key={l[0]} className="rounded-2xl border border-line bg-surface p-5">
            <dt className="font-display text-[26px] font-extrabold tracking-[-0.03em] text-ink">{v}</dt>
            <dd className="mt-1 font-sans text-[13px] font-semibold text-ink2">{t(l)}</dd>
          </div>
        ))}
      </dl>

      <WorkProfileEditor worker={worker} onChange={onChange} />

      <OfferInbox
        onChanged={loadJobs}
        idle={
          <section id="requests" className="flex scroll-mt-24 items-center gap-4 rounded-3xl border border-dashed border-line bg-surface p-6">
            <span className="grid h-12 w-12 flex-none place-items-center rounded-2xl bg-surface2 text-ink3">
              <Icon d={BRIEFCASE} size={22} width={2} />
            </span>
            <div>
              <p className="font-sans text-[16px] font-bold text-ink">{t(["No requests right now", "Hakuna maombi sasa"] as const)}</p>
              <p className="mt-[2px] font-sans text-[14px] font-medium text-ink2">
                {available
                  ? t([
                      "When a customer hires you, the request appears here and wherever you are on KAZI. You choose to accept or decline.",
                      "Mteja akikuajiri, ombi litaonekana hapa na popote ulipo KAZI. Wewe ndiye unaamua kukubali au kukataa.",
                    ] as const)
                  : t(["Go available so customers can send you requests.", "Washa ili wateja waweze kukutumia maombi."] as const)}
              </p>
            </div>
          </section>
        }
      />

      <EarningsPanel />

      {mine.length > 0 && (
        <section>
          <h2 className="mb-4 font-display text-[21px] font-bold tracking-[-0.025em]">{t(["Your active jobs", "Kazi zako zinazoendelea"] as const)}</h2>
          <div className="grid gap-3 sm:grid-cols-2">
            {mine.map((j) => (
              <JobCard key={j.id} job={j} lang={lang} />
            ))}
          </div>
        </section>
      )}

      <section>
        <h2 className="mb-4 font-display text-[21px] font-bold tracking-[-0.025em]">{t(["Open jobs near you", "Kazi zilizo wazi karibu nawe"] as const)}</h2>
        {open === null ? (
          <div className="kz-shimmer h-32 rounded-2xl" />
        ) : open.length === 0 ? (
          <EmptyState
            icon={BRIEFCASE}
            title={t(["No open jobs right now", "Hakuna kazi zilizo wazi sasa"] as const)}
            body={t(["New jobs in your services will appear here. Stay available to get offers first.", "Kazi mpya za huduma zako zitaonekana hapa. Kaa tayari kupata ofa kwanza."] as const)}
          />
        ) : (
          <div className="grid gap-3 sm:grid-cols-2">
            {open.map((j) => (
              <JobCard key={j.id} job={j} lang={lang} />
            ))}
          </div>
        )}
      </section>
    </div>
  );
}
