"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { api, type Earnings } from "@/lib/api";
import { tsh } from "@/lib/domain";
import { useT } from "@/lib/session";
import { useSynced } from "@/lib/live";

/**
 * What the worker has made: the week, the month, what KAZI owes them and
 * where it will be sent, and the latest paid jobs. Same numbers as the app.
 */
export function EarningsPanel() {
  const t = useT();
  const [e, setE] = useState<Earnings | null>(null);
  const [tick, setTick] = useState(0);
  useEffect(() => {
    api.earnings().then(setE).catch(() => setE(null));
  }, [tick]);
  useSynced(["jobs", "worker", "payment_methods"], () => setTick((n) => n + 1));
  if (!e) return null;

  const STATE: Record<string, [string, string, string]> = {
    paid_out: ["Paid out", "Imelipwa", "bg-success-soft text-success"],
    refunded: ["Refunded", "Imerudishwa", "bg-danger-soft text-danger"],
    owed: ["On its way", "Inakuja", "bg-accent-soft text-accent-ink"],
  };

  return (
    <section data-testid="earnings">
      <h2 className="mb-4 font-display text-[21px] font-bold tracking-[-0.025em]">{t(["Earnings", "Mapato"] as const)}</h2>
      <div className="grid gap-3 sm:grid-cols-[1.2fr_1fr]">
        <div className="rounded-2xl bg-gradient-to-br from-brand-fill to-brand-fill-deep p-5 text-white">
          <p className="font-sans text-[13px] font-bold text-white/75">{t(["This week", "Wiki hii"] as const)}</p>
          <p className="mt-1 font-display text-[32px] font-extrabold leading-none tracking-[-0.03em] tabular-nums">{tsh(e.earned_week)}</p>
          <div className="mt-4 grid grid-cols-3 gap-2 font-sans">
            {([["This month", "Mwezi huu", tsh(e.earned_month)], ["All time", "Jumla", tsh(e.earned_all)], ["Jobs done", "Kazi", String(e.completed_jobs)]] as const).map(([en, sw, v]) => (
              <div key={en}>
                <p className="text-[11.5px] font-bold text-white/70">{t([en, sw] as const)}</p>
                <p className="text-[14.5px] font-extrabold tabular-nums">{v}</p>
              </div>
            ))}
          </div>
        </div>
        <div className="flex flex-col justify-between rounded-2xl border border-line bg-surface p-5">
          <div className="grid grid-cols-2 gap-3">
            <div>
              <p className="font-sans text-[12px] font-bold text-ink3">{t(["Owed to you", "Unadai"] as const)}</p>
              <p className={`font-display text-[22px] font-extrabold tabular-nums ${e.owed ? "text-brand" : "text-ink"}`}>{tsh(e.owed)}</p>
            </div>
            <div>
              <p className="font-sans text-[12px] font-bold text-ink3">{t(["Paid out", "Umelipwa"] as const)}</p>
              <p className="font-display text-[22px] font-extrabold tabular-nums text-ink">{tsh(e.paid_out)}</p>
            </div>
          </div>
          <Link href="/account" className={`mt-4 font-sans text-[13px] font-bold ${e.payout_to ? "text-ink2" : "text-danger"}`}>
            {e.payout_to
              ? t([`Paid to ${e.payout_to}`, `Hulipwa kwa ${e.payout_to}`] as const)
              : t(["Add mobile money so KAZI can pay you →", "Ongeza pesa ya simu ili KAZI ikulipe →"] as const)}
          </Link>
        </div>
      </div>
      {e.jobs.length > 0 && (
        <ul className="mt-3 divide-y divide-line overflow-hidden rounded-2xl border border-line bg-surface">
          {e.jobs.slice(0, 5).map((r) => {
            const [en, sw, tone] = STATE[r.state] ?? STATE.owed;
            return (
              <li key={r.job_id}>
                <Link href={`/jobs/${r.job_id}`} className="flex items-center gap-3 px-4 py-3 no-underline hover:bg-surface2">
                  <div className="min-w-0 flex-1">
                    <p className="truncate font-sans text-[14.5px] font-bold text-ink">{r.task}</p>
                    <p className="font-sans text-[12.5px] text-ink3">
                      {r.date ? new Date(r.date).toLocaleDateString() + " · " : ""}
                      {tsh(r.price)} − {t(["fee", "ada"] as const)} {tsh(r.fee)}
                    </p>
                  </div>
                  <div className="text-right">
                    <p className={`font-sans text-[14.5px] font-extrabold tabular-nums ${r.state === "refunded" ? "text-ink3 line-through" : "text-ink"}`}>{tsh(r.take_home)}</p>
                    <span className={`rounded-full px-2 py-[2px] font-sans text-[11px] font-bold ${tone}`}>{t([en, sw] as const)}</span>
                  </div>
                </Link>
              </li>
            );
          })}
        </ul>
      )}
    </section>
  );
}
