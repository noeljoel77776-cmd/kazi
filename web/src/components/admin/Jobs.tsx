"use client";

import { useState } from "react";
import { tsh } from "@/lib/domain";
import type { JobStatus } from "@/lib/types";
import { admin } from "./adminApi";
import {
  ago,
  Badge,
  ClearFilters,
  PERIODS,
  Drawer,
  Empty,
  ErrorBox,
  label,
  Loading,
  Pager,
  Panel,
  Pick,
  Search,
  SectionHead,
  StatusBadge,
  Table,
  TD,
  useAction,
  useAsk,
  useLoad,
  when,
  Who,
  FilterBar,
  Toggle,
} from "./kit";

const LIMIT = 25;
const STATUSES: JobStatus[] = [
  "matching", "bidding", "worker_selected", "worker_en_route", "arrived", "in_progress",
  "completed", "payment_pending", "paid", "disputed", "cancelled",
];

export function Jobs({ initialStatus = "", initialStuck = false }: { initialStatus?: string; initialStuck?: boolean }) {
  const [q, setQ] = useState("");
  const [status, setStatus] = useState(initialStatus);
  const [stuck, setStuck] = useState(initialStuck);
  const [service, setService] = useState("");
  const [mode, setMode] = useState("");
  const [days, setDays] = useState("");
  const services = useLoad(() => admin.catalog(), []);
  const [offset, setOffset] = useState(0);
  const [open, setOpen] = useState<string | null>(null);
  const list = useLoad(() => admin.jobs({ q, status, stuck, service, mode, days, limit: LIMIT, offset }), [q, status, stuck, service, mode, days, offset]);

  return (
    <div>
      <SectionHead
        title="Jobs"
        subtitle="Every job on KAZI. Open one to see its whole story, step in, cancel it or find the customer a worker."
        actions={<button className="kz-btn kz-btn-secondary kz-btn-sm" onClick={() => void admin.export("jobs")}>Export CSV</button>}
      />
      <FilterBar>
        <Search value={q} onChange={(v) => { setOffset(0); setQ(v); }} placeholder="Search reference, task or customer" />
        <Pick
          label="Status"
          value={status}
          onChange={(v) => { setOffset(0); setStatus(v); }}
          options={[["", "Any status"], ...STATUSES.map((s) => [s, label(s)] as [string, string])]}
        />
        <Pick
          label="Service"
          value={service}
          onChange={(v) => { setOffset(0); setService(v); }}
          options={[["", "Any service"], ...((services.data ?? []).map((x) => [x.slug, x.name_en]) as [string, string][])]}
        />
        <Pick label="Kind" value={mode} onChange={(v) => { setOffset(0); setMode(v); }} options={[["", "Instant or bids"], ["instant", "Instant"], ["bid", "Bids"]]} />
        <Pick label="Posted" value={days} onChange={(v) => { setOffset(0); setDays(v); }} options={PERIODS} />
        <Toggle on={stuck} onChange={(v) => { setOffset(0); setStuck(v); }}>Waiting over 24h</Toggle>
        <ClearFilters
          active={[q, status, service, mode, days, stuck ? "1" : ""].filter(Boolean).length}
          onClear={() => { setOffset(0); setQ(""); setStatus(""); setService(""); setMode(""); setDays(""); setStuck(false); }}
        />
      </FilterBar>
      <Panel pad={false}>
        {list.error ? (
          <div className="p-5"><ErrorBox>{list.error}</ErrorBox></div>
        ) : !list.data ? (
          <Loading />
        ) : list.data.items.length === 0 ? (
          <Empty>No jobs match.</Empty>
        ) : (
          <>
            <Table head={["Job", "Customer", "Worker", "Status", "Price", "Posted"]}>
              {list.data.items.map((j) => (
                <tr key={j.id} className="cursor-pointer hover:bg-surface2/60" onClick={() => setOpen(j.id)}>
                  <td className={TD}><Who name={j.task} sub={`${j.reference} · ${j.service} · ${j.area}`} /></td>
                  <td className={TD}><Who name={j.customer?.name} sub={j.customer?.phone} /></td>
                  <td className={TD}><Who name={j.worker?.name} sub={j.worker?.phone} /></td>
                  <td className={TD}><StatusBadge status={j.status} /></td>
                  <td className={`${TD} tabular-nums`}>{tsh(j.price)}</td>
                  <td className={TD}>{ago(j.created_at)}</td>
                </tr>
              ))}
            </Table>
            <Pager total={list.data.total} limit={LIMIT} offset={offset} onChange={setOffset} />
          </>
        )}
      </Panel>
      <JobDrawer id={open} onClose={() => setOpen(null)} onChanged={() => void list.reload()} />
    </div>
  );
}

function JobDrawer({ id, onClose, onChanged }: { id: string | null; onClose: () => void; onChanged: () => void }) {
  const detail = useLoad(() => (id ? admin.job(id) : Promise.resolve(null)), [id]);
  const { busy, run } = useAction();
  const { ask, dialog } = useAsk();
  const [note, setNote] = useState("");
  const [pick, setPick] = useState("");
  const d = detail.data;
  const candidates = useLoad(
    () => (d?.can_request_worker ? admin.workers({ service: d.job.service.slug, availability: "available", limit: 50 }) : Promise.resolve(null)),
    [d?.job.id, d?.can_request_worker],
  );
  const refresh = async () => {
    await detail.reload();
    onChanged();
  };

  async function cancel() {
    if (!d) return;
    const reason = await ask({
      title: `Cancel ${d.job.reference}?`,
      body: "The customer and the worker are both told, the worker is freed, and any open requests are withdrawn.",
      confirm: "Cancel job",
      danger: true,
      reason: "Why (both sides will see this)",
    });
    if (reason) await run("cancel", () => admin.cancelJob(d.job.id, reason), "Job cancelled", refresh);
  }

  async function refund() {
    if (!d?.payment) return;
    const ok = await ask({
      title: `Refund ${tsh(d.payment.total)}?`,
      body: "The full amount, including KAZI's fee, goes back to the customer. This cannot be undone.",
      confirm: "Refund in full",
      danger: true,
    });
    if (ok) await run("refund", () => admin.refund(d.job.id), "Refund issued", refresh);
  }

  return (
    <Drawer open={!!id} onClose={onClose} title={d ? `${d.job.reference} · ${d.job.task}` : "Job"} wide>
      {dialog}
      {detail.error && <ErrorBox>{detail.error}</ErrorBox>}
      {!d ? (
        <Loading />
      ) : (
        <div className="flex flex-col gap-5">
          <div className="flex flex-wrap items-center gap-2">
            <StatusBadge status={d.job.status} />
            <Badge>{label(d.job.mode)}</Badge>
            <Badge>{d.job.service.name_en}</Badge>
            <Badge>Posted {when(d.job.created_at)}</Badge>
          </div>
          <p className="font-sans text-[14px] leading-[1.6] text-ink2">{d.job.description}</p>

          <div className="grid gap-3 sm:grid-cols-3">
            <Panel title="Customer"><Who name={d.job.customer_name} sub={d.job.customer_phone} /></Panel>
            <Panel title="Worker"><Who name={d.job.worker?.name ?? null} sub={d.job.worker_phone} /></Panel>
            <Panel title="Money">
              <p className="font-sans text-[13.5px] text-ink2">
                Budget {tsh(d.job.budget_min)}–{tsh(d.job.budget_max)}
                <br />
                Agreed <b className="text-ink">{d.job.agreed_price ? tsh(d.job.agreed_price) : "—"}</b>
              </p>
            </Panel>
          </div>
          <p className="font-sans text-[13px] text-ink3">
            📍 {d.job.address.line1} · scheduled {when(d.job.scheduled_for)}
          </p>

          <Panel title="Actions">
            <div className="flex flex-wrap gap-2">
              {d.can_cancel && (
                <button className="kz-btn kz-btn-secondary kz-btn-sm !text-danger" disabled={busy !== null} onClick={() => void cancel()}>
                  Cancel job
                </button>
              )}
              {d.payment && ["captured", "settled", "held"].includes(d.payment.status) && (
                <button className="kz-btn kz-btn-secondary kz-btn-sm" disabled={busy !== null} onClick={() => void refund()}>
                  Refund customer
                </button>
              )}
            </div>
            {d.can_request_worker && (
              <div className="mt-4">
                <p className="mb-2 font-sans text-[13px] font-bold text-ink">Find the customer a worker</p>
                <div className="flex flex-wrap gap-2">
                  <select className="kz-input !w-auto min-w-[240px]" value={pick} onChange={(e) => setPick(e.target.value)} aria-label="Worker to request">
                    <option value="">Choose an available {d.job.service.name_en.toLowerCase()} worker…</option>
                    {(candidates.data?.items ?? []).map((w) => (
                      <option key={w.id} value={w.id}>
                        {w.name} · ★ {w.rating_count ? w.rating.toFixed(1) : "new"} · {w.completed_jobs} jobs
                      </option>
                    ))}
                  </select>
                  <button
                    className="kz-btn kz-btn-primary kz-btn-sm"
                    disabled={!pick || busy !== null}
                    onClick={() => void run("request", () => admin.requestWorker(d.job.id, pick), "Hire request sent", async () => { setPick(""); await refresh(); })}
                  >
                    Send hire request
                  </button>
                </div>
                <p className="mt-1 font-sans text-[12px] text-ink3">The worker still accepts or declines. The customer is told you stepped in.</p>
              </div>
            )}
            <form
              className="mt-4 flex gap-2"
              onSubmit={(e) => {
                e.preventDefault();
                void run("note", () => admin.noteJob(d.job.id, note), "Note added", async () => { setNote(""); await refresh(); });
              }}
            >
              <input className="kz-input" placeholder="Add an internal note to the timeline" value={note} onChange={(e) => setNote(e.target.value)} />
              <button className="kz-btn kz-btn-secondary kz-btn-sm" disabled={note.trim().length < 2 || busy !== null}>Add</button>
            </form>
          </Panel>

          <Panel title="Timeline">
            <ol className="relative flex flex-col gap-4 border-l-2 border-line pl-5">
              {d.job.events.map((e, i) => (
                <li key={i} className="relative">
                  <span className="absolute -left-[27px] top-1 h-3 w-3 rounded-full border-2 border-surface bg-brand" />
                  <div className="flex flex-wrap items-center gap-2">
                    <StatusBadge status={e.status} />
                    <span className="font-sans text-[12.5px] text-ink3">{when(e.created_at)}{e.actor_name ? ` · ${e.actor_name}` : ""}</span>
                  </div>
                  {e.note && <p className="mt-1 font-sans text-[13.5px] text-ink2">{e.note}</p>}
                </li>
              ))}
            </ol>
          </Panel>

          {d.offers.length > 0 && (
            <Panel title="Requests sent to workers" pad={false}>
              <Table head={["Worker", "Kind", "Price", "Status", "Sent", "Reason"]}>
                {d.offers.map((o) => (
                  <tr key={o.id}>
                    <td className={TD}>{o.worker}</td>
                    <td className={TD}>{o.direct ? "Hire request" : "Dispatch"}</td>
                    <td className={`${TD} tabular-nums`}>{tsh(o.price)}</td>
                    <td className={TD}><StatusBadge status={o.status} /></td>
                    <td className={TD}>{ago(o.offered_at)}</td>
                    <td className={TD}>{o.reason ?? "—"}</td>
                  </tr>
                ))}
              </Table>
            </Panel>
          )}

          {d.bids.length > 0 && (
            <Panel title="Bids" pad={false}>
              <Table head={["Worker", "Amount", "Status", "Rounds", "When"]}>
                {d.bids.map((b) => (
                  <tr key={b.id}>
                    <td className={TD}>{b.worker}</td>
                    <td className={`${TD} tabular-nums`}>{tsh(b.amount)}</td>
                    <td className={TD}><StatusBadge status={b.status} /></td>
                    <td className={TD}>{b.rounds}</td>
                    <td className={TD}>{ago(b.created_at)}</td>
                  </tr>
                ))}
              </Table>
            </Panel>
          )}

          {d.payment && (
            <Panel title="Payment">
              <dl className="grid grid-cols-2 gap-2 font-sans text-[13.5px] sm:grid-cols-4">
                <div><dt className="text-ink3">Status</dt><dd><StatusBadge status={d.payment.status} /></dd></div>
                <div><dt className="text-ink3">Customer paid</dt><dd className="font-bold text-ink">{tsh(d.payment.total)}</dd></div>
                <div><dt className="text-ink3">KAZI fee</dt><dd className="font-bold text-ink">{tsh(d.payment.fee)}</dd></div>
                <div><dt className="text-ink3">Worker gets</dt><dd className="font-bold text-ink">{tsh(d.payment.payout)}</dd></div>
              </dl>
              <p className="mt-2 font-sans text-[12px] text-ink3">{d.payment.provider} · {d.payment.provider_ref ?? "no reference"}</p>
            </Panel>
          )}

          {d.disputes.length > 0 && (
            <Panel title="Disputes">
              {d.disputes.map((x) => (
                <div key={x.id} className="font-sans text-[13.5px]">
                  <StatusBadge status={x.status} /> <span className="text-ink2">{x.reason}</span>
                  {x.resolution && <p className="text-ink3">Decision: {x.resolution}</p>}
                </div>
              ))}
            </Panel>
          )}

          {d.messages.length > 0 && (
            <Panel title={`Messages between them · ${d.messages.length}`}>
              <ul className="flex max-h-[320px] flex-col gap-2 overflow-y-auto">
                {d.messages.map((m, i) => (
                  <li key={i} className="font-sans text-[13.5px]">
                    <b className="text-ink">{m.sender}</b> <span className="text-[12px] text-ink3">{ago(m.created_at)}</span>
                    <p className="text-ink2">{m.body}</p>
                  </li>
                ))}
              </ul>
            </Panel>
          )}
        </div>
      )}
    </Drawer>
  );
}
