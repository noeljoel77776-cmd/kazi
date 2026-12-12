"use client";

import dynamic from "next/dynamic";
import { useEffect, useRef, useState } from "react";
import { Icon, Star } from "../Icon";
import { useSession, useT } from "@/lib/session";
import type { TP } from "@/lib/i18n";
import type { SimState, SimWorker } from "./LandingMaps";

const SimMap = dynamic(() => import("./LandingMaps").then((m) => m.SimMap), {
  ssr: false,
  loading: () => <div className="h-full w-full bg-surface2" />,
});

/*
 * A scripted run of one job through the real rules: Assist pricing, weighted
 * ranking, a 45-second offer to one worker at a time, automatic hand-off on a
 * decline, funds held until confirmation and the 8% platform fee taken from
 * the agreed price. The people and positions come from the demo seed; the
 * numbers come from the code (`platform_fee_rate`, `OFFER_TTL_SECONDS`).
 */

const HOME: [number, number] = [-6.7722, 39.2655];

const WORKERS: SimWorker[] = [
  { id: "am", initials: "AM", lat: -6.7668, lng: 39.2712, match: true },
  { id: "jm", initials: "JM", lat: -6.7781, lng: 39.2601, match: true },
  { id: "gn", initials: "GN", lat: -6.7735, lng: 39.2588, match: false },
  { id: "nk", initials: "NK", lat: -6.7649, lng: 39.2588, match: false },
  { id: "sh", initials: "SH", lat: -6.7595, lng: 39.2661, match: false },
  { id: "bm", initials: "BM", lat: -6.7802, lng: 39.2745, match: false },
];

const ROUTE: [number, number][] = [
  [-6.7781, 39.2601],
  [-6.7772, 39.2611],
  [-6.7760, 39.2622],
  [-6.7748, 39.2630],
  [-6.7735, 39.2644],
  [-6.7722, 39.2655],
];

const AGREED = 28_000;
const FEE = Math.round(AGREED * 0.08);

interface Step {
  clock: string;
  title: TP;
  body: TP;
  ms: number;
}

const STEPS: Step[] = [
  {
    clock: "00:00",
    title: ["Fatma posts a job", "Fatma anatuma kazi"],
    body: ["One sentence, in Swahili. No form, no address — her phone drops the pin.", "Sentensi moja, kwa Kiswahili. Hakuna fomu wala anwani — simu inaweka alama."],
    ms: 3400,
  },
  {
    clock: "00:02",
    title: ["KAZI Assist prices it", "Msaidizi wa KAZI anaweka bei"],
    body: ["Category, duration and a fair range for Dar es Salaam, in under two seconds.", "Aina, muda na bei ya haki kwa Dar es Salaam, chini ya sekunde mbili."],
    ms: 3200,
  },
  {
    clock: "00:03",
    title: ["The engine ranks who's nearby", "Injini inapanga walio karibu"],
    body: ["Seven weighted signals — distance is only one of them.", "Vigezo saba vyenye uzito — umbali ni kimoja tu."],
    ms: 3600,
  },
  {
    clock: "00:04",
    title: ["Offered to Amina, for 45 seconds", "Amina anapewa, kwa sekunde 45"],
    body: ["One worker at a time, so nobody races and nobody is spammed.", "Mfanyakazi mmoja kwa wakati, hakuna kushindana wala usumbufu."],
    ms: 3800,
  },
  {
    clock: "00:22",
    title: ["Amina is busy. It moves on.", "Amina ana kazi. Inasonga mbele."],
    body: ["Nobody chases it — the next best match gets the offer automatically.", "Hakuna anayefuatilia — anayefuata anapata moja kwa moja."],
    ms: 3200,
  },
  {
    clock: "00:31",
    title: ["Juma accepts", "Juma anakubali"],
    body: ["Fatma sees who is coming: name, rating, verification and ETA.", "Fatma anaona anayekuja: jina, nyota, uthibitisho na muda."],
    ms: 3200,
  },
  {
    clock: "00:33",
    title: ["Payment held — not paid", "Malipo yameshikiliwa — hayajalipwa"],
    body: ["She pays by mobile money. KAZI holds it; Juma can see it is there.", "Analipa kwa pesa ya simu. KAZI inashikilia; Juma anaona yapo."],
    ms: 3200,
  },
  {
    clock: "00:40",
    title: ["On the way", "Yuko njiani"],
    body: ["Live location the whole way. Call and chat without sharing numbers.", "Mahali hai njia nzima. Piga na chati bila kutoa namba."],
    ms: 4600,
  },
  {
    clock: "3:12:05",
    title: ["Done. Money released.", "Imekamilika. Malipo yametolewa."],
    body: ["Fatma confirms. Juma is paid, KAZI keeps 8%, and they review each other.", "Fatma anathibitisha. Juma analipwa, KAZI inabaki na 8%, wanakadiriana."],
    ms: 6000,
  },
];

const tsh = (n: number) => `TSh ${n.toLocaleString("en-US")}`;

export function JobSimulation() {
  const t = useT();
  const { theme } = useSession();
  const [step, setStep] = useState(0);
  const [progress, setProgress] = useState(0);
  const [playing, setPlaying] = useState(false);
  const [started, setStarted] = useState(false);
  const root = useRef<HTMLDivElement>(null);

  // Start the first time the stage is properly on screen.
  useEffect(() => {
    const el = root.current;
    if (!el || started) return;
    const io = new IntersectionObserver(
      ([e]) => {
        if (e.isIntersecting) {
          setStarted(true);
          setPlaying(true);
          io.disconnect();
        }
      },
      { threshold: 0.4 },
    );
    io.observe(el);
    return () => io.disconnect();
  }, [started]);

  // One clock drives everything: progress within the step, then the next step.
  // The step is advanced here rather than inside a state updater, because
  // React may run updaters twice and the run would then skip a step.
  const clock = useRef({ step: 0, progress: 0 });
  clock.current = { step, progress };

  useEffect(() => {
    if (!playing) return;
    let raf = 0;
    let last = performance.now();
    const tick = (now: number) => {
      const dt = now - last;
      last = now;
      const { step: s, progress: p } = clock.current;
      const next = p + dt / STEPS[s].ms;
      if (next < 1) {
        clock.current = { step: s, progress: next };
        setProgress(next);
      } else if (s < STEPS.length - 1) {
        clock.current = { step: s + 1, progress: 0 };
        setStep(s + 1);
        setProgress(0);
      } else {
        setProgress(1);
        setPlaying(false);
        return;
      }
      raf = requestAnimationFrame(tick);
    };
    raf = requestAnimationFrame(tick);
    return () => cancelAnimationFrame(raf);
  }, [playing]);

  const jump = (i: number) => {
    setStep(i);
    setProgress(0);
    setPlaying(true);
    setStarted(true);
  };

  const done = step === STEPS.length - 1 && progress >= 1;

  // Map state for the current step.
  const states: Record<string, SimState> = {};
  const notes: Record<string, string | undefined> = {};
  for (const w of WORKERS) states[w.id] = step >= 2 && w.match ? "candidate" : "idle";
  if (step === 3) {
    states.am = "offered";
    notes.am = `${Math.max(0, Math.round(45 - progress * 18))}s`;
  }
  if (step >= 4) {
    states.am = "declined";
    notes.am = step === 4 ? t(["Busy", "Ana kazi"] as const) : undefined;
  }
  if (step === 4) {
    states.jm = "offered";
    notes.jm = "45s";
  }
  if (step >= 5) {
    states.jm = "accepted";
    notes.jm = step === 5 ? t(["Accepted", "Amekubali"] as const) : undefined;
  }

  const radius = step >= 2 && step <= 4 ? 300 + Math.min(1, step === 2 ? progress * 1.4 : 1) * 1100 : null;
  const offerTo: [number, number] | null =
    step === 3 ? [WORKERS[0].lat, WORKERS[0].lng] : step === 4 ? [WORKERS[1].lat, WORKERS[1].lng] : null;
  const route = step === 7 ? ROUTE : null;

  const held = step >= 6;
  const released = step === 8 && progress > 0.35;

  return (
    <div ref={root} className="grid gap-6 lg:grid-cols-[minmax(0,380px)_minmax(0,1fr)] lg:gap-10">
      {/* Timeline */}
      <ol className="relative flex flex-col max-lg:order-2">
        <span aria-hidden className="absolute bottom-3 left-[15px] top-3 w-px bg-line" />
        {STEPS.map((s, i) => {
          const state = i < step ? "past" : i === step ? "now" : "next";
          return (
            <li key={s.clock + i}>
              <button
                onClick={() => jump(i)}
                className={`group relative flex w-full gap-4 rounded-2xl py-[10px] pl-0 pr-3 text-left transition-opacity ${
                  state === "next" ? "opacity-45 hover:opacity-80" : "opacity-100"
                }`}
              >
                <span
                  className={`relative z-[1] mt-[2px] grid h-[31px] w-[31px] flex-none place-items-center rounded-full border font-sans text-[11px] font-extrabold transition-colors ${
                    state === "now"
                      ? "border-accent bg-accent text-[#2b1d00]"
                      : state === "past"
                        ? "border-brand bg-brand text-brand-ink"
                        : "border-line bg-bg text-ink3"
                  }`}
                >
                  {state === "past" ? <Icon d="M5 12.5 10 17.5 19.5 7" size={13} width={3} /> : i + 1}
                </span>
                <span className="min-w-0 flex-1">
                  <span className="flex items-baseline justify-between gap-3">
                    <span className="font-sans text-[15px] font-bold text-ink">{t(s.title)}</span>
                    <span className="flex-none font-sans text-[12px] font-semibold tabular-nums text-ink3">{s.clock}</span>
                  </span>
                  {state === "now" && (
                    <>
                      <span className="kz-up mt-1 block font-sans text-[13.5px] font-medium leading-[1.55] text-ink2">
                        {t(s.body)}
                      </span>
                      <span className="mt-3 block h-[3px] overflow-hidden rounded-full bg-line">
                        <span className="block h-full bg-accent" style={{ width: `${progress * 100}%` }} />
                      </span>
                    </>
                  )}
                </span>
              </button>
            </li>
          );
        })}
        <li className="mt-4 flex gap-2 pl-[47px]">
          <button
            onClick={() => (done ? jump(0) : setPlaying((p) => !p))}
            className="kz-btn kz-btn-sm kz-btn-secondary"
          >
            <Icon d={done ? "M4 12a8 8 0 1 0 2.3-5.6M4 4v4h4" : playing ? "M8 5v14M16 5v14" : "M7 4.5v15l12-7.5z"} size={14} width={2.4} />
            {done ? t(["Replay", "Rudia"] as const) : playing ? t(["Pause", "Simamisha"] as const) : t(["Play", "Cheza"] as const)}
          </button>
        </li>
      </ol>

      {/* Stage */}
      <div className="flex min-w-0 flex-col gap-3 max-lg:order-1">
        <div className="relative h-[460px] overflow-hidden rounded-3xl border border-line bg-surface2 shadow-[var(--shadow)] sm:h-[540px]">
          <SimMap
            theme={theme}
            home={HOME}
            workers={
              // After the drive he is at the door, not back where he started.
              step === 8 ? WORKERS.map((w) => (w.id === "jm" ? { ...w, lat: HOME[0] - 0.0009, lng: HOME[1] + 0.0012 } : w)) : WORKERS
            }
            states={states}
            notes={notes}
            radius={radius}
            offerTo={offerTo}
            route={route}
            progress={step === 7 ? progress : 0}
          />


          <div className="absolute left-4 top-4 flex items-center gap-2 rounded-full border border-line bg-surface/90 px-3 py-[6px] font-sans text-[12px] font-semibold text-ink2 shadow-[var(--shadowSm)] backdrop-blur">
            <span className="h-[6px] w-[6px] rounded-full bg-accent" />
            {t(["Simulation · Mikocheni, Dar es Salaam", "Mfano · Mikocheni, Dar es Salaam"] as const)}
          </div>
          <div className="absolute right-4 top-4 rounded-full border border-line bg-surface/90 px-3 py-[6px] font-sans text-[12px] font-bold tabular-nums text-ink shadow-[var(--shadowSm)] backdrop-blur">
            T+{STEPS[step].clock}
          </div>

          {/* Customer's phone view */}
          <div className="absolute bottom-4 left-4 right-4 sm:right-auto sm:w-[340px]">
            <PhoneCard step={step} progress={progress} />
          </div>
        </div>

        {/* Ledger */}
        <div className="grid grid-cols-2 overflow-hidden rounded-2xl border border-line bg-surface sm:grid-cols-4">
          <Ledger label={t(["Agreed price", "Bei iliyokubaliwa"] as const)} value={step >= 5 ? tsh(AGREED) : "—"} on={step >= 5} />
          <Ledger label={t(["Held by KAZI", "Imeshikiliwa"] as const)} value={held && !released ? tsh(AGREED) : held ? "TSh 0" : "—"} on={held && !released} tone="amber" />
          <Ledger label={t(["Paid to Juma · 92%", "Kwa Juma · 92%"] as const)} value={released ? tsh(AGREED - FEE) : "—"} on={released} tone="green" />
          <Ledger label={t(["KAZI fee · 8%", "Ada ya KAZI · 8%"] as const)} value={released ? tsh(FEE) : "—"} on={released} tone="green" />
        </div>
      </div>
    </div>
  );
}

function Ledger({ label, value, on, tone }: { label: string; value: string; on: boolean; tone?: "amber" | "green" }) {
  const color = !on ? "text-ink3" : tone === "amber" ? "text-accent-ink" : tone === "green" ? "text-brand" : "text-ink";
  return (
    <div className="border-line p-4 [&:not(:last-child)]:border-r max-sm:[&:nth-child(2)]:border-r-0 max-sm:[&:nth-child(-n+2)]:border-b">
      <p className="font-sans text-[11px] font-bold uppercase tracking-[0.08em] text-ink3">{label}</p>
      <p className={`mt-1 font-display text-[20px] font-bold tabular-nums tracking-[-0.02em] transition-colors duration-500 ${color}`}>{value}</p>
    </div>
  );
}

const SENTENCE = "Nataka mtu wa kukata nyasi na kusafisha uwanja leo";

function PhoneCard({ step, progress }: { step: number; progress: number }) {
  const t = useT();
  const shell = "kz-up rounded-[20px] border border-line bg-surface/95 p-4 shadow-[var(--shadowLg)] backdrop-blur";

  if (step === 0) {
    const shown = SENTENCE.slice(0, Math.ceil(SENTENCE.length * Math.min(1, progress * 1.4)));
    return (
      <div className={shell} key="s0">
        <Label>{t(["Fatma · new job", "Fatma · kazi mpya"] as const)}</Label>
        <p className="mt-2 min-h-[48px] font-sans text-[15px] font-semibold leading-[1.45] text-ink">
          &ldquo;{shown}
          <span className="ml-[1px] inline-block h-[16px] w-[2px] translate-y-[2px] animate-pulse bg-accent" />
          &rdquo;
        </p>
        <p className="mt-2 font-sans text-[12px] text-ink3">&ldquo;I want someone to cut the grass and clear the yard today&rdquo;</p>
      </div>
    );
  }
  if (step === 1) {
    return (
      <div className={shell} key="s1">
        <Label>KAZI Assist</Label>
        <div className="mt-3 grid grid-cols-3 gap-2">
          {(
            [
              [["Service", "Huduma"], ["Gardening", "Bustani"]],
              [["Time", "Muda"], ["~3 hours", "~saa 3"]],
              [["Fair price", "Bei"], ["20k–35k", "20k–35k"]],
            ] as const
          ).map(([k, v]) => (
            <div key={k[0]} className="rounded-xl bg-surface2 px-3 py-2">
              <p className="font-sans text-[10px] font-bold uppercase tracking-[0.08em] text-ink3">{t(k)}</p>
              <p className="mt-[2px] whitespace-nowrap font-sans text-[13.5px] font-bold text-ink">{t(v)}</p>
            </div>
          ))}
        </div>
      </div>
    );
  }
  if (step === 2) {
    return (
      <div className={shell} key="s2">
        <Label>{t(["Ranked for this job", "Wamepangwa kwa kazi hii"] as const)}</Label>
        {[
          ["AM", "Amina M.", "5.0", "0.87 km", 0.91],
          ["JM", "Juma M.", "4.7", "0.89 km", 0.86],
        ].map(([i, n, r, d, s]) => (
          <div key={i as string} className="mt-2 flex items-center gap-3">
            <span className="grid h-8 w-8 place-items-center rounded-full bg-surface2 font-display text-[11px] font-bold">{i}</span>
            <div className="min-w-0 flex-1">
              <p className="font-sans text-[13.5px] font-bold text-ink">{n}</p>
              <p className="flex items-center gap-1 font-sans text-[11.5px] text-ink3">
                <Star size={10} /> {r} · {d}
              </p>
            </div>
            <div className="w-20">
              <div className="h-[5px] overflow-hidden rounded-full bg-surface2">
                <div className="h-full rounded-full bg-brand transition-[width] duration-700" style={{ width: `${(s as number) * 100 * Math.min(1, progress * 2)}%` }} />
              </div>
              <p className="mt-1 text-right font-sans text-[10.5px] font-bold text-ink2">{(s as number).toFixed(2)}</p>
            </div>
          </div>
        ))}
      </div>
    );
  }
  if (step === 3 || step === 4) {
    const who = step === 3 ? "Amina" : "Juma";
    return (
      <div className={shell} key={"s" + step}>
        <Label>{t(["Finding your worker", "Tunatafuta mfanyakazi"] as const)}</Label>
        <div className="mt-3 flex items-center gap-3">
          <Countdown value={step === 3 ? 1 - progress * 0.4 : 1 - progress * 0.2} />
          <div>
            <p className="font-sans text-[14px] font-bold text-ink">
              {t([`Waiting for ${who}…`, `Tunamsubiri ${who}…`] as const)}
            </p>
            <p className="font-sans text-[12px] text-ink3">
              {step === 3
                ? t(["If she can't, the next match gets it.", "Asipoweza, anayefuata atapata."] as const)
                : t(["Amina declined — offered to Juma.", "Amina amekataa — Juma amepewa."] as const)}
            </p>
          </div>
        </div>
      </div>
    );
  }
  if (step >= 5 && step <= 7) {
    return (
      <div className={shell} key="s5">
        <Label>
          {step === 5
            ? t(["Worker found", "Mfanyakazi amepatikana"] as const)
            : step === 6
              ? t(["Payment held safely", "Malipo yameshikiliwa"] as const)
              : t(["Juma is on the way", "Juma yuko njiani"] as const)}
        </Label>
        <div className="mt-3 flex items-center gap-3">
          <span className="grid h-11 w-11 place-items-center rounded-full bg-brand font-display text-[13px] font-bold text-brand-ink">JM</span>
          <div className="min-w-0 flex-1">
            <p className="font-sans text-[14.5px] font-bold text-ink">Juma Msangi</p>
            <p className="flex items-center gap-1 font-sans text-[12px] text-ink3">
              <Star size={10} /> 4.7 · {t(["ID verified", "Utambulisho umethibitishwa"] as const)}
            </p>
          </div>
          <div className="text-right">
            <p className="font-display text-[18px] font-semibold tabular-nums text-ink">
              {step === 7 ? `${Math.max(1, Math.round(6 - progress * 5))} min` : tsh(AGREED)}
            </p>
            <p className="font-sans text-[11px] text-ink3">{step === 7 ? "ETA" : t(["agreed", "imekubaliwa"] as const)}</p>
          </div>
        </div>
      </div>
    );
  }
  return (
    <div className={shell} key="s8">
      <Label>{t(["Job complete", "Kazi imekamilika"] as const)}</Label>
      <div className="mt-3 flex items-center gap-3">
        <span className="grid h-11 w-11 place-items-center rounded-full bg-brand text-brand-ink">
          <Icon d="M5 12.5 10 17.5 19.5 7" size={20} width={3} />
        </span>
        <div className="flex-1">
          <p className="font-sans text-[14.5px] font-bold text-ink">{t(["Released to Juma", "Imetolewa kwa Juma"] as const)}</p>
          <p className="font-sans text-[12px] text-ink3">{t(["Rate your experience", "Kadiria huduma"] as const)}</p>
        </div>
        <span className="flex gap-[2px]">
          {[0, 1, 2, 3, 4].map((i) => (
            <span key={i} className="transition-opacity duration-300" style={{ opacity: progress > 0.4 + i * 0.08 ? 1 : 0.2 }}>
              <Star size={14} />
            </span>
          ))}
        </span>
      </div>
    </div>
  );
}

function Label({ children }: { children: React.ReactNode }) {
  return <p className="font-sans text-[10.5px] font-extrabold uppercase tracking-[0.12em] text-brand">{children}</p>;
}

function Countdown({ value }: { value: number }) {
  const r = 18;
  const c = 2 * Math.PI * r;
  return (
    <span className="relative grid h-12 w-12 flex-none place-items-center">
      <svg viewBox="0 0 44 44" className="absolute inset-0 -rotate-90">
        <circle cx="22" cy="22" r={r} fill="none" stroke="var(--line)" strokeWidth="3" />
        <circle cx="22" cy="22" r={r} fill="none" stroke="var(--accent)" strokeWidth="3" strokeLinecap="round" strokeDasharray={c} strokeDashoffset={c * (1 - value)} />
      </svg>
      <span className="font-sans text-[12px] font-bold tabular-nums text-ink">{Math.round(value * 45)}</span>
    </span>
  );
}
