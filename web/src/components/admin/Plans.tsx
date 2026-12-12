"use client";

import { useEffect, useState } from "react";
import { tsh } from "@/lib/domain";
import { admin, type PlanPrices, type PlanRow } from "./adminApi";
import { PersonDrawer } from "./People";
import {
  Badge,
  type BadgeTone,
  ClearFilters,
  Empty,
  ErrorBox,
  Field,
  FilterBar,
  Loading,
  Pager,
  Panel,
  Pick,
  Search,
  SectionHead,
  Stat,
  Table,
  TD,
  useAction,
  useLoad,
  when,
  Who,
} from "./kit";

const LIMIT = 25;

const STATES: Record<PlanRow["state"], [string, BadgeTone]> = {
  per_job: ["Pay per job", "neutral"],
  trial: ["Free trial", "warning"],
  trial_cancelling: ["Trial · cancelled", "warning"],
  active: ["On plan", "success"],
  cancelling: ["Cancelled · runs out", "warning"],
  renewal_due: ["Renewal due", "warning"],
  lapsed: ["Lapsed · payment failed", "danger"],
  ended: ["Ended", "neutral"],
};

/** Who pays per job and who is on KAZI Plus / KAZI Pro, what plans bring in, and their prices. */
export function Plans() {
  const [who, setWho] = useState<"workers" | "customers">("workers");
  const [option, setOption] = useState("");
  const [q, setQ] = useState("");
  const [offset, setOffset] = useState(0);
  const [person, setPerson] = useState<string | null>(null);
  const list = useLoad(() => admin.subscriptions({ who, option, q, limit: LIMIT, offset }), [who, option, q, offset]);

  const reset = <T,>(fn: (v: T) => void) => (v: T) => {
    setOffset(0);
    fn(v);
  };
  const s = list.data?.summary;
  const planName = who === "workers" ? "KAZI Pro" : "KAZI Plus";

  return (
    <div className="flex flex-col gap-6">
      <SectionHead
        title="Subscriptions"
        subtitle="How each person pays KAZI: per job, or on KAZI Pro (workers) / KAZI Plus (customers)."
      />

      {s && (
        <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
          <Stat label="Workers on KAZI Pro" value={`${s.workers_on_plan} / ${s.workers}`} hint={pctOf(s.workers_on_plan, s.workers)} />
          <Stat label="Customers on KAZI Plus" value={`${s.customers_on_plan} / ${s.customers}`} hint={pctOf(s.customers_on_plan, s.customers)} />
          <Stat label="Recurring a month" value={tsh(s.monthly_recurring)} hint={`${s.in_trial} in free trial · ${s.cancelling} cancelling`} tone="success" />
          <Stat label="Plan payments, 30 days" value={tsh(s.revenue_30d)} />
        </div>
      )}

      {list.data && <PricesPanel prices={list.data.prices} onSaved={list.reload} />}

      <div>
        <div className="mb-3 inline-flex rounded-full bg-surface2 p-1" role="tablist">
          {(["workers", "customers"] as const).map((w) => (
            <button
              key={w}
              role="tab"
              aria-selected={who === w}
              onClick={() => { setOffset(0); setWho(w); }}
              className={`rounded-full px-4 py-2 font-sans text-[13.5px] font-bold ${who === w ? "bg-surface text-ink shadow-[var(--shadowSm)]" : "text-ink2"}`}
            >
              {w === "workers" ? "Workers" : "Customers"}
            </button>
          ))}
        </div>
        <FilterBar>
          <Search value={q} onChange={reset(setQ)} placeholder="Search name or phone" />
          <Pick
            label="Option"
            value={option}
            onChange={reset(setOption)}
            options={[
              ["", "Every option"],
              ["per_job", "Pay per job"],
              ["plan", `On ${planName}`],
              ["trial", "In free trial"],
              ["cancelling", "Cancelled, running out"],
              ["lapsed", "Lapsed (payment failed)"],
            ]}
          />
          <ClearFilters active={[q, option].filter(Boolean).length} onClear={() => { setOffset(0); setQ(""); setOption(""); }} />
        </FilterBar>
        <Panel pad={false}>
          {list.error ? (
            <div className="p-5"><ErrorBox>{list.error}</ErrorBox></div>
          ) : !list.data ? (
            <Loading />
          ) : list.data.items.length === 0 ? (
            <Empty>Nobody matches.</Empty>
          ) : (
            <>
              <Table head={[who === "workers" ? "Worker" : "Customer", "Option", "Plan", "Started", "Renews / ends", "Paid for plans"]}>
                {list.data.items.map((r) => {
                  const [text, tone] = STATES[r.state];
                  return (
                    <tr key={r.user_id}>
                      <td className={TD}>
                        <button className="text-left" onClick={() => setPerson(r.user_id)}>
                          <Who name={r.name} sub={r.phone} />
                        </button>
                      </td>
                      <td className={TD}><Badge tone={tone}>{text}</Badge></td>
                      <td className={`${TD} tabular-nums`}>
                        {r.plan ? `${r.plan} · ${tsh(r.price ?? 0)}/${r.cycle === "week" ? "wk" : "mo"}` : "—"}
                      </td>
                      <td className={TD}>{r.started_at ? when(r.started_at) : "—"}</td>
                      <td className={TD}>{r.option === "plan" && r.renews_or_ends_at ? when(r.renews_or_ends_at) : "—"}</td>
                      <td className={`${TD} tabular-nums`}>{r.paid_total ? tsh(r.paid_total) : "—"}</td>
                    </tr>
                  );
                })}
              </Table>
              <Pager total={list.data.total} limit={LIMIT} offset={offset} onChange={setOffset} />
            </>
          )}
        </Panel>
      </div>
      <PersonDrawer id={person} onClose={() => setPerson(null)} onChanged={() => void list.reload()} />
    </div>
  );
}

function pctOf(n: number, of: number) {
  return of ? `${Math.round((100 * n) / of)}% of them` : "Nobody yet";
}

/** Plan prices and free days — the same business rules as Settings, kept here beside the people they affect. */
function PricesPanel({ prices, onSaved }: { prices: PlanPrices; onSaved: () => void }) {
  const [form, setForm] = useState(prices);
  const { busy, run } = useAction();
  useEffect(() => setForm(prices), [prices]);
  const changed = JSON.stringify(form) !== JSON.stringify(prices);
  const set = (k: keyof PlanPrices) => (e: React.ChangeEvent<HTMLInputElement>) => setForm({ ...form, [k]: Number(e.target.value) });
  // A plan pays off once fees would have cost more than it does.
  const breakEven = (monthly: number) => (form.platform_fee_rate ? tsh(Math.round(monthly / form.platform_fee_rate)) : "—");
  const { platform_fee_rate: _rate, ...body } = form;

  return (
    <Panel title="Prices">
      <div className="grid gap-5 sm:grid-cols-2 lg:grid-cols-5">
        <Field label="KAZI Pro · week (TSh)" hint="Workers keep 100%.">
          <input className="kz-input" type="number" min={0} step={500} value={form.pro_weekly_price} onChange={set("pro_weekly_price")} />
        </Field>
        <Field label="KAZI Pro · month (TSh)" hint={`Pays off at ${breakEven(form.pro_monthly_price)} earned a month.`}>
          <input className="kz-input" type="number" min={0} step={500} value={form.pro_monthly_price} onChange={set("pro_monthly_price")} />
        </Field>
        <Field label="KAZI Plus · week (TSh)" hint="Customers pay no service fee.">
          <input className="kz-input" type="number" min={0} step={500} value={form.plus_weekly_price} onChange={set("plus_weekly_price")} />
        </Field>
        <Field label="KAZI Plus · month (TSh)" hint={`Pays off at ${breakEven(form.plus_monthly_price)} spent a month.`}>
          <input className="kz-input" type="number" min={0} step={500} value={form.plus_monthly_price} onChange={set("plus_monthly_price")} />
        </Field>
        <Field label="Free days on a first plan" hint="0 turns the free trial off.">
          <input className="kz-input" type="number" min={0} max={60} value={form.plan_trial_days} onChange={set("plan_trial_days")} />
        </Field>
      </div>
      <p className="mt-3 font-sans text-[12.5px] text-ink3">
        New prices apply to new plans and to each existing plan at its next renewal.
      </p>
      <div className="mt-4 flex justify-end gap-2">
        {changed && <button className="kz-btn kz-btn-quiet" onClick={() => setForm(prices)}>Discard</button>}
        <button
          className="kz-btn kz-btn-primary"
          disabled={!changed || busy !== null}
          onClick={() => void run("prices", () => admin.saveRules(body), "Prices saved", onSaved)}
        >
          Save prices
        </button>
      </div>
    </Panel>
  );
}
