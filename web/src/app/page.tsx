"use client";

import Link from "next/link";
import { useCallback, useEffect, useState } from "react";
import { Icon, SEARCH, Sparkle } from "@/components/Icon";
import { Card, InverseButton, PrimaryButton } from "@/components/ui";
import { Faq } from "@/components/Faq";
import { Partners } from "@/components/Partners";
import { WorkerCard } from "@/components/WorkerCard";
import { api } from "@/lib/api";
import { C } from "@/lib/copy";
import { tsh } from "@/lib/domain";
import { serviceName, STATUS_LABEL, statusTone } from "@/lib/labels";
import { useCustomerLocation } from "@/lib/location";
import { useSession, useT } from "@/lib/session";
import type { Job, Service, Worker } from "@/lib/types";

export default function HomePage() {
  const { user, lang, loading } = useSession();
  const { coords, ready: locationReady } = useCustomerLocation();
  const t = useT();

  const [services, setServices] = useState<Service[]>([]);
  const [nearby, setNearby] = useState<Worker[]>([]);
  const [active, setActive] = useState<Job[]>([]);
  const [unreachable, setUnreachable] = useState(false);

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
    <div className="flex flex-col gap-6">
      <header>
        <h1 className="font-display text-2xl font-bold tracking-[-0.02em] sm:text-3xl">
          {t(["Hello", "Habari"] as const)}, {user.full_name.split(" ")[0]}
        </h1>
      </header>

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

      <Link
        href="/jobs/new"
        className="flex min-h-[60px] items-center gap-3 rounded-[18px] border-[1.5px] border-line bg-surface px-[18px] no-underline shadow-[var(--shadow)] hover:border-brand"
      >
        <Icon d={SEARCH} size={20} width={2.4} color="var(--brand)" />
        <span className="font-sans text-[15.5px] font-semibold text-ink3">
          {t(C.searchPlaceholder)}
        </span>
      </Link>

      {active.length > 0 && (
        <section>
          <h2 className="mb-3 font-display text-base font-bold">
            {t(["Active jobs", "Kazi zinazoendelea"] as const)}
          </h2>
          <div className="grid gap-3 sm:grid-cols-2">
            {active.map((job) => (
              <JobCard key={job.id} job={job} lang={lang} />
            ))}
          </div>
        </section>
      )}

      <AssistBanner />

      {services.length > 0 && (
      <section>
        <h2 className="mb-3 font-display text-base font-bold">{t(C.popularServices)}</h2>
        <div className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-5">
          {services.slice(0, 10).map((s) => (
            <Link
              key={s.id}
              href={`/workers?service=${s.slug}&view=map`}
              className="flex flex-col items-center gap-2 rounded-2xl border border-line bg-surface p-4 no-underline shadow-[var(--shadow)] hover:border-brand"
            >
              <span className="grid h-10 w-10 place-items-center rounded-xl bg-brand-soft text-brand">
                <Icon d={s.icon_path} />
              </span>
              <span className="text-center font-sans text-[12.5px] font-bold text-ink">
                {serviceName(s, lang)}
              </span>
              <span className="font-sans text-[11px] font-semibold text-ink3">
                {t([`from ${tsh(s.base_price)}`, `kutoka ${tsh(s.base_price)}`] as const)}
              </span>
            </Link>
          ))}
        </div>
      </section>
      )}

      <section>
        <div className="mb-3 flex items-baseline justify-between">
          <h2 className="font-display text-base font-bold">{t(C.nearbyWorkers)}</h2>
          <Link href="/workers" className="font-sans text-[13px] font-bold text-brand">
            {t(["See all", "Zote"] as const)}
          </Link>
        </div>
        <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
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

function AssistBanner() {
  const t = useT();
  return (
    <div className="relative overflow-hidden rounded-[20px] bg-brand p-5 shadow-[var(--shadow)] sm:p-6">
      <div className="absolute -right-8 -top-8 h-32 w-32 rounded-full bg-white/[0.07]" />
      <div className="absolute -bottom-10 right-4 h-24 w-24 rounded-full bg-accent/20" />
      <span className="inline-flex items-center gap-[6px] rounded-full bg-white/[0.16] px-[10px] py-[5px] font-sans text-[10.5px] font-extrabold uppercase tracking-[0.08em] text-white">
        <Sparkle size={11} />
        {t(C.kaziAssist)}
      </span>
      <h3 className="mb-2 mt-3 max-w-sm font-display text-xl font-bold leading-[1.25] tracking-[-0.02em] text-white">
        {t(C.assistHeadline)}
      </h3>
      <p className="mb-4 max-w-md font-sans text-[13.5px] font-medium leading-[1.5] text-white/80">
        {t(C.assistBody)}
      </p>
      <InverseButton
        href="/jobs/new"
        icon={<Icon d="M12 5v14M5 12h14" size={16} width={2.6} />}
      >
        {t(C.postAJob)}
      </InverseButton>
    </div>
  );
}

export function JobCard({ job, lang }: { job: Job; lang: string }) {
  const t = useT();
  const tone = statusTone(job.status);
  const toneClass = {
    brand: "bg-brand-soft text-brand",
    accent: "bg-accent-soft text-accent-ink",
    success: "bg-success-soft text-success",
    danger: "bg-danger-soft text-danger",
  }[tone];

  return (
    <Link href={`/jobs/${job.id}`} className="no-underline">
      <Card className="p-4 transition-colors hover:border-brand">
        <div className="flex items-start justify-between gap-3">
          <div className="min-w-0">
            <p className="font-sans text-[15px] font-bold text-ink">{job.task}</p>
            <p className="mt-1 font-sans text-[12.5px] font-semibold text-ink2">
              {serviceName(job.service, lang)} · {job.address.line1}
            </p>
          </div>
          <span
            className={`flex-none rounded-full px-[10px] py-1 font-sans text-[11px] font-bold ${toneClass}`}
          >
            {t(STATUS_LABEL[job.status])}
          </span>
        </div>
        <div className="mt-3 flex items-baseline justify-between">
          <span className="font-sans text-[12px] font-semibold text-ink3">
            {job.reference}
          </span>
          <span className="font-sans text-[15px] font-extrabold text-ink">
            {job.agreed_price
              ? tsh(job.agreed_price)
              : `${tsh(job.budget_min)}–${job.budget_max.toLocaleString("en-US")}`}
          </span>
        </div>
      </Card>
    </Link>
  );
}

function Landing() {
  const t = useT();
  return (
    <div className="mx-auto max-w-5xl">
      <section className="py-16 text-center sm:py-24">
        <span className="inline-flex rounded-full border border-line bg-surface px-4 py-[6px] font-sans text-[12.5px] font-bold text-ink2">
          {t(["Dar es Salaam", "Dar es Salaam"] as const)}
        </span>
        <h1 className="mx-auto mt-5 max-w-3xl font-display text-[38px] font-bold leading-[1.08] tracking-[-0.035em] sm:text-[56px]">
          <mark className="bg-brand px-2 text-brand-ink">
            {t(["Find someone.", "Pata mtu."] as const)}
          </mark>{" "}
          {t(["Get it done.", "Kazi ikamilike."] as const)}
        </h1>
        <p className="mx-auto mt-5 max-w-xl font-sans text-[16px] font-medium leading-[1.6] text-ink2">
          {t(C.welcomeBody)}
        </p>
        <div className="mx-auto mt-8 flex max-w-sm flex-col gap-3 sm:max-w-none sm:flex-row sm:justify-center">
          <Link href="/signin" className="no-underline">
            <span className="flex min-h-[52px] items-center justify-center rounded-full bg-brand px-8 font-sans text-[15px] font-bold text-brand-ink">
              {t(C.getStarted)}
            </span>
          </Link>
          <Link href="/signin" className="no-underline">
            <span className="flex min-h-[52px] items-center justify-center rounded-full border border-line bg-surface px-8 font-sans text-[15px] font-bold text-ink">
              {t(["Work on KAZI", "Fanya kazi KAZI"] as const)}
            </span>
          </Link>
        </div>
      </section>

      <Partners />

      <section className="py-16">
        <h2 className="mb-10 text-center font-display text-[28px] font-bold tracking-[-0.03em] sm:text-[34px]">
          {t(["Three steps.", "Hatua tatu."] as const)}
        </h2>
        <ol className="grid gap-6 sm:grid-cols-3">
          {(
            [
              [
                ["Describe the job", "Eleza kazi"],
                [
                  "Write one sentence in Swahili or English. KAZI Assist works out the category, the time it takes and a fair price.",
                  "Andika sentensi moja kwa Kiswahili au Kiingereza. Msaidizi wa KAZI atapanga aina, muda na bei inayofaa.",
                ],
              ],
              [
                ["Choose your worker", "Chagua mfanyakazi"],
                [
                  "Hire the nearest available worker instantly, or take bids and compare price, rating and distance side by side.",
                  "Ajiri mfanyakazi wa karibu mara moja, au pokea bei na ulinganishe bei, nyota na umbali.",
                ],
              ],
              [
                ["Pay when it's done", "Lipa ikikamilika"],
                [
                  "KAZI holds your money until you confirm the work is finished. Then you rate each other.",
                  "KAZI hushikilia pesa yako hadi uthibitishe kazi imekamilika. Kisha mnakadiriana.",
                ],
              ],
            ] as const
          ).map(([title, body], i) => (
            <li key={title[0]} className="rounded-2xl border border-line bg-surface p-6">
              <span className="grid h-9 w-9 place-items-center rounded-xl bg-brand-soft font-display text-[15px] font-extrabold text-brand">
                {i + 1}
              </span>
              <h3 className="mt-4 font-sans text-[16px] font-bold text-ink">
                {t(title)}
              </h3>
              <p className="mt-2 font-sans text-[13.5px] font-medium leading-[1.6] text-ink2">
                {t(body)}
              </p>
            </li>
          ))}
        </ol>
      </section>

      <Faq />

      <section className="mb-8 rounded-3xl bg-brand px-6 py-14 text-center">
        <h2 className="mx-auto max-w-lg font-display text-[28px] font-bold leading-[1.2] tracking-[-0.03em] text-white sm:text-[34px]">
          {t([
            "Someone nearby can do it today.",
            "Kuna mtu karibu anaweza kuifanya leo.",
          ] as const)}
        </h2>
        <InverseButton href="/signin" className="mt-7 min-h-[52px] px-8">
          {t(C.postAJob)}
        </InverseButton>
      </section>
    </div>
  );
}

function Skeleton() {
  return (
    <div className="flex flex-col gap-4 py-8">
      <div className="kz-shimmer h-8 w-48 rounded-lg" />
      <div className="kz-shimmer h-[60px] rounded-2xl" />
      <div className="kz-shimmer h-40 rounded-2xl" />
    </div>
  );
}
