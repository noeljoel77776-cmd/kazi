"use client";

import dynamic from "next/dynamic";
import Link from "next/link";
import { useWebClosed } from "@/lib/features";
import { StoreBadges } from "./StoreBadges";
import { useRouter } from "next/navigation";
import { type ReactNode, useEffect, useState } from "react";
import { ARROW_RIGHT, BOLT, CHECK, Icon, PIN, SEARCH, SHIELD, Star, VerifiedBadge } from "./Icon";
import { Faq } from "./Faq";
import { InverseButton } from "./ui";
import { JobSimulation } from "./landing/JobSimulation";
import type { LivePoint } from "./landing/LandingMaps";
import { api } from "@/lib/api";
import { saveDraft } from "@/lib/draft";
import { tsh } from "@/lib/domain";
import { useSession, useT } from "@/lib/session";
import type { Service, Worker } from "@/lib/types";

const LiveMap = dynamic(() => import("./landing/LandingMaps").then((m) => m.LiveMap), {
  ssr: false,
  loading: () => <div className="h-full w-full bg-surface2" />,
});

const WRAP = "mx-auto w-full max-w-[1200px] px-5 sm:px-8";

/** Mikocheni — where the demo marketplace is seeded. */
const ORIGIN = { lat: -6.7712, lng: 39.2655 };

/**
 * The signed-out landing page.
 *
 * Nothing on it is a traction claim. The live figures are read from the API
 * as the page loads; the rest are facts about how the product works, taken
 * from the code that does it (fee rate, offer window, matching weights).
 */
export function Landing() {
  const [services, setServices] = useState<Service[] | null>(null);
  const [workers, setWorkers] = useState<Worker[] | null>(null);

  useEffect(() => {
    let cancelled = false;
    const load = () => {
      api.services().then((s) => !cancelled && setServices(s)).catch(() => !cancelled && setServices([]));
      api
        .workers({ lat: ORIGIN.lat, lng: ORIGIN.lng })
        .then((w) => !cancelled && setWorkers(w))
        .catch(() => !cancelled && setWorkers([]));
    };
    load();
    const timer = setInterval(load, 30_000);
    return () => {
      cancelled = true;
      clearInterval(timer);
    };
  }, []);

  return (
    <div className="overflow-x-clip">
      <Hero services={services} workers={workers} />
      <Facts services={services} workers={workers} />
      <Categories services={services} />
      <HowItWorks />
      <Simulation />
      <Protection />
      <Engine />
      <Verification />
      <ForWorkers />
      <section className="border-t border-line bg-surface">
        <div className={WRAP}>
          <Faq />
        </div>
      </section>
      <Closing />
    </div>
  );
}

/* -------------------------------------------------------------------------- */

function SectionHead({
  eyebrow,
  title,
  body,
  action,
  center,
}: {
  eyebrow?: string;
  title: ReactNode;
  body?: ReactNode;
  action?: ReactNode;
  center?: boolean;
}) {
  return (
    <div className={`flex flex-col gap-5 ${center ? "items-center text-center" : "md:flex-row md:items-end md:justify-between"}`}>
      <div className="max-w-2xl">
        {eyebrow && <p className="font-sans text-[13px] font-bold text-brand">{eyebrow}</p>}
        <h2 className="mt-2 font-display text-[32px] font-extrabold leading-[1.1] tracking-[-0.03em] text-ink sm:text-[42px]">
          {title}
        </h2>
        {body && <p className="mt-4 font-sans text-[16.5px] font-medium leading-[1.6] text-ink2">{body}</p>}
      </div>
      {action && <div className="flex-none">{action}</div>}
    </div>
  );
}

/* -------------------------------------------------------------------------- */

function Hero({ services, workers }: { services: Service[] | null; workers: Worker[] | null }) {
  const t = useT();
  const closed = useWebClosed();

  const available = workers?.filter((w) => w.availability === "available") ?? [];
  const rated = (workers ?? []).filter((w) => w.rating_count > 0);
  const avg = rated.length ? rated.reduce((n, w) => n + w.rating, 0) / rated.length : null;
  // The best-rated available worker, shown as a real profile on the map.
  const featured = [...available].filter((w) => w.rating_count > 0).sort((a, b) => b.rating - a.rating || b.rating_count - a.rating_count)[0];

  const seen = new Set<string>();
  const points: LivePoint[] = [];
  for (const w of available) {
    const key = `${w.lat.toFixed(4)},${w.lng.toFixed(4)}`;
    if (seen.has(key)) continue;
    seen.add(key);
    points.push({ id: w.id, lat: w.lat, lng: w.lng, label: w.headline });
  }

  return (
    <section className="relative">
      <div className={`${WRAP} grid items-center gap-12 pb-16 pt-8 sm:pt-14 lg:grid-cols-[minmax(0,1.05fr)_minmax(0,1fr)] lg:gap-14 lg:pb-24`}>
        <div className="kz-rise">
          <p className="inline-flex items-center gap-[10px] rounded-full border border-line bg-surface py-[6px] pl-3 pr-4 font-sans text-[13px] font-semibold text-ink2 shadow-[var(--shadowSm)]">
            <span className="kz-live-dot scale-[0.7]" />
            {workers === null
              ? t(["Live in Dar es Salaam", "Hai Dar es Salaam"] as const)
              : t([
                  `${available.length} workers available now in Dar es Salaam`,
                  `Wafanyakazi ${available.length} wapo sasa Dar es Salaam`,
                ] as const)}
          </p>

          <h1 className="mt-6 font-display text-[44px] font-extrabold leading-[1.04] tracking-[-0.04em] text-ink sm:text-[60px] lg:text-[66px]">
            {t(["Find someone.", "Pata mtu."] as const)}
            <br />
            <span className="text-brand">{t(["Get it done.", "Kazi ikamilike."] as const)}</span>
          </h1>

          <p className="mt-6 max-w-[540px] font-sans text-[17.5px] font-medium leading-[1.6] text-ink2">
            {t([
              "Hire verified cleaners, plumbers, electricians and more across Dar es Salaam. See a fair price up front, and pay only when the job is done.",
              "Ajiri wasafishaji, mafundi bomba, mafundi umeme na wengine waliothibitishwa kote Dar es Salaam. Ona bei ya haki mapema, na ulipe tu kazi ikikamilika.",
            ] as const)}
          </p>

          {closed ? <WebClosedNotice /> : <HeroAsk />}

          {!closed && services && services.length > 0 && (
            <div className="mt-5 flex flex-wrap items-center gap-2">
              <span className="mr-1 font-sans text-[13px] font-semibold text-ink3">{t(["Popular:", "Maarufu:"] as const)}</span>
              {services.slice(0, 5).map((s) => (
                <Link
                  key={s.id}
                  href="/signin"
                  className="rounded-full border border-line bg-surface px-3 py-[6px] font-sans text-[13px] font-semibold text-ink2 no-underline transition-colors hover:border-brand hover:text-brand hover:no-underline"
                >
                  {t([s.name_en, s.name_sw] as const)}
                </Link>
              ))}
            </div>
          )}

          <ul className="mt-9 flex flex-wrap gap-x-7 gap-y-3">
            <li className="flex items-center gap-2 font-sans text-[14px] font-semibold text-ink2">
              <Star size={15} />
              <span className="text-ink">{avg === null ? "—" : avg.toFixed(1)}</span>
              {t(["average rating", "wastani wa nyota"] as const)}
            </li>
            <li className="flex items-center gap-2 font-sans text-[14px] font-semibold text-ink2">
              <Icon d={SHIELD} size={16} width={2.2} className="text-brand" />
              {t(["ID-checked by our team", "Wamekaguliwa na timu yetu"] as const)}
            </li>
            <li className="flex items-center gap-2 font-sans text-[14px] font-semibold text-ink2">
              <Icon d={CHECK} size={16} width={2.6} className="text-brand" />
              {t(["Pay when it's done", "Lipa ikikamilika"] as const)}
            </li>
          </ul>
        </div>

        {/* Live map with a real worker */}
        <div className="kz-rise relative [animation-delay:100ms]">
          <div className="relative h-[420px] overflow-hidden rounded-[28px] border border-line bg-surface2 shadow-[var(--shadowLg)] sm:h-[520px]">
            <LiveMap points={points} center={[ORIGIN.lat + 0.0005, ORIGIN.lng + 0.0035]} zoom={15} />
            <div className="absolute left-4 top-4 flex items-center gap-2 rounded-full border border-line bg-surface/95 px-3 py-[7px] font-sans text-[12.5px] font-bold text-ink shadow-[var(--shadowSm)] backdrop-blur">
              <span className="kz-live-dot scale-[0.6]" />
              {t(["Live · Mikocheni", "Hai · Mikocheni"] as const)}
            </div>
            <p className="absolute bottom-2 right-3 font-sans text-[10px] text-ink3">© OpenStreetMap contributors</p>
          </div>

          {featured && (
            <div className="absolute -bottom-6 left-4 right-4 flex items-center gap-4 rounded-2xl border border-line bg-surface p-4 shadow-[var(--shadowLg)] sm:left-auto sm:right-6 sm:w-[340px]">
              <span className="grid h-12 w-12 flex-none place-items-center rounded-full bg-brand-soft font-display text-[15px] font-extrabold text-brand">
                {featured.initials}
              </span>
              <div className="min-w-0 flex-1">
                <div className="flex items-center gap-[6px]">
                  <span className="truncate font-sans text-[15px] font-bold text-ink">{featured.name}</span>
                  {featured.verification && <VerifiedBadge size={15} />}
                </div>
                <p className="mt-[2px] flex items-center gap-[6px] font-sans text-[12.5px] font-semibold text-ink2">
                  <Star size={12} /> <span className="text-ink">{featured.rating.toFixed(1)}</span>
                  <span className="text-ink3">({featured.rating_count})</span>
                  <span className="text-ink3">·</span>
                  {featured.skills[0] ? t([featured.skills[0].name_en, featured.skills[0].name_sw] as const) : featured.headline}
                </p>
              </div>
              <span className="rounded-full bg-success-soft px-[10px] py-1 font-sans text-[11.5px] font-bold text-success">
                {t(["Available", "Yupo"] as const)}
              </span>
            </div>
          )}
        </div>
      </div>
    </section>
  );
}

const EXAMPLES: [string, string][] = [
  ["Fix a leaking pipe under the kitchen sink", "Nahitaji fundi wa bomba jikoni"],
  ["Deep clean a 3-bedroom house on Saturday", "Usafi wa nyumba ya vyumba vitatu Jumamosi"],
  ["Install two ceiling fans in Masaki", "Kufunga feni mbili za darini Masaki"],
  ["Cut the grass and clear the yard today", "Kukata nyasi na kusafisha uwanja leo"],
  ["Move furniture from Sinza to Mbezi", "Kuhamisha samani kutoka Sinza hadi Mbezi"],
];

/**
 * The hero's one question. Whatever is typed survives sign-in and opens the
 * post-a-job flow with KAZI Assist already running on it.
 */
function HeroAsk() {
  const t = useT();
  const { lang } = useSession();
  const router = useRouter();
  const [text, setText] = useState("");
  const [i, setI] = useState(0);

  useEffect(() => {
    const timer = setInterval(() => setI((n) => (n + 1) % EXAMPLES.length), 3200);
    return () => clearInterval(timer);
  }, []);

  const example = EXAMPLES[i][lang === "sw" ? 1 : 0];

  return (
    <form
      onSubmit={(e) => {
        e.preventDefault();
        saveDraft(text.trim() || example);
        router.push(`/signin?next=${encodeURIComponent("/jobs/new")}`);
      }}
      className="mt-8 flex max-w-[600px] flex-col gap-2 rounded-2xl border border-line bg-surface p-2 shadow-[var(--shadowLg)] transition-[border-color,box-shadow] focus-within:border-brand focus-within:shadow-[var(--shadowLg),var(--ring)] sm:flex-row sm:items-center"
    >
      <label className="flex min-w-0 flex-1 items-center gap-3 pl-3">
        <span className="sr-only">{t(["Describe the job", "Eleza kazi"] as const)}</span>
        <Icon d={SEARCH} size={19} width={2.3} className="flex-none text-ink3" />
        <input
          value={text}
          onChange={(e) => setText(e.target.value)}
          placeholder={example}
          className="min-w-0 flex-1 bg-transparent py-3 font-sans text-[16px] font-medium text-ink outline-none placeholder:text-ink3"
        />
      </label>
      <button type="submit" className="kz-btn kz-btn-primary min-h-[50px] rounded-xl px-6">
        {t(["Get a fair price", "Pata bei ya haki"] as const)}
      </button>
    </form>
  );
}

/* -------------------------------------------------------------------------- */

function Facts({ services, workers }: { services: Service[] | null; workers: Worker[] | null }) {
  const t = useT();
  const tasks = services?.reduce((n, s) => n + s.tasks.length, 0) ?? 0;
  const available = workers?.filter((w) => w.availability === "available").length;
  const items: [string, readonly [string, string]][] = [
    [available === undefined ? "—" : String(available), ["workers available right now", "wafanyakazi wapo sasa"]],
    [services ? String(services.length) : "—", ["service categories", "aina za huduma"]],
    [tasks ? String(tasks) : "—", ["tasks with a price up front", "kazi zenye bei mapema"]],
    ["45s", ["for a worker to accept your job", "kwa fundi kukubali kazi yako"]],
  ];
  return (
    <section className="border-y border-line bg-surface">
      <dl className={`${WRAP} grid grid-cols-2 gap-y-8 py-10 lg:grid-cols-4`}>
        {items.map(([v, l], i) => (
          <div key={l[0]} className={`px-2 ${i > 0 ? "lg:border-l lg:border-line lg:pl-8" : ""}`}>
            <dt className="font-display text-[36px] font-extrabold leading-none tracking-[-0.04em] text-ink">{v}</dt>
            <dd className="mt-2 font-sans text-[14px] font-medium text-ink2">{t(l)}</dd>
          </div>
        ))}
      </dl>
    </section>
  );
}

function Categories({ services }: { services: Service[] | null }) {
  const t = useT();
  const { lang } = useSession();
  const closed = useWebClosed();
  return (
    <section id="services" className={`${WRAP} scroll-mt-20 py-20 sm:py-24`}>
      <SectionHead
        title={t(["Browse services by category", "Angalia huduma kwa aina"] as const)}
        body={t([
          "Every task has a starting price before you book. No haggling with strangers.",
          "Kila kazi ina bei ya kuanzia kabla ya kuajiri. Hakuna kubishana na wageni.",
        ] as const)}
        action={
          closed ? undefined : (
            <Link href="/signin" className="kz-btn kz-btn-secondary">
              {t(["Browse all services", "Huduma zote"] as const)}
              <Icon d={ARROW_RIGHT} size={16} width={2.2} />
            </Link>
          )
        }
      />
      <div className="mt-10 grid grid-cols-2 gap-4 lg:grid-cols-4">
        {services === null
          ? Array.from({ length: 8 }, (_, i) => <div key={i} className="kz-shimmer h-[150px] rounded-2xl" />)
          : services.slice(0, 8).map((s) => (
              <MaybeLink
                key={s.id}
                href={closed ? null : "/signin"}
                className={`${closed ? "" : "kz-lift"} group flex flex-col rounded-2xl border border-line bg-surface p-5 no-underline hover:no-underline sm:p-6`}
              >
                <span className="grid h-11 w-11 place-items-center rounded-xl bg-brand-soft text-brand transition-colors group-hover:bg-brand group-hover:text-brand-ink">
                  <Icon d={s.icon_path} size={21} />
                </span>
                <span className="mt-5 font-sans text-[16.5px] font-bold text-ink">{lang === "sw" ? s.name_sw : s.name_en}</span>
                <span className="mt-1 flex flex-wrap items-center gap-x-2 font-sans text-[13px] font-medium text-ink3">
                  <span>{t([`From ${tsh(s.base_price)}`, `Kuanzia ${tsh(s.base_price)}`] as const)}</span>
                  <span>·</span>
                  <span>
                    {s.tasks.length} {t(["tasks", "kazi"] as const)}
                  </span>
                </span>
              </MaybeLink>
            ))}
      </div>
    </section>
  );
}

function HowItWorks() {
  const t = useT();
  const [side, setSide] = useState<"hire" | "work">("hire");
  const steps = {
    hire: [
      [SEARCH, ["Describe the job", "Eleza kazi"], ["Write one sentence in English or Swahili. KAZI Assist suggests the category, time and a fair price.", "Andika sentensi moja kwa Kiingereza au Kiswahili. Msaidizi anapendekeza aina, muda na bei ya haki."]],
      [PIN, ["Get matched nearby", "Unganishwa na wa karibu"], ["We offer your job to the best-rated worker near you. Or take bids and compare.", "Tunampa kazi mfanyakazi bora wa karibu. Au pokea bei na ulinganishe."]],
      [SHIELD, ["Pay when it's done", "Lipa ikikamilika"], ["Your payment is held safely and released only when you confirm the work is finished.", "Malipo yako yanashikiliwa salama na kutolewa tu ukithibitisha kazi imekamilika."]],
    ],
    work: [
      [CHECK, ["Create your profile", "Tengeneza wasifu"], ["Pick your skills, set your prices and the area you cover. It's free to join.", "Chagua ujuzi, weka bei na eneo unalofanyia kazi. Kujiunga ni bure."]],
      [BOLT, ["Get jobs sent to you", "Pokea kazi"], ["Accept a job in 45 seconds, or counter-offer when the price isn't right.", "Kubali kazi ndani ya sekunde 45, au toa bei yako isipofaa."]],
      [SHIELD, ["Get paid, build your record", "Lipwa, jenga rekodi"], ["Payment is released the moment the customer confirms. Every review builds your reputation.", "Malipo yanatolewa mteja akithibitisha. Kila maoni yanajenga sifa yako."]],
    ],
  } as const;

  return (
    <section id="how" className="scroll-mt-20 border-y border-line bg-surface py-20 sm:py-24">
      <div className={WRAP}>
        <SectionHead
          center
          title={t(["How KAZI works", "KAZI inavyofanya kazi"] as const)}
          body={
            <span className="mt-2 inline-flex rounded-full border border-line bg-surface2 p-1">
              {(
                [
                  ["hire", ["For customers", "Kwa wateja"]],
                  ["work", ["For workers", "Kwa mafundi"]],
                ] as const
              ).map(([k, l]) => (
                <button
                  key={k}
                  onClick={() => setSide(k)}
                  aria-pressed={side === k}
                  className={`min-h-[40px] rounded-full px-5 font-sans text-[14px] font-bold transition-colors ${
                    side === k ? "bg-ink text-bg" : "text-ink2 hover:text-ink"
                  }`}
                >
                  {t(l)}
                </button>
              ))}
            </span>
          }
        />
        <ol className="mt-12 grid gap-5 md:grid-cols-3">
          {steps[side].map(([d, title, body], i) => (
            <li key={title[0]} className="kz-up rounded-2xl border border-line bg-bg p-7">
              <div className="flex items-center justify-between">
                <span className="grid h-12 w-12 place-items-center rounded-xl bg-brand text-brand-ink">
                  <Icon d={d} size={22} width={2.2} />
                </span>
                <span className="font-display text-[15px] font-extrabold text-ink3">0{i + 1}</span>
              </div>
              <h3 className="mt-6 font-sans text-[19px] font-bold text-ink">{t(title)}</h3>
              <p className="mt-2 font-sans text-[15px] font-medium leading-[1.6] text-ink2">{t(body)}</p>
            </li>
          ))}
        </ol>
      </div>
    </section>
  );
}

function Simulation() {
  const t = useT();
  return (
    <section className={`${WRAP} py-20 sm:py-24`}>
      <SectionHead
        title={t(["See a job from request to payment", "Tazama kazi tangu ombi hadi malipo"] as const)}
        body={t([
          "This is the real flow, played with demo data: the same pricing, ranking, 45-second offers, payment protection and fee the platform runs. Tap any step.",
          "Huu ndio mtiririko halisi, kwa data ya mfano: bei, upangaji, ofa za sekunde 45, ulinzi wa malipo na ada vilevile. Gusa hatua yoyote.",
        ] as const)}
      />
      <div className="mt-12">
        <JobSimulation />
      </div>
    </section>
  );
}

function Protection() {
  const t = useT();
  const agreed = 28_000;
  const fee = Math.round(agreed * 0.08);
  const features = [
    [SHIELD, ["Verified workers", "Wafanyakazi waliothibitishwa"], ["Identity and skills checked by a person on our team, never an algorithm.", "Utambulisho na ujuzi vinakaguliwa na mtu wa timu yetu, si mfumo."]],
    [CHECK, ["A fair price, up front", "Bei ya haki, mapema"], ["See a suggested range before you book. Agree the final price in the app.", "Ona bei kabla ya kuajiri. Kubaliana bei ndani ya programu."]],
    [BOLT, ["Fast, local matching", "Haraka, karibu nawe"], ["The nearest suitable worker gets your job first. If they can't, the next one does.", "Fundi wa karibu anapata kazi kwanza. Asipoweza, anayefuata."]],
    [PIN, ["Help when you need it", "Msaada ukihitaji"], ["Open a dispute and the money freezes. A person reviews both sides and decides.", "Fungua mgogoro na pesa inasimama. Mtu anakagua pande zote."]],
  ] as const;
  return (
    <section className="border-y border-line bg-surface py-20 sm:py-24">
      <div className={`${WRAP} grid gap-12 lg:grid-cols-2 lg:items-center lg:gap-16`}>
        <div>
          <SectionHead
            title={t(["Hire with confidence", "Ajiri kwa uhakika"] as const)}
            body={t([
              "Everything you need to get the job done safely, from the first message to the final payment.",
              "Kila unachohitaji kukamilisha kazi kwa usalama, tangu ujumbe wa kwanza hadi malipo.",
            ] as const)}
          />
          <ul className="mt-10 grid gap-7 sm:grid-cols-2">
            {features.map(([d, title, body]) => (
              <li key={title[0]}>
                <span className="grid h-10 w-10 place-items-center rounded-xl bg-brand-soft text-brand">
                  <Icon d={d} size={19} width={2.2} />
                </span>
                <h3 className="mt-4 font-sans text-[16.5px] font-bold text-ink">{t(title)}</h3>
                <p className="mt-1 font-sans text-[14.5px] font-medium leading-[1.6] text-ink2">{t(body)}</p>
              </li>
            ))}
          </ul>
        </div>

        {/* Payment protection, worked through one job */}
        <div className="rounded-[28px] bg-brand-panel p-7 text-white shadow-[var(--shadowLg)] sm:p-10">
          <p className="font-sans text-[13px] font-bold text-white/70">{t(["Payment protection", "Ulinzi wa malipo"] as const)}</p>
          <h3 className="mt-2 font-display text-[26px] font-extrabold leading-[1.15] tracking-[-0.02em] sm:text-[30px]">
            {t(["Your money waits until the work is done.", "Pesa yako inasubiri hadi kazi ikamilike."] as const)}
          </h3>
          <ol className="mt-8 flex flex-col">
            {(
              [
                [["You pay", "Unalipa"], tsh(agreed), ["Mobile money, card, bank or cash", "Pesa ya simu, kadi, benki au taslimu"]],
                [["KAZI holds it", "KAZI inashikilia"], tsh(agreed), ["The worker can see it's there", "Fundi anaona yapo"]],
                [["Worker receives (92%)", "Fundi anapokea (92%)"], tsh(agreed - fee), ["Released when you confirm", "Inatolewa ukithibitisha"]],
                [["KAZI fee (8%)", "Ada ya KAZI (8%)"], tsh(fee), ["One flat fee, nothing else", "Ada moja tu"]],
              ] as const
            ).map(([k, v, note], i, all) => (
              <li key={k[0]} className="relative flex gap-4 pb-6 last:pb-0">
                {i < all.length - 1 && <span aria-hidden className="absolute bottom-0 left-[13px] top-7 w-px bg-white/25" />}
                <span className="relative z-[1] grid h-7 w-7 flex-none place-items-center rounded-full bg-white font-sans text-[12px] font-extrabold text-brand-panel">
                  {i + 1}
                </span>
                <div className="flex min-w-0 flex-1 items-baseline justify-between gap-4">
                  <div>
                    <p className="font-sans text-[15px] font-bold">{t(k)}</p>
                    <p className="font-sans text-[13px] font-medium text-white/65">{t(note)}</p>
                  </div>
                  <p className="font-display text-[19px] font-extrabold tabular-nums">{v}</p>
                </div>
              </li>
            ))}
          </ol>
        </div>
      </div>
    </section>
  );
}

/** Weights from `app/services/matching.py` — the engine's actual ranking. */
const WEIGHTS: [string, string, number][] = [
  ["Distance", "Umbali", 24],
  ["Rating", "Nyota", 20],
  ["Completion rate", "Kiwango cha kukamilisha", 14],
  ["On time", "Kwa wakati", 12],
  ["Experience", "Uzoefu", 10],
  ["Price", "Bei", 10],
  ["Verification", "Uthibitisho", 10],
];

function Engine() {
  const t = useT();
  const [shown, setShown] = useState(false);
  const [card, setCard] = useState<HTMLDivElement | null>(null);

  useEffect(() => {
    if (!card || shown) return;
    const io = new IntersectionObserver(
      ([e]) => {
        if (e.isIntersecting) {
          setShown(true);
          io.disconnect();
        }
      },
      { threshold: 0.4 },
    );
    io.observe(card);
    return () => io.disconnect();
  }, [card, shown]);

  return (
    <section className={`${WRAP} grid gap-12 py-20 sm:py-24 lg:grid-cols-2 lg:items-center lg:gap-16`}>
      <div>
        <SectionHead
          title={t(["Matched on quality, not just distance", "Kwa ubora, si umbali tu"] as const)}
          body={t([
            "Every worker is scored on seven signals before your job is offered. A great worker two streets away beats a poor one next door.",
            "Kila fundi anapimwa kwa vigezo saba kabla ya kupewa kazi yako. Fundi bora mitaa miwili mbele anamshinda mbaya wa jirani.",
          ] as const)}
        />
        <dl className="mt-10 grid gap-x-8 gap-y-6 sm:grid-cols-2">
          {(
            [
              [["One offer at a time", "Ofa moja kwa wakati"], ["45 seconds to accept, then it moves on. Nobody races for your job.", "Sekunde 45 kukubali, kisha inasonga."]],
              [["Bids when nobody's free", "Zabuni ikikosekana"], ["Your job goes to the ten nearest workers who offer that service.", "Kazi inaenda kwa kumi wa karibu wanaotoa huduma hiyo."]],
              [["Negotiate in the app", "Jadili ndani ya programu"], ["Up to six rounds of counter-offers, with every step on record.", "Hadi raundi sita za bei, kila hatua imerekodiwa."]],
              [["Live tracking", "Kufuatilia moja kwa moja"], ["See your worker on the map, and call or chat without sharing numbers.", "Mwone fundi kwenye ramani, piga au chati bila kutoa namba."]],
            ] as const
          ).map(([k, v]) => (
            <div key={k[0]} className="border-l-2 border-brand pl-4">
              <dt className="font-sans text-[15.5px] font-bold text-ink">{t(k)}</dt>
              <dd className="mt-1 font-sans text-[14px] font-medium leading-[1.55] text-ink2">{t(v)}</dd>
            </div>
          ))}
        </dl>
      </div>

      <div ref={setCard} className="rounded-[28px] border border-line bg-surface p-7 shadow-[var(--shadowLg)] sm:p-9">
        <div className="flex items-baseline justify-between">
          <p className="font-sans text-[15px] font-bold text-ink">{t(["How a match is scored", "Jinsi alama inavyopatikana"] as const)}</p>
          <p className="font-sans text-[13px] font-semibold text-ink3">100%</p>
        </div>
        <ul className="mt-7 flex flex-col gap-5">
          {WEIGHTS.map(([en, sw, w], i) => (
            <li key={en}>
              <div className="flex items-baseline justify-between">
                <span className="font-sans text-[14.5px] font-semibold text-ink2">{t([en, sw] as const)}</span>
                <span className="font-sans text-[15px] font-extrabold tabular-nums text-ink">{w}%</span>
              </div>
              <div className="mt-2 h-2 overflow-hidden rounded-full bg-surface2">
                <div
                  className="h-full rounded-full bg-brand transition-[width] duration-[1100ms] ease-out"
                  style={{ width: shown ? `${(w / 24) * 100}%` : "0%", transitionDelay: `${i * 70}ms` }}
                />
              </div>
            </li>
          ))}
        </ul>
      </div>
    </section>
  );
}

function Verification() {
  const t = useT();
  const levels = [
    [["Account", "Akaunti"], ["Phone number confirmed by a one-time code.", "Namba ya simu imethibitishwa kwa msimbo."]],
    [["Identity", "Utambulisho"], ["Documents checked by a person. Never shown to customers.", "Nyaraka zinakaguliwa na mtu. Hazionyeshwi kwa wateja."]],
    [["Skill", "Ujuzi"], ["Proof of the trade, reviewed by our team.", "Uthibitisho wa fani, unakaguliwa na timu yetu."]],
    [["Trusted", "Kuaminika"], ["Earned through a record of completed, well-rated work.", "Kwa rekodi ya kazi nzuri zilizokamilika."]],
  ] as const;
  return (
    <section className="border-y border-line bg-surface py-20 sm:py-24">
      <div className={WRAP}>
        <SectionHead
          title={t(["Four levels of verification", "Viwango vinne vya uthibitisho"] as const)}
          body={t([
            "Each level is reviewed by a person on our team. AI helps with pricing and reviews, but never verifies, suspends or refunds — and every decision is logged.",
            "Kila kiwango kinakaguliwa na mtu wa timu yetu. AI inasaidia bei na maoni, lakini haithibitishi, haisimamishi wala kurejesha — na kila uamuzi unarekodiwa.",
          ] as const)}
        />
        <ol className="mt-12 grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
          {levels.map(([name, body], i) => (
            <li key={name[0]} className="rounded-2xl border border-line bg-bg p-6">
              <div className="flex items-center gap-[6px]">
                {[0, 1, 2, 3].map((n) => (
                  <span key={n} className={`h-[5px] flex-1 rounded-full ${n <= i ? "bg-brand" : "bg-line"}`} />
                ))}
              </div>
              <p className="mt-5 font-sans text-[12.5px] font-bold text-ink3">
                {t(["Level", "Kiwango"] as const)} {i + 1}
              </p>
              <h3 className="mt-1 font-sans text-[18px] font-bold text-ink">{t(name)}</h3>
              <p className="mt-2 font-sans text-[14px] font-medium leading-[1.55] text-ink2">{t(body)}</p>
            </li>
          ))}
        </ol>
      </div>
    </section>
  );
}

function ForWorkers() {
  const t = useT();
  const closed = useWebClosed();
  return (
    <section id="workers" className={`${WRAP} scroll-mt-20 py-20 sm:py-24`}>
      <div className="grid overflow-hidden rounded-[32px] bg-brand-panel text-white lg:grid-cols-2">
        <div className="p-8 sm:p-12 lg:p-14">
          <p className="font-sans text-[13px] font-bold text-white/70">{t(["For workers", "Kwa mafundi"] as const)}</p>
          <h2 className="mt-2 font-display text-[32px] font-extrabold leading-[1.1] tracking-[-0.03em] sm:text-[42px]">
            {t(["Find good work, close to home", "Pata kazi nzuri, karibu na nyumbani"] as const)}
          </h2>
          <p className="mt-4 max-w-md font-sans text-[16.5px] font-medium leading-[1.6] text-white/80">
            {t([
              "Jobs come to you, matched to your skills, your prices and where you are. Get paid as soon as the customer confirms.",
              "Kazi zinakuja kwako, kulingana na ujuzi, bei na mahali ulipo. Unalipwa mteja akithibitisha.",
            ] as const)}
          </p>
          {!closed && (
            <Link href="/signin" className="kz-btn kz-btn-lg mt-8 bg-white text-[#08483e] hover:bg-[#e9f1ee] hover:text-[#08483e]">
              {t(["Start earning", "Anza kupata kipato"] as const)}
              <Icon d={ARROW_RIGHT} size={18} width={2.4} />
            </Link>
          )}
        </div>
        <dl className="grid grid-cols-2 gap-px bg-white/15">
          {(
            [
              ["92%", ["of every job is yours", "ya kila kazi ni yako"]],
              ["0", ["fees to join or list", "ada ya kujiunga"]],
              ["45s", ["to accept a job", "kukubali kazi"]],
              ["6", ["rounds to agree a price", "raundi za kukubaliana bei"]],
            ] as const
          ).map(([v, l]) => (
            <div key={l[0]} className="flex flex-col justify-end bg-brand-panel p-7 sm:p-9">
              <dt className="font-display text-[40px] font-extrabold leading-none tracking-[-0.04em] sm:text-[48px]">{v}</dt>
              <dd className="mt-2 font-sans text-[14.5px] font-medium text-white/75">{t(l)}</dd>
            </div>
          ))}
        </dl>
      </div>
    </section>
  );
}

function Closing() {
  const t = useT();
  const closed = useWebClosed();
  return (
    <section id="download" className={`${WRAP} scroll-mt-20 pb-24 pt-20`}>
      <div className="flex flex-col items-center rounded-[32px] bg-brand-panel px-6 py-16 text-center sm:py-20">
        <h2 className="max-w-2xl font-display text-[32px] font-extrabold leading-[1.1] tracking-[-0.03em] text-white sm:text-[46px]">
          {closed
            ? t(["Get the KAZI app", "Pata programu ya KAZI"] as const)
            : t(["Someone nearby can do it today.", "Kuna mtu karibu anaweza kuifanya leo."] as const)}
        </h2>
        <p className="mt-4 max-w-md font-sans text-[16.5px] font-medium leading-[1.6] text-white/80">
          {closed
            ? t([
                "Post a job, compare offers and pay safely — or find work near you. All from your phone.",
                "Tuma kazi, linganisha bei na ulipe kwa usalama — au pata kazi karibu nawe. Yote kwenye simu yako.",
              ] as const)
            : t(["Posting is free. You only pay when the job is done.", "Kutuma ni bure. Unalipa tu kazi ikikamilika."] as const)}
        </p>
        {closed ? (
          <StoreBadges className="mt-9 justify-center" />
        ) : (
        <div className="mt-9 flex flex-col items-center gap-3 sm:flex-row">
          <InverseButton href="/signin" className="min-h-[54px] px-8 text-[15.5px]">
            {t(["Post a job", "Tuma kazi"] as const)}
          </InverseButton>
          <Link href="/signin" className="kz-btn kz-btn-lg border border-white/35 text-white hover:bg-white/10 hover:text-white">
            {t(["Become a worker", "Kuwa fundi"] as const)}
          </Link>
        </div>
        )}
      </div>
    </section>
  );
}


/** A link, or the same box without one while the website is closed. */
function MaybeLink({ href, className, children }: { href: string | null; className: string; children: ReactNode }) {
  return href ? (
    <Link href={href} className={className}>
      {children}
    </Link>
  ) : (
    <div className={className}>{children}</div>
  );
}

/** In place of the "describe your job" box while the website is switched off. */
function WebClosedNotice() {
  const t = useT();
  return (
    <div role="status" className="mt-8 flex max-w-[600px] gap-4 rounded-2xl border border-line bg-surface p-5 shadow-[var(--shadowLg)]">
      <span className="grid h-11 w-11 flex-none place-items-center rounded-xl bg-accent-soft text-accent-ink">
        <Icon d="M12 8v5m0 3h.01M10.3 3.9 2.6 17.2A2 2 0 0 0 4.3 20h15.4a2 2 0 0 0 1.7-2.8L13.7 3.9a2 2 0 0 0-3.4 0z" size={21} width={2.2} />
      </span>
      <div>
        <p className="font-sans text-[16px] font-extrabold text-ink">
          {t(["KAZI is closed on the web right now", "KAZI imefungwa kwenye tovuti kwa sasa"] as const)}
        </p>
        <p className="mt-1 font-sans text-[14px] font-medium leading-[1.55] text-ink2">
          {t([
            "Signing in, browsing and posting jobs are paused here. Everything still works in the KAZI app on your phone.",
            "Kuingia, kuangalia na kutuma kazi vimesitishwa hapa. Kila kitu bado kinafanya kazi kwenye programu ya KAZI kwenye simu yako.",
          ] as const)}
        </p>
        <StoreBadges className="mt-4" />
      </div>
    </div>
  );
}
