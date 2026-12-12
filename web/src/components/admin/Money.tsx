"use client";

import { useState } from "react";
import { tsh } from "@/lib/domain";
import { admin, type PaymentRow } from "./adminApi";
import {
  ago,
  ClearFilters,
  PERIODS,
  Empty,
  ErrorBox,
  Loading,
  Pager,
  Panel,
  Pick,
  Search,
  SectionHead,
  Stat,
  StatusBadge,
  Table,
  TD,
  useAction,
  useAsk,
  useLoad,
  usePaged,
  when,
  Who,
  FilterBar,
} from "./kit";

const LIMIT = 25;

export function Money() {
  const [tab, setTab] = useState<"payments" | "payouts">("payments");
  return (
    <div>
      <SectionHead
        title="Payments & payouts"
        subtitle="Money in from customers, KAZI's fee, refunds, and the payouts owed to workers."
        actions={
          <>
            <button className="kz-btn kz-btn-secondary kz-btn-sm" onClick={() => void admin.export("payments")}>Export payments</button>
            <button className="kz-btn kz-btn-secondary kz-btn-sm" onClick={() => void admin.export("payouts")}>Export payouts</button>
          </>
        }
      />
      <div className="mb-4 flex gap-1 rounded-full border border-line bg-surface2 p-1 sm:w-fit">
        {(["payments", "payouts"] as const).map((t) => (
          <button
            key={t}
            onClick={() => setTab(t)}
            className={`flex-1 rounded-full px-4 py-2 font-sans text-[13.5px] font-bold sm:flex-none ${tab === t ? "bg-surface text-ink shadow-[var(--shadowSm)]" : "text-ink2"}`}
          >
            {t === "payments" ? "Payments" : "Payouts to workers"}
          </button>
        ))}
      </div>
      {tab === "payments" ? <Payments /> : <Payouts />}
    </div>
  );
}

function Payments() {
  const [status, setStatus] = useState("");
  const [q, setQ] = useState("");
  const [provider, setProvider] = useState("");
  const [days, setDays] = useState("");
  const [offset, setOffset] = useState(0);
  const list = useLoad(() => admin.payments({ status, q, provider, days, limit: LIMIT, offset }), [status, q, provider, days, offset]);
  const { busy, run } = useAction();
  const { ask, dialog } = useAsk();

  async function refund(p: PaymentRow) {
    const ok = await ask({
      title: `Refund ${tsh(p.total)} to ${p.customer?.name ?? "the customer"}?`,
      body: "The full amount including KAZI's fee goes back. The customer is told. This cannot be undone.",
      confirm: "Refund in full",
      danger: true,
    });
    if (ok) await run(p.id, () => admin.refund(p.job_id), "Refund issued", list.reload);
  }

  return (
    <>
      {dialog}
      {list.data && (
        <div className="mb-4 grid grid-cols-3 gap-3">
          <Stat label="Paid by customers" value={tsh(list.data.totals.gmv)} />
          <Stat label="KAZI fees" value={tsh(list.data.totals.revenue)} tone="success" />
          <Stat label="Refunded" value={tsh(list.data.totals.refunded)} tone={list.data.totals.refunded ? "danger" : undefined} />
        </div>
      )}
      <FilterBar>
        <Search value={q} onChange={(v) => { setOffset(0); setQ(v); }} placeholder="Search job reference, task or provider ref" />
        <Pick
          label="Status"
          value={status}
          onChange={(v) => { setOffset(0); setStatus(v); }}
          options={[["", "Any status"], ["captured", "Captured"], ["settled", "Settled"], ["held", "Held"], ["refunded", "Refunded"], ["failed", "Failed"], ["initiated", "Started"]]}
        />
        <Pick label="Provider" value={provider} onChange={(v) => { setOffset(0); setProvider(v); }} options={[["", "Any provider"], ["sandbox", "Sandbox (test payments)"]]} />
        <Pick label="Period" value={days} onChange={(v) => { setOffset(0); setDays(v); }} options={PERIODS} />
        <ClearFilters
          active={[q, status, provider, days].filter(Boolean).length}
          onClear={() => { setOffset(0); setQ(""); setStatus(""); setProvider(""); setDays(""); }}
        />
      </FilterBar>
      <Panel pad={false}>
        {list.error ? (
          <div className="p-5"><ErrorBox>{list.error}</ErrorBox></div>
        ) : !list.data ? (
          <Loading />
        ) : list.data.items.length === 0 ? (
          <Empty>No payments match.</Empty>
        ) : (
          <>
            <Table head={["Job", "Customer", "Worker", "Total", "Fee", "Status", "When", ""]}>
              {list.data.items.map((p) => (
                <tr key={p.id}>
                  <td className={TD}><Who name={p.task} sub={p.reference} /></td>
                  <td className={TD}><Who name={p.customer?.name} sub={p.customer?.phone} /></td>
                  <td className={TD}><Who name={p.worker?.name} sub={p.worker?.phone} /></td>
                  <td className={`${TD} font-bold tabular-nums text-ink`}>{tsh(p.total)}</td>
                  <td className={`${TD} tabular-nums`}>{tsh(p.fee)}</td>
                  <td className={TD}>
                    <StatusBadge status={p.status} />
                    {p.failure_reason && <p className="mt-1 text-[12px] text-danger">{p.failure_reason}</p>}
                  </td>
                  <td className={TD}>{ago(p.created_at)}</td>
                  <td className={TD}>
                    {["captured", "settled", "held"].includes(p.status) && (
                      <button className="kz-btn kz-btn-secondary kz-btn-sm" disabled={busy === p.id} onClick={() => void refund(p)}>Refund</button>
                    )}
                  </td>
                </tr>
              ))}
            </Table>
            <Pager total={list.data.total} limit={LIMIT} offset={offset} onChange={setOffset} />
          </>
        )}
      </Panel>
    </>
  );
}

function Payouts() {
  const [state, setState] = useState<"pending" | "settled">("pending");
  const list = useLoad(() => admin.payouts(state), [state]);
  const [picked, setPicked] = useState<string[]>([]);
  const [q, setQ] = useState("");
  const [min, setMin] = useState("");
  const { busy, run } = useAction();
  const { ask, dialog } = useAsk();

  const items = (list.data?.items ?? []).filter(
    (i) =>
      (!q || `${i.worker?.name} ${i.worker?.phone} ${i.job_reference} ${i.task}`.toLowerCase().includes(q.toLowerCase())) &&
      (!min || i.amount >= Number(min)),
  );
  const { page, pager } = usePaged(items, 25);
  const chosen = items.filter((i) => picked.includes(i.id));
  const sum = chosen.reduce((n, i) => n + i.amount, 0);

  async function settle(ids: string[], total: number) {
    const ok = await ask({
      title: `Mark ${ids.length} payout${ids.length === 1 ? "" : "s"} as sent?`,
      body: `Confirm you have sent ${tsh(total)} to the workers' mobile money. Each worker is told by SMS.`,
      confirm: "Mark as sent",
    });
    if (ok)
      await run("settle", () => admin.settle(ids), "Payouts marked as sent", async () => {
        setPicked([]);
        await list.reload();
      });
  }

  return (
    <>
      {dialog}
      <FilterBar>
        <Search value={q} onChange={setQ} placeholder="Search worker, phone or job" />
        <Pick label="Payouts" value={state} onChange={(v) => { setPicked([]); setState(v); }} options={[["pending", "Waiting to be sent"], ["settled", "Already sent"]]} />
        <Pick label="Amount" value={min} onChange={setMin} options={[["", "Any amount"], ["10000", "TSh 10,000+"], ["50000", "TSh 50,000+"], ["100000", "TSh 100,000+"]]} />
        <ClearFilters active={[q, min].filter(Boolean).length} onClear={() => { setQ(""); setMin(""); }} />
      </FilterBar>
      {state === "pending" && list.data && (
        <div className="mb-4 flex flex-col gap-3 rounded-2xl border border-line bg-surface p-4 sm:flex-row sm:items-center">
          <div className="flex-1">
            <p className="font-sans text-[12.5px] font-semibold text-ink3">Owed to workers</p>
            <p className="font-display text-[22px] font-extrabold tracking-[-0.02em] text-danger tabular-nums">{tsh(list.data.owed)}</p>
          </div>
          <div className="flex flex-wrap gap-2">
              <button className="kz-btn kz-btn-secondary kz-btn-sm" disabled={!chosen.length || busy !== null} onClick={() => void settle(chosen.map((c) => c.id), sum)}>
                Mark selected as sent ({tsh(sum)})
              </button>
              <button className="kz-btn kz-btn-primary kz-btn-sm" disabled={!items.length || busy !== null} onClick={() => void settle(items.map((i) => i.id), items.reduce((n, i) => n + i.amount, 0))}>
                Mark all as sent
              </button>
          </div>
        </div>
      )}
      <Panel pad={false}>
        {list.error ? (
          <div className="p-5"><ErrorBox>{list.error}</ErrorBox></div>
        ) : !list.data ? (
          <Loading />
        ) : items.length === 0 ? (
          <Empty>{state === "pending" ? "Nothing owed — every worker has been paid." : "No payouts sent yet."}</Empty>
        ) : (
          <>
            <Table head={[state === "pending" ? "" : "Sent", "Worker", "Job", "Amount", "Earned"]}>
              {page.map((p) => (
                <tr key={p.id}>
                  <td className={TD}>
                    {state === "pending" ? (
                      <input
                        type="checkbox"
                        aria-label={`Select payout to ${p.worker?.name}`}
                        checked={picked.includes(p.id)}
                        onChange={(e) => setPicked((x) => (e.target.checked ? [...x, p.id] : x.filter((i) => i !== p.id)))}
                      />
                    ) : (
                      when(p.settled_at)
                    )}
                  </td>
                  <td className={TD}><Who name={p.worker?.name} sub={p.worker?.phone} /></td>
                  <td className={TD}><Who name={p.task} sub={p.job_reference} /></td>
                  <td className={`${TD} font-bold tabular-nums text-ink`}>{tsh(p.amount)}</td>
                  <td className={TD}>{ago(p.created_at)}</td>
                </tr>
              ))}
            </Table>
            {pager}
          </>
        )}
      </Panel>
    </>
  );
}
