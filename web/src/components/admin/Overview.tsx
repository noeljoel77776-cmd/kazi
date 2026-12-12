"use client";

import { useState } from "react";
import { tsh } from "@/lib/domain";
import { BRIEFCASE, CASH, CLOCK, Icon, SHIELD, WARNING } from "../Icon";
import { admin } from "./adminApi";
import { Chart, Delta, ErrorBox, label, Loading, Panel, Pick, SectionHead, Stat, toneFor, useLoad } from "./kit";

/** Where each queue lives in the console. */
const QUEUES: { key: string; title: string; hint: string; go: string }[] = [
  { key: "registrations", title: "Registrations to review", hint: "New accounts waiting for an ID check", go: "registrations" },
  { key: "disputes", title: "Open disputes", hint: "Money is held until you decide", go: "trust" },
  { key: "complaints", title: "Reports from users", hint: "Complaints about a person or a job", go: "trust" },
  { key: "worker_verifications", title: "Worker badge requests", hint: "Identity, skill and trusted-worker checks", go: "trust" },
  { key: "flagged_reviews", title: "Flagged reviews", hint: "Held back by moderation", go: "trust" },
  { key: "fraud_alerts", title: "Fraud alerts", hint: "Accounts that look risky", go: "trust" },
  { key: "payouts", title: "Payouts to send", hint: "Workers waiting for their money", go: "money" },
  { key: "stuck_jobs", title: "Jobs with nobody after 24h", hint: "Customers still waiting for a worker", go: "jobs" },
];

const USERS = "M16 11a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM8 11a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM2.5 20c.6-3 2.8-4.5 5.5-4.5s4.9 1.5 5.5 4.5M13.5 16c.7-.4 1.6-.5 2.5-.5 2.7 0 4.9 1.5 5.5 4.5";
const TREND = "M3 17l6-6 4 4 8-8M15 7h6v6";

/** Bar colours for the status breakdown, matching the status badges. */
const STATUS_COLOUR: Record<string, string> = {
  success: "var(--success)",
  danger: "var(--danger)",
  warning: "var(--accent)",
  info: "var(--info)",
  neutral: "var(--ink3)",
  brand: "var(--brand)",
};

export function Overview({ go }: { go: (section: string, extra?: Record<string, string>) => void }) {
  const [days, setDays] = useState<"7" | "30" | "90">("30");
  const { data, error, loading } = useLoad(() => admin.overview(Number(days)), [days]);

  if (error) return <ErrorBox>{error}</ErrorBox>;
  if (!data) return loading ? <Loading /> : null;
  const k = data.kpis;
  const prev = data.previous ?? {};
  const period = `previous ${days} days`;
  const waiting = QUEUES.reduce((n, q) => n + (data.attention[q.key] ?? 0), 0);
  const cancelRate = k.jobs_window ? k.jobs_cancelled_window / k.jobs_window : 0;
  const prevCancelRate = prev.jobs_window ? prev.jobs_cancelled_window / prev.jobs_window : 0;
  const online = k.workers ? k.workers_online / k.workers : 0;
  const statuses = Object.entries(data.by_status).sort((a, b) => b[1] - a[1]);
  const statusTotal = statuses.reduce((n, [, v]) => n + v, 0) || 1;

  return (
    <div className="flex flex-col gap-6">
      <SectionHead
        title="Overview"
        subtitle="How KAZI is doing, and what needs a person right now."
        actions={<Pick label="Period" value={days} onChange={setDays} options={[["7", "Last 7 days"], ["30", "Last 30 days"], ["90", "Last 90 days"]]} />}
      />

      {/* Headline numbers for the period, each against the one before */}
      <div className="grid grid-cols-2 gap-3 xl:grid-cols-4">
        <Stat
          label="Booked value"
          icon={CASH}
          value={tsh(k.gmv_window)}
          delta={<Delta now={k.gmv_window} before={prev.gmv_window ?? 0} period={period} />}
          hint={`${tsh(k.gmv_total)} all time`}
        />
        <Stat
          label="KAZI revenue"
          icon={TREND}
          tone="success"
          value={tsh(k.revenue_window)}
          delta={<Delta now={k.revenue_window} before={prev.revenue_window ?? 0} period={period} />}
          hint={`${Math.round(data.fee_rate * 1000) / 10}% fee · ${tsh(k.revenue_total)} all time`}
        />
        <Stat
          label="Jobs posted"
          icon={BRIEFCASE}
          value={k.jobs_window.toLocaleString()}
          delta={<Delta now={k.jobs_window} before={prev.jobs_window ?? 0} period={period} />}
          hint={`${k.jobs_today} today · ${k.jobs_live} in progress now`}
        />
        <Stat
          label="Cancellation rate"
          icon={WARNING}
          tone={cancelRate > 0.25 ? "danger" : "warning"}
          value={k.jobs_window ? `${Math.round(cancelRate * 100)}%` : "—"}
          delta={k.jobs_window ? <Delta now={Math.round(cancelRate * 1000)} before={Math.round(prevCancelRate * 1000)} invert period={period} /> : undefined}
          hint={`${k.jobs_cancelled_window} of ${k.jobs_window} jobs cancelled`}
        />
      </div>

      {/* The marketplace right now */}
      <div className="grid grid-cols-2 gap-3 xl:grid-cols-4">
        <Stat
          label="Accounts"
          icon={USERS}
          value={k.users.toLocaleString()}
          delta={<Delta now={k.new_users} before={prev.new_users ?? 0} period={period} />}
          hint={`${k.new_users} joined in this period`}
        />
        <div className="flex min-w-0 flex-col rounded-2xl border border-line bg-surface p-4 shadow-[var(--shadowSm)] sm:p-5">
          <div className="flex items-center justify-between gap-2">
            <p className="font-sans text-[13px] font-semibold text-ink2">Workers available now</p>
            <span className="grid h-8 w-8 place-items-center rounded-lg bg-brand-soft text-brand"><Icon d={BRIEFCASE} size={16} width={2.2} /></span>
          </div>
          <p className="mt-2 font-display text-[22px] font-extrabold leading-tight tracking-[-0.03em] text-ink tabular-nums sm:text-[26px]">
            {k.workers_online}
            <span className="text-[15px] font-bold text-ink3"> / {k.workers}</span>
          </p>
          <div className="mt-3 h-2 overflow-hidden rounded-full bg-surface2">
            <div className="h-full rounded-full bg-brand" style={{ width: `${online * 100}%` }} />
          </div>
          <p className="mt-2 font-sans text-[12px] font-medium text-ink3">{Math.round(online * 100)}% of workers online</p>
        </div>
        <Stat
          label="Owed to workers"
          icon={CLOCK}
          tone={k.payouts_pending ? "danger" : "success"}
          value={tsh(k.payouts_pending)}
          hint={k.payouts_pending ? `${data.attention.payouts} payouts waiting to be sent` : "Every worker has been paid"}
        />
        <Stat
          label="Suspended accounts"
          icon={SHIELD}
          tone={k.suspended ? "warning" : undefined}
          value={k.suspended.toLocaleString()}
          hint={k.suspended ? "Review them under Users" : "Nobody is suspended"}
        />
      </div>

      <Panel title={<span className="flex items-center gap-2">Needs your attention {waiting > 0 && <span className="rounded-full bg-danger px-2 py-[1px] text-[12px] font-extrabold text-on-danger">{waiting}</span>}</span>} pad={false}>
        <div className="grid sm:grid-cols-2">
          {QUEUES.map((q, i) => {
            const n = data.attention[q.key] ?? 0;
            return (
              <button
                key={q.key}
                onClick={() => go(q.go, q.key === "stuck_jobs" ? { stuck: "1" } : undefined)}
                className={`flex min-w-0 items-center gap-3 border-line px-4 py-4 sm:gap-4 sm:px-5 text-left transition-colors hover:bg-surface2 ${i > 0 ? "border-t" : ""} ${i === 1 ? "sm:border-t-0" : ""} ${i % 2 === 0 ? "sm:border-r" : ""}`}
              >
                <span
                  className={`grid h-10 min-w-10 place-items-center rounded-xl px-2 font-display text-[16px] font-extrabold tabular-nums ${
                    n ? "bg-danger-soft text-danger" : "bg-surface2 text-ink3"
                  }`}
                >
                  {n}
                </span>
                <span className="min-w-0 flex-1">
                  <span className="block font-sans text-[14px] font-bold text-ink">{q.title}</span>
                  <span className="block truncate font-sans text-[12.5px] font-medium text-ink3">{q.hint}</span>
                </span>
                <span className={`flex-none font-sans text-[13px] font-bold ${n ? "text-brand" : "text-ink3"}`}>
                  <span className="hidden sm:inline">Open </span>→
                </span>
              </button>
            );
          })}
        </div>
      </Panel>

      <div className="grid gap-4 xl:grid-cols-2">
        <Chart title="Booked value" points={data.trend.map((d) => ({ date: d.date, value: d.gmv }))} format={tsh} tone="accent" />
        <Chart title="Jobs posted" points={data.trend.map((d) => ({ date: d.date, value: d.jobs }))} />
        <Chart title="KAZI revenue" points={data.trend.map((d) => ({ date: d.date, value: d.revenue }))} format={tsh} />
        <Chart title="New accounts" points={data.trend.map((d) => ({ date: d.date, value: d.signups }))} />
      </div>

      <div className="grid gap-4 xl:grid-cols-2">
        <Panel title="Most requested services">
          {data.by_service.length === 0 ? (
            <p className="font-sans text-[13.5px] text-ink3">No jobs in this period.</p>
          ) : (
            <ul className="flex flex-col gap-4">
              {data.by_service.map((s, i) => {
                const max = data.by_service[0].jobs || 1;
                const share = Math.round((s.jobs / Math.max(1, k.jobs_window)) * 100);
                return (
                  <li key={s.service} className="flex items-center gap-3">
                    <span className="w-5 font-sans text-[12px] font-bold text-ink3 tabular-nums">{i + 1}</span>
                    <div className="min-w-0 flex-1">
                      <div className="flex justify-between gap-2 font-sans text-[13.5px]">
                        <span className="truncate font-semibold text-ink">{s.service}</span>
                        <span className="flex-none tabular-nums text-ink2">
                          <b className="text-ink">{s.jobs}</b> · {share}%
                        </span>
                      </div>
                      <div className="mt-[6px] h-2 overflow-hidden rounded-full bg-surface2">
                        <div className="h-full rounded-full bg-brand" style={{ width: `${(s.jobs / max) * 100}%` }} />
                      </div>
                    </div>
                  </li>
                );
              })}
            </ul>
          )}
        </Panel>

        <Panel title={`All jobs by status · ${statusTotal.toLocaleString()}`}>
          <div className="flex h-3 overflow-hidden rounded-full bg-surface2">
            {statuses.map(([s, n]) => (
              <div key={s} title={`${label(s)} · ${n}`} style={{ width: `${(n / statusTotal) * 100}%`, background: STATUS_COLOUR[toneFor(s)] }} />
            ))}
          </div>
          <ul className="mt-4 grid grid-cols-1 gap-x-6 gap-y-1 sm:grid-cols-2">
            {statuses.map(([s, n]) => (
              <li key={s}>
                <button
                  onClick={() => go("jobs", { status: s })}
                  className="flex w-full items-center gap-3 rounded-lg px-2 py-[7px] text-left font-sans text-[13.5px] hover:bg-surface2"
                >
                  <span className="h-[10px] w-[10px] flex-none rounded-full" style={{ background: STATUS_COLOUR[toneFor(s)] }} />
                  <span className="flex-1 truncate font-semibold text-ink">{label(s)}</span>
                  <span className="tabular-nums text-ink2">{n.toLocaleString()}</span>
                  <span className="w-10 text-right tabular-nums text-ink3">{Math.round((n / statusTotal) * 100)}%</span>
                </button>
              </li>
            ))}
          </ul>
        </Panel>
      </div>
    </div>
  );
}
