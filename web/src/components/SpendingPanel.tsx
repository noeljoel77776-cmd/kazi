"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { api } from "@/lib/api";
import { tsh } from "@/lib/domain";
import { useSession, useT } from "@/lib/session";
import type { Spending } from "@/lib/types";
import { useSynced } from "@/lib/live";

const MONTHS: Record<"en" | "sw", string[]> = {
  en: ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"],
  sw: ["Jan", "Feb", "Mac", "Apr", "Mei", "Jun", "Jul", "Ago", "Sep", "Okt", "Nov", "Des"],
};

export function useSpending(enabled = true) {
  const [data, setData] = useState<Spending | null>(null);
  const [tick, setTick] = useState(0);
  useEffect(() => {
    if (!enabled) return;
    api.spending().then(setData).catch(() => setData(null));
  }, [enabled, tick]);
  useSynced(["jobs", "billing"], () => setTick((n) => n + 1));
  return data;
}

/** "TSh X to pay" — finished jobs waiting for this customer. Shown on home and in Account. */
export function PaymentDue({ spending }: { spending: Spending | null }) {
  const t = useT();
  if (!spending || spending.to_pay.length === 0) return null;
  return (
    <div className="rounded-[22px] border border-accent/50 bg-accent-soft p-5">
      <p className="font-sans text-[16px] font-extrabold text-accent-ink">
        {t([`${tsh(spending.to_pay_total)} to pay`, `${tsh(spending.to_pay_total)} ya kulipa`] as const)}
      </p>
      <p className="mt-1 font-sans text-[13.5px] font-medium text-accent-ink">
        {t([
          "Finished work waiting for you to pay. The worker is paid once you do.",
          "Kazi iliyokamilika inasubiri ulipe. Fundi analipwa ukishalipa.",
        ] as const)}
      </p>
      <ul className="mt-3 flex flex-col gap-2">
        {spending.to_pay.map((j) => (
          <li key={j.job_id} className="flex items-center gap-3 rounded-xl bg-surface px-4 py-3">
            <span className="min-w-0 flex-1 truncate font-sans text-[14px] font-bold text-ink">{j.task}</span>
            <Link href={`/jobs/${j.job_id}`} className="kz-btn kz-btn-primary kz-btn-sm no-underline hover:no-underline">
              {t([`Pay ${tsh(j.amount)}`, `Lipa ${tsh(j.amount)}`] as const)}
            </Link>
          </li>
        ))}
      </ul>
    </div>
  );
}

/** What a customer has spent: the total, this month against last, six months, by service, payments. */
export function SpendingPanel({ spending: s }: { spending: Spending | null }) {
  const t = useT();
  const { lang } = useSession();
  if (!s) return null;
  const peak = Math.max(1, ...s.by_month.map((m) => m.total));
  const change = s.last_month ? (s.this_month - s.last_month) / s.last_month : null;
  return (
    <section className="flex flex-col gap-4">
      <h2 className="font-display text-[18px] font-bold tracking-[-0.02em]">{t(["Your spending", "Matumizi yako"] as const)}</h2>
      <PaymentDue spending={s} />

      <div className="rounded-[22px] bg-brand-panel p-6 text-white">
        <p className="font-sans text-[13px] font-bold text-white/75">{t(["Spent on KAZI", "Umetumia KAZI"] as const)}</p>
        <p className="mt-1 font-display text-[34px] font-extrabold tabular-nums tracking-[-0.03em]">{tsh(s.total)}</p>
        <p className="font-sans text-[13px] font-semibold text-white/75">
          {t([
            `${s.jobs_paid} ${s.jobs_paid === 1 ? "job" : "jobs"} paid · about ${tsh(s.average)} each`,
            `Kazi ${s.jobs_paid} zimelipwa · takriban ${tsh(s.average)} kila moja`,
          ] as const)}
        </p>
        <div className="mt-4 grid grid-cols-2 gap-4">
          <div>
            <p className="font-sans text-[12px] font-semibold text-white/70">{t(["This month", "Mwezi huu"] as const)}</p>
            <p className="font-sans text-[16px] font-extrabold">{tsh(s.this_month)}</p>
          </div>
          <div>
            <p className="font-sans text-[12px] font-semibold text-white/70">{t(["Last month", "Mwezi uliopita"] as const)}</p>
            <p className="font-sans text-[16px] font-extrabold">{tsh(s.last_month)}</p>
          </div>
        </div>
        {change !== null && (
          <p className="mt-3 font-sans text-[12.5px] font-bold text-white/85">
            {change >= 0
              ? t([`${Math.round(change * 100)}% more than last month`, `${Math.round(change * 100)}% zaidi ya mwezi uliopita`] as const)
              : t([`${Math.round(-change * 100)}% less than last month`, `${Math.round(-change * 100)}% chini ya mwezi uliopita`] as const)}
          </p>
        )}
      </div>

      <div className="grid gap-4 sm:grid-cols-2">
        <div className="rounded-[22px] border border-line bg-surface p-5">
          <p className="font-sans text-[13px] font-bold text-ink2">{t(["Last six months", "Miezi sita iliyopita"] as const)}</p>
          <div className="mt-4 flex h-[130px] items-end gap-2">
            {s.by_month.map((m, i) => (
              <div key={m.month} className="flex flex-1 flex-col items-center justify-end gap-1">
                {m.total > 0 && <span className="font-sans text-[10.5px] font-bold text-ink3">{Math.round(m.total / 1000)}k</span>}
                <div
                  className={`w-full rounded-md ${i === s.by_month.length - 1 ? "bg-brand" : "bg-brand-soft"}`}
                  style={{ height: 4 + (86 * m.total) / peak }}
                />
                <span className="font-sans text-[11.5px] font-bold text-ink2">{MONTHS[lang === "sw" ? "sw" : "en"][Number(m.month.slice(5)) - 1]}</span>
              </div>
            ))}
          </div>
        </div>
        <div className="rounded-[22px] border border-line bg-surface p-5">
          <p className="font-sans text-[13px] font-bold text-ink2">{t(["By service", "Kwa huduma"] as const)}</p>
          {s.by_service.length === 0 ? (
            <p className="mt-4 font-sans text-[13.5px] text-ink3">{t(["Nothing paid yet.", "Bado hakuna malipo."] as const)}</p>
          ) : (
            <ul className="mt-3 flex flex-col gap-3">
              {s.by_service.slice(0, 5).map((x) => (
                <li key={x.slug}>
                  <div className="flex items-baseline justify-between gap-3">
                    <span className="font-sans text-[14px] font-bold text-ink">{lang === "sw" ? x.name_sw : x.name_en}</span>
                    <span className="font-sans text-[13.5px] font-extrabold tabular-nums text-ink">{tsh(x.total)}</span>
                  </div>
                  <div className="mt-1 h-1.5 overflow-hidden rounded-full bg-surface2">
                    <div className="h-full rounded-full bg-brand" style={{ width: `${s.total ? (100 * x.total) / s.total : 0}%` }} />
                  </div>
                </li>
              ))}
            </ul>
          )}
        </div>
      </div>

      {s.recent.length > 0 && (
        <div className="overflow-hidden rounded-[22px] border border-line bg-surface">
          <p className="px-5 pt-4 font-sans text-[13px] font-bold text-ink2">{t(["Payments", "Malipo"] as const)}</p>
          <ul className="mt-2 divide-y divide-line">
            {s.recent.slice(0, 8).map((p) => (
              <li key={p.job_id + p.date}>
                <Link href={`/jobs/${p.job_id}`} className="flex items-center gap-3 px-5 py-3 no-underline hover:bg-surface2 hover:no-underline">
                  <span className="min-w-0 flex-1">
                    <span className="block truncate font-sans text-[14px] font-bold text-ink">{p.task}</span>
                    <span className="block font-sans text-[12.5px] text-ink3">
                      {lang === "sw" ? p.service_sw : p.service_en} · {new Date(p.date).toLocaleDateString(lang === "sw" ? "sw-TZ" : "en-GB", { day: "numeric", month: "short" })}
                    </span>
                  </span>
                  <span className={`font-sans text-[14px] font-extrabold tabular-nums ${p.status === "refunded" ? "text-ink3 line-through" : "text-ink"}`}>{tsh(p.amount)}</span>
                </Link>
              </li>
            ))}
          </ul>
        </div>
      )}
      {s.refunded > 0 && (
        <p className="font-sans text-[12.5px] text-ink3">
          {t([`${tsh(s.refunded)} refunded to you — not counted as spent.`, `${tsh(s.refunded)} umerudishiwa — haihesabiwi kama matumizi.`] as const)}
        </p>
      )}
    </section>
  );
}
