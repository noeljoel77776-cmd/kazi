"use client";

import { useEffect, useState } from "react";
import { api, ApiError } from "@/lib/api";
import { tsh } from "@/lib/domain";
import { useSession, useT } from "@/lib/session";
import type { Billing, PaymentMethod } from "@/lib/types";
import { useSynced } from "@/lib/live";

/**
 * Plan & fees: pay KAZI per job, or a weekly/monthly plan — KAZI Plus for
 * customers (no service fee), KAZI Pro for workers (keep 100%). A first plan
 * starts with free days.
 */
export function PlanPanel({ methods }: { methods: PaymentMethod[] }) {
  const t = useT();
  const { lang } = useSession();
  const [b, setB] = useState<Billing | null>(null);
  const [busy, setBusy] = useState(false);
  const [confirm, setConfirm] = useState(false);
  const [cycle, setCycle] = useState<"week" | "month">("month");
  const [error, setError] = useState<string | null>(null);

  const [tick, setTick] = useState(0);
  useEffect(() => {
    api.billing().then(setB).catch(() => setB(null));
  }, [tick]);
  // Started or cancelled on a phone: this page shows it at once.
  useSynced(["billing", "jobs"], () => setTick((n) => n + 1));

  if (!b) return null;
  const worker = b.role === "worker";
  const pct = `${Math.round(b.fee_rate * 100)}%`;
  const current = b.current;
  const method = methods.find((m) => m.is_default) ?? methods[0];
  const price = b.plan.prices[cycle];
  const per = (c: "week" | "month") => (c === "week" ? t(["week", "wiki"] as const) : t(["month", "mwezi"] as const));
  const saving = b.plan.prices.week > 0 ? Math.round(100 - (100 * b.plan.prices.month) / ((b.plan.prices.week * 30) / 7)) : 0;
  const date = (iso: string) =>
    new Date(iso).toLocaleDateString(lang === "sw" ? "sw-TZ" : "en-GB", { day: "numeric", month: "short", year: "numeric" });

  async function run(action: () => Promise<Billing>) {
    setBusy(true);
    setError(null);
    try {
      setB(await action());
      setConfirm(false);
    } catch (e) {
      setError(e instanceof ApiError ? e.message : String(e));
    } finally {
      setBusy(false);
    }
  }

  const perks = [
    worker
      ? t(["Keep 100% of every job — no commission", "Baki na 100% ya kila kazi — hakuna kamisheni"] as const)
      : t(["No service fee on any job", "Hakuna ada ya huduma kwa kazi yoyote"] as const),
    ...(b.plan.break_even > 0
      ? [
          worker
            ? t([`Worth it once you earn ${tsh(b.plan.break_even)} a month`, `Inafaa ukipata ${tsh(b.plan.break_even)} kwa mwezi`] as const)
            : t([`Worth it once you spend ${tsh(b.plan.break_even)} a month`, `Inafaa ukitumia ${tsh(b.plan.break_even)} kwa mwezi`] as const),
        ]
      : []),
    t(["Cancel any time", "Sitisha wakati wowote"] as const),
  ];

  return (
    <section className="flex flex-col gap-4" data-testid="plan-panel">
      <div>
        <h2 className="font-display text-[18px] font-bold tracking-[-0.02em]">{t(["Plan & fees", "Mpango na ada"] as const)}</h2>
        <p className="mt-1 font-sans text-[13.5px] text-ink2">
          {worker
            ? t(["Pay per job, or a plan and keep everything you earn.", "Lipa kwa kila kazi, au mpango na ubaki na kila unachopata."] as const)
            : t(["Pay per job, or a plan with no fees on your jobs.", "Lipa kwa kila kazi, au mpango bila ada kwa kazi zako."] as const)}
        </p>
      </div>

      {current === null && b.fees_last_30_days > 0 && (
        <p className="rounded-[22px] bg-accent-soft p-4 font-sans text-[14px] font-bold text-accent-ink">
          {b.fees_last_30_days > b.plan.price
            ? t([
                `You paid ${tsh(b.fees_last_30_days)} in fees in the last 30 days. With ${b.plan.name} you would have paid ${tsh(b.plan.price)} — and kept ${tsh(b.fees_last_30_days - b.plan.price)}.`,
                `Ulilipa ${tsh(b.fees_last_30_days)} za ada siku 30 zilizopita. Ukiwa na ${b.plan.name} ungelipa ${tsh(b.plan.price)} — na kubaki na ${tsh(b.fees_last_30_days - b.plan.price)}.`,
              ] as const)
            : t([
                `You paid ${tsh(b.fees_last_30_days)} in fees in the last 30 days.`,
                `Ulilipa ${tsh(b.fees_last_30_days)} za ada siku 30 zilizopita.`,
              ] as const)}
        </p>
      )}

      <div className="grid gap-3 sm:grid-cols-2">
        <Option
          selected={current === null}
          title={t(["Pay per job", "Lipa kwa kila kazi"] as const)}
          price={t(["No regular cost", "Hakuna gharama ya kila mara"] as const)}
          lines={[
            worker
              ? t([`KAZI keeps ${pct} of each job`, `KAZI inachukua ${pct} ya kila kazi`] as const)
              : t([`A ${pct} service fee on each job`, `Ada ya huduma ya ${pct} kwa kila kazi`] as const),
          ]}
        />
        <Option
          selected={current !== null}
          highlight
          badge={current === null && b.trial_days > 0 ? t([`First ${b.trial_days} days free`, `Siku ${b.trial_days} za kwanza bure`] as const) : undefined}
          title={b.plan.name}
          price={current ? `${tsh(current.price)} / ${per(current.cycle)}` : `${tsh(price)} / ${per(cycle)}`}
          lines={perks}
        >
          {current === null && (
            <div className="mt-3 grid grid-cols-2 gap-1 rounded-full bg-surface2 p-1" role="radiogroup">
              {(["week", "month"] as const).map((c) => (
                <button
                  key={c}
                  role="radio"
                  aria-checked={cycle === c}
                  onClick={() => setCycle(c)}
                  className={`rounded-full px-3 py-2 font-sans text-[12.5px] font-bold ${cycle === c ? "bg-surface text-ink shadow-[var(--shadowSm)]" : "text-ink2"}`}
                >
                  {c === "week"
                    ? t([`Weekly · ${tsh(b.plan.prices.week)}`, `Wiki · ${tsh(b.plan.prices.week)}`] as const)
                    : saving > 0
                      ? t([`Monthly · save ${saving}%`, `Mwezi · okoa ${saving}%`] as const)
                      : t(["Monthly", "Mwezi"] as const)}
                </button>
              ))}
            </div>
          )}
        </Option>
      </div>

      {error && (
        <p role="alert" className="rounded-xl border border-danger bg-danger-soft p-3 font-sans text-[13px] font-semibold text-danger">
          {error}
        </p>
      )}

      {current === null ? (
        !method ? (
          <p className="rounded-xl bg-surface2 p-4 font-sans text-[13.5px] font-semibold text-ink2">
            {t([
              `Add a mobile money number below to start ${b.plan.name}.`,
              `Ongeza namba ya pesa kwa simu hapa chini ili kuanza ${b.plan.name}.`,
            ] as const)}
          </p>
        ) : confirm ? (
          <div className="rounded-[22px] border border-brand bg-brand-soft p-5">
            <p className="font-sans text-[14px] font-semibold text-ink">
              {b.trial_days > 0
                ? t([
                    `The first ${b.trial_days} days are free — nothing is charged today. After that ${tsh(price)} a ${per(cycle)} from ${method.label} ${method.masked_ref}. Cancel before then and you pay nothing.`,
                    `Siku ${b.trial_days} za kwanza ni bure — hakuna malipo leo. Baada ya hapo ${tsh(price)} kwa ${per(cycle)} kutoka ${method.label} ${method.masked_ref}. Sitisha kabla ya hapo na hulipi chochote.`,
                  ] as const)
                : t([
                    `${tsh(price)} is charged to ${method.label} ${method.masked_ref} now, and again every ${per(cycle)}. Cancel any time.`,
                    `${tsh(price)} zitatozwa kwenye ${method.label} ${method.masked_ref} sasa, na kila ${per(cycle)}. Sitisha wakati wowote.`,
                  ] as const)}
            </p>
            <div className="mt-4 flex gap-2">
              <button className="kz-btn kz-btn-primary" disabled={busy} onClick={() => run(() => api.subscribe(method.id, cycle))}>
                {b.trial_days > 0 ? t(["Start free", "Anza bure"] as const) : t([`Pay ${tsh(price)}`, `Lipa ${tsh(price)}`] as const)}
              </button>
              <button className="kz-btn kz-btn-secondary" disabled={busy} onClick={() => setConfirm(false)}>
                {t(["Not now", "Si sasa"] as const)}
              </button>
            </div>
          </div>
        ) : (
          <button className="kz-btn kz-btn-primary w-full" onClick={() => setConfirm(true)} data-testid="plan-subscribe">
            {b.trial_days > 0
              ? t([`Try ${b.plan.name} free for ${b.trial_days} days`, `Jaribu ${b.plan.name} bure siku ${b.trial_days}`] as const)
              : t([`Switch to ${b.plan.name} · ${tsh(price)}`, `Hamia ${b.plan.name} · ${tsh(price)}`] as const)}
          </button>
        )
      ) : (
        <div className="rounded-[22px] bg-brand-soft p-5">
          <p className="font-sans text-[15px] font-extrabold text-ink">
            {current.trial
              ? current.auto_renew
                ? t([`Free until ${date(current.renews_or_ends_at)}`, `Bure hadi ${date(current.renews_or_ends_at)}`] as const)
                : t([`Free trial ends on ${date(current.renews_or_ends_at)}`, `Majaribio ya bure yanaisha ${date(current.renews_or_ends_at)}`] as const)
              : current.auto_renew
                ? t([`${current.name} renews on ${date(current.renews_or_ends_at)}`, `${current.name} inaendelea tarehe ${date(current.renews_or_ends_at)}`] as const)
                : t([`${current.name} ends on ${date(current.renews_or_ends_at)}`, `${current.name} inaisha tarehe ${date(current.renews_or_ends_at)}`] as const)}
          </p>
          <p className="mt-1 font-sans text-[13px] text-ink2">
            {!current.auto_renew
              ? t(["After that you pay per job again.", "Baada ya hapo utalipa kwa kila kazi tena."] as const)
              : current.trial
                ? t([
                    `Then ${tsh(current.price)} each ${per(current.cycle)}. Cancel before then and you pay nothing.`,
                    `Kisha ${tsh(current.price)} kila ${per(current.cycle)}. Sitisha kabla ya hapo na hulipi chochote.`,
                  ] as const)
                : t([`${tsh(current.price)} is charged each ${per(current.cycle)}.`, `${tsh(current.price)} zinatozwa kila ${per(current.cycle)}.`] as const)}
          </p>
          <button
            className="kz-btn kz-btn-secondary kz-btn-sm mt-3"
            disabled={busy}
            onClick={() => run(current.auto_renew ? api.cancelPlan : api.resumePlan)}
          >
            {current.auto_renew ? t(["Cancel the plan", "Sitisha mpango"] as const) : t(["Keep the plan", "Endelea na mpango"] as const)}
          </button>
        </div>
      )}

      {b.charges.length > 0 && (
        <div className="overflow-hidden rounded-[22px] border border-line bg-surface">
          <p className="px-5 pt-4 font-sans text-[13px] font-bold text-ink2">{t(["Plan payments", "Malipo ya mpango"] as const)}</p>
          <ul className="mt-2 divide-y divide-line">
            {b.charges.map((c, i) => (
              <li key={i} className="flex items-center px-5 py-3">
                <span className="flex-1 font-sans text-[14px] font-bold text-ink">{date(c.date)}</span>
                <span className={`font-sans text-[14px] font-extrabold tabular-nums ${c.status === "paid" ? "text-ink" : "text-danger"}`}>
                  {c.status === "paid" ? tsh(c.amount) : t(["Failed", "Imeshindwa"] as const)}
                </span>
              </li>
            ))}
          </ul>
        </div>
      )}
    </section>
  );
}

function Option({
  selected,
  highlight,
  badge,
  title,
  price,
  lines,
  children,
}: {
  selected: boolean;
  highlight?: boolean;
  badge?: string;
  title: string;
  price: string;
  lines: string[];
  children?: React.ReactNode;
}) {
  return (
    <div className={`rounded-[22px] bg-surface p-5 ${selected ? "border-2 border-brand" : "border border-line"}`}>
      <div className="flex items-center gap-2">
        <p className="flex-1 font-display text-[18px] font-extrabold tracking-[-0.02em] text-ink">{title}</p>
        {badge && !selected && (
          <span className="rounded-full bg-accent-soft px-[10px] py-[3px] font-sans text-[11.5px] font-extrabold text-accent-ink">{badge}</span>
        )}
        {selected && <span className="rounded-full bg-brand px-[10px] py-[3px] font-sans text-[12px] font-black text-white">✓</span>}
      </div>
      <p className={`font-sans text-[15px] font-extrabold ${highlight ? "text-brand" : "text-ink2"}`}>{price}</p>
      <ul className="mt-3 flex flex-col gap-2">
        {lines.map((l) => (
          <li key={l} className="flex gap-2 font-sans text-[13.5px] leading-[1.4] text-ink2">
            <span className="font-black text-brand">✓</span>
            {l}
          </li>
        ))}
      </ul>
      {children}
    </div>
  );
}
