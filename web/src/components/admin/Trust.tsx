"use client";

import { useState } from "react";
import { api, mediaSrc } from "@/lib/api";
import { tsh } from "@/lib/domain";
import { admin, type DisputeRow } from "./adminApi";
import { PersonDrawer } from "./People";
import {
  ago,
  Badge,
  Empty,
  ErrorBox,
  label,
  ClearFilters,
  Loading,
  Panel,
  Pick,
  Search,
  FilterBar,
  SectionHead,
  StatusBadge,
  useAction,
  useAsk,
  useLoad,
  usePaged,
  Who,
} from "./kit";

const TABS = [
  ["disputes", "Disputes"],
  ["complaints", "Reports"],
  ["badges", "Worker badges"],
  ["reviews", "Reviews"],
  ["fraud", "Fraud alerts"],
] as const;
type Tab = (typeof TABS)[number][0];

export function Trust({ role = "admin" }: { role?: "admin" | "agent" }) {
  const [tab, setTab] = useState<Tab>("disputes");
  const [person, setPerson] = useState<string | null>(null);
  // How much is waiting in each queue, refreshed whenever the tab changes
  // so a decision taken in one tab is reflected in the counts.
  const counts = useLoad(() => admin.queues(), [tab]);
  // Agents cannot open the account panel (it shows money and edits roles);
  // the names stay as plain text for them.
  const onPerson = role === "admin" ? setPerson : undefined;
  const waiting: Record<Tab, number> = {
    disputes: counts.data?.disputes ?? 0,
    complaints: counts.data?.complaints ?? 0,
    badges: counts.data?.worker_verifications ?? 0,
    reviews: counts.data?.flagged_reviews ?? 0,
    fraud: counts.data?.fraud_alerts ?? 0,
  };
  return (
    <div>
      <SectionHead title="Trust & safety" subtitle="Disputes over money, reports about people, worker badges, reviews and risky accounts." />
      <div className="mb-5 flex gap-1 overflow-x-auto rounded-full border border-line bg-surface2 p-1 sm:w-fit">
        {TABS.map(([k, t]) => (
          <button
            key={k}
            onClick={() => setTab(k)}
            className={`flex items-center gap-2 whitespace-nowrap rounded-full px-4 py-2 font-sans text-[13.5px] font-bold ${tab === k ? "bg-surface text-ink shadow-[var(--shadowSm)]" : "text-ink2"}`}
          >
            {t}
            {waiting[k] > 0 && (
              <span className="grid h-5 min-w-5 place-items-center rounded-full bg-danger px-[6px] text-[11px] font-extrabold text-on-danger">{waiting[k]}</span>
            )}
          </button>
        ))}
      </div>
      {tab === "disputes" && <Disputes canRefund={role === "admin"} />}
      {tab === "complaints" && <Complaints onPerson={onPerson} />}
      {tab === "badges" && <Badges />}
      {tab === "reviews" && <Reviews />}
      {tab === "fraud" && <Fraud onPerson={onPerson} />}
      {role === "admin" && <PersonDrawer id={person} onClose={() => setPerson(null)} />}
    </div>
  );
}

function Card({ children }: { children: React.ReactNode }) {
  return <article className="rounded-2xl border border-line bg-surface p-5 shadow-[var(--shadowSm)]">{children}</article>;
}

function List<T>({ data, error, empty, render }: { data: T[] | null; error: string | null; empty: string; render: (row: T) => React.ReactNode }) {
  const { page, pager } = usePaged(data, 10);
  if (error) return <ErrorBox>{error}</ErrorBox>;
  if (!data) return <Loading />;
  if (data.length === 0) return <Panel><Empty>{empty}</Empty></Panel>;
  return (
    <div className="flex flex-col gap-3">
      {page.map(render)}
      <div className="overflow-hidden rounded-2xl border border-line bg-surface empty:hidden">{pager}</div>
    </div>
  );
}

const has = (q: string, ...parts: (string | null | undefined)[]) =>
  !q || parts.join(" ").toLowerCase().includes(q.trim().toLowerCase());

const Bar = FilterBar;

/* ----------------------------------------------------------------- disputes */

function Disputes({ canRefund }: { canRefund: boolean }) {
  const [state, setState] = useState<"open" | "closed">("open");
  const [q, setQ] = useState("");
  const [money, setMoney] = useState("");
  const list = useLoad(() => admin.disputes(state), [state]);
  const rows =
    list.data?.filter(
      (d) =>
        has(q, d.reason, d.job?.reference, d.job?.task, d.opened_by?.name, d.job?.customer?.name, d.job?.worker?.name) &&
        (!money || (money === "paid" ? !!d.payment : !d.payment)),
    ) ?? null;
  const { busy, run } = useAction();
  const { ask, dialog } = useAsk();

  async function decide(d: DisputeRow, status: string, refund: boolean) {
    const resolution = await ask({
      title: refund ? `Refund ${d.payment ? tsh(d.payment.total) : ""} and close?` : status === "rejected" ? "Reject this dispute?" : status === "escalated" ? "Escalate?" : "Resolve without refund?",
      body: "Write the decision. Both the customer and the worker receive it.",
      confirm: refund ? "Refund and resolve" : "Send decision",
      danger: refund,
      reason: "Decision (both sides will see this)",
    });
    if (resolution) await run(d.id, () => admin.decideDispute(d.id, status, resolution, refund), "Dispute updated", list.reload);
  }

  return (
    <>
      {dialog}
      <Bar>
        <Pick label="State" value={state} onChange={setState} options={[["open", "Open"], ["closed", "Decided"]]} />
        <Search value={q} onChange={setQ} placeholder="Search reason, job or person" />
        <Pick label="Payment" value={money} onChange={setMoney} options={[["", "With or without payment"], ["paid", "Customer has paid"], ["unpaid", "No payment yet"]]} />
        <ClearFilters active={[q, money].filter(Boolean).length} onClear={() => { setQ(""); setMoney(""); }} />
      </Bar>
      <List
        data={rows}
        error={list.error}
        empty={state === "open" ? "No open disputes." : "No decided disputes yet."}
        render={(d) => (
          <Card key={d.id}>
            <div className="flex flex-wrap items-center gap-2">
              <StatusBadge status={d.status} />
              {d.job && <Badge>{d.job.reference} · {d.job.task}</Badge>}
              {d.payment && <Badge tone="warning">{tsh(d.payment.total)} · {label(d.payment.status)}</Badge>}
              <span className="ml-auto font-sans text-[12.5px] text-ink3">{ago(d.created_at)}</span>
            </div>
            <p className="mt-3 font-sans text-[14.5px] leading-[1.55] text-ink">&ldquo;{d.reason}&rdquo;</p>
            <p className="mt-1 font-sans text-[12.5px] text-ink3">
              Opened by {d.opened_by?.name ?? "—"} · Customer {d.job?.customer?.name ?? "—"} · Worker {d.job?.worker?.name ?? "—"}
            </p>
            {d.resolution && <p className="mt-2 font-sans text-[13.5px] text-ink2">Decision: {d.resolution}{d.refund_amount ? ` · refunded ${tsh(d.refund_amount)}` : ""}</p>}
            {state === "open" && (
              <div className="mt-4 flex flex-wrap gap-2">
                {canRefund && d.payment && ["captured", "settled", "held"].includes(d.payment.status) && (
                  <button className="kz-btn kz-btn-primary kz-btn-sm" disabled={busy === d.id} onClick={() => void decide(d, "resolved", true)}>Refund customer & resolve</button>
                )}
                <button className="kz-btn kz-btn-secondary kz-btn-sm" disabled={busy === d.id} onClick={() => void decide(d, "resolved", false)}>Resolve, no refund</button>
                <button className="kz-btn kz-btn-secondary kz-btn-sm" disabled={busy === d.id} onClick={() => void decide(d, "escalated", false)}>Escalate</button>
                <button className="kz-btn kz-btn-quiet kz-btn-sm !text-danger" disabled={busy === d.id} onClick={() => void decide(d, "rejected", false)}>Reject</button>
              </div>
            )}
          </Card>
        )}
      />
    </>
  );
}

/* ----------------------------------------------------------------- complaints */

function Complaints({ onPerson }: { onPerson?: (id: string) => void }) {
  const [state, setState] = useState<"open" | "closed" | "all">("open");
  const [q, setQ] = useState("");
  const [category, setCategory] = useState("");
  const list = useLoad(() => admin.complaints(state), [state]);
  const categories = [...new Set((list.data ?? []).map((c) => c.category))];
  // SOS first, always: someone may be in danger right now.
  const rows =
    list.data
      ?.filter((c) => has(q, c.body, c.reporter?.name, c.subject?.name, c.subject?.phone) && (!category || c.category === category))
      .sort((a, b) => Number(b.category === "sos") - Number(a.category === "sos")) ?? null;
  const { busy, run } = useAction();
  const { ask, dialog } = useAsk();

  async function decide(id: string, status: "resolved" | "dismissed" | "under_review") {
    const note =
      status === "under_review"
        ? "ok"
        : await ask({
            title: status === "resolved" ? "Mark as resolved?" : "Dismiss this report?",
            body: "The person who reported it is told the outcome.",
            confirm: status === "resolved" ? "Resolve" : "Dismiss",
            reason: "Message to the reporter",
          });
    if (note) await run(id, () => admin.decideComplaint(id, status, note === "ok" ? "" : note), "Report updated", list.reload);
  }

  return (
    <>
      {dialog}
      <Bar>
        <Pick label="State" value={state} onChange={setState} options={[["open", "Open"], ["closed", "Closed"], ["all", "All"]]} />
        <Search value={q} onChange={setQ} placeholder="Search text or person" />
        <Pick label="Category" value={category} onChange={setCategory} options={[["", "Any category"], ...categories.map((c) => [c, label(c)] as [string, string])]} />
        <ClearFilters active={[q, category].filter(Boolean).length} onClear={() => { setQ(""); setCategory(""); }} />
      </Bar>
      <List
        data={rows}
        error={list.error}
        empty="No reports."
        render={(c) => (
          <Card key={c.id}>
            {c.category === "sos" && (
              <p className="-mx-5 -mt-5 mb-4 rounded-t-2xl bg-danger px-5 py-2 font-sans text-[13px] font-extrabold uppercase tracking-[0.06em] text-on-danger">
                SOS — someone on a job asked for help. Call them now.
              </p>
            )}
            <div className="flex flex-wrap items-center gap-2">
              <StatusBadge status={c.status} />
              <Badge tone={c.category === "sos" ? "danger" : "info"}>{c.category === "sos" ? "SOS" : label(c.category)}</Badge>
              <span className="ml-auto font-sans text-[12.5px] text-ink3">{ago(c.created_at)}</span>
            </div>
            <p className="mt-3 font-sans text-[14.5px] text-ink">&ldquo;{c.body}&rdquo;</p>
            <div className="mt-3 flex flex-wrap gap-6 font-sans text-[13px]">
              <button className="text-left" disabled={!onPerson} onClick={() => c.reporter && onPerson?.(c.reporter.id)}>
                <span className="block text-[12px] text-ink3">Reported by</span>
                <Who name={c.reporter?.name} sub={c.reporter?.phone} />
              </button>
              <button className="text-left" disabled={!onPerson} onClick={() => c.subject && onPerson?.(c.subject.id)}>
                <span className="block text-[12px] text-ink3">About</span>
                <Who name={c.subject?.name} sub={c.subject?.phone} />
              </button>
            </div>
            {["open", "under_review"].includes(c.status) && (
              <div className="mt-4 flex flex-wrap gap-2">
                {c.status === "open" && <button className="kz-btn kz-btn-secondary kz-btn-sm" disabled={busy === c.id} onClick={() => void decide(c.id, "under_review")}>Start review</button>}
                <button className="kz-btn kz-btn-primary kz-btn-sm" disabled={busy === c.id} onClick={() => void decide(c.id, "resolved")}>Resolve</button>
                <button className="kz-btn kz-btn-quiet kz-btn-sm" disabled={busy === c.id} onClick={() => void decide(c.id, "dismissed")}>Dismiss</button>
                {c.subject && onPerson && <button className="kz-btn kz-btn-quiet kz-btn-sm" onClick={() => onPerson(c.subject!.id)}>Open account to suspend…</button>}
              </div>
            )}
          </Card>
        )}
      />
    </>
  );
}

/* ----------------------------------------------------------------- worker badges */

function Badges() {
  const list = useLoad(() => api.verificationQueue(), []);
  const [q, setQ] = useState("");
  const [level, setLevel] = useState("");
  const rows = list.data?.filter((v) => has(q, v.worker_name) && (!level || v.level === level)) ?? null;
  const { busy, run } = useAction();
  const { ask, dialog } = useAsk();

  async function decide(id: string, status: "approved" | "rejected" | "info_requested") {
    const notes =
      status === "approved"
        ? "ok"
        : await ask({
            title: status === "rejected" ? "Reject this request?" : "Ask for more information?",
            confirm: status === "rejected" ? "Reject" : "Ask",
            danger: status === "rejected",
            reason: "What the worker should know",
          });
    if (notes) await run(id, () => api.decideVerification(id, status, notes === "ok" ? undefined : notes), "Decision saved", list.reload);
  }

  return (
    <>
      {dialog}
      <Bar>
        <Search value={q} onChange={setQ} placeholder="Search worker" />
        <Pick
          label="Badge"
          value={level}
          onChange={setLevel}
          options={[["", "Any badge"], ["account_verified", "Account verified"], ["identity_verified", "Identity verified"], ["skill_verified", "Skill verified"], ["trusted_worker", "Trusted worker"]]}
        />
      </Bar>
      <List
        data={rows}
        error={list.error}
        empty="No badge requests waiting."
        render={(v) => (
          <Card key={v.id}>
            <div className="flex flex-wrap items-center gap-2">
              <p className="font-sans text-[15px] font-bold text-ink">{v.worker_name}</p>
              <Badge tone="brand">{label(v.level)}</Badge>
              <span className="ml-auto font-sans text-[12.5px] text-ink3">{ago(v.submitted_at)}</span>
            </div>
            <div className="mt-3 flex flex-wrap gap-2">
              {v.documents.length === 0 && <span className="font-sans text-[13px] text-ink3">No documents attached.</span>}
              {v.documents.map((doc) =>
                doc.content_type.startsWith("image/") ? (
                  <a key={doc.id} href={mediaSrc(doc.url)} target="_blank" rel="noreferrer">
                    {/* eslint-disable-next-line @next/next/no-img-element */}
                    <img src={mediaSrc(doc.url)} alt="Document" className="h-24 w-32 rounded-lg border border-line object-cover" />
                  </a>
                ) : (
                  <a key={doc.id} className="kz-btn kz-btn-secondary kz-btn-sm" href={mediaSrc(doc.url)} target="_blank" rel="noreferrer">Open PDF</a>
                ),
              )}
            </div>
            <div className="mt-4 flex flex-wrap gap-2">
              <button className="kz-btn kz-btn-primary kz-btn-sm" disabled={busy === v.id} onClick={() => void decide(v.id, "approved")}>Approve badge</button>
              <button className="kz-btn kz-btn-secondary kz-btn-sm" disabled={busy === v.id} onClick={() => void decide(v.id, "info_requested")}>Ask for more</button>
              <button className="kz-btn kz-btn-quiet kz-btn-sm !text-danger" disabled={busy === v.id} onClick={() => void decide(v.id, "rejected")}>Reject</button>
            </div>
          </Card>
        )}
      />
    </>
  );
}

/* ----------------------------------------------------------------- reviews */

function Reviews() {
  const [status, setStatus] = useState("flagged");
  const [rating, setRating] = useState("");
  const [q, setQ] = useState("");
  const list = useLoad(() => admin.reviews({ status: status || undefined, max_rating: rating ? Number(rating) : undefined }), [status, rating]);
  const rows = list.data?.filter((r) => has(q, r.comment, r.author_name, r.subject_name)) ?? null;
  const { busy, run } = useAction();

  return (
    <>
      <Bar>
        <Pick label="Status" value={status} onChange={setStatus} options={[["flagged", "Flagged by moderation"], ["published", "Published"], ["hidden", "Hidden"], ["", "All reviews"]]} />
        <Pick label="Rating" value={rating} onChange={setRating} options={[["", "Any rating"], ["3", "3 stars or less"], ["2", "2 stars or less"], ["1", "1 star"]]} />
        <Search value={q} onChange={setQ} placeholder="Search comment or person" />
      </Bar>
      <List
        data={rows}
        error={list.error}
        empty="No reviews here."
        render={(r) => (
          <Card key={r.id}>
            <div className="flex flex-wrap items-center gap-2">
              <span className="font-sans text-[15px] font-bold text-accent">{"★".repeat(r.rating)}<span className="text-line">{"★".repeat(5 - r.rating)}</span></span>
              <StatusBadge status={r.status} />
              {r.moderation_score !== null && <Badge tone="warning">Risk {Math.round(r.moderation_score * 100)}%</Badge>}
              <span className="ml-auto font-sans text-[12.5px] text-ink3">{ago(r.created_at)}</span>
            </div>
            <p className="mt-2 font-sans text-[14.5px] text-ink">{r.comment || <span className="text-ink3">No comment</span>}</p>
            <p className="mt-1 font-sans text-[12.5px] text-ink3">
              {r.author_name} about {r.subject_name}{r.moderation_note ? ` · ${r.moderation_note}` : ""}
            </p>
            <div className="mt-3 flex gap-2">
              {r.status !== "published" && <button className="kz-btn kz-btn-primary kz-btn-sm" disabled={busy === r.id} onClick={() => void run(r.id, () => admin.moderate(r.id, "publish"), "Review published", list.reload)}>Publish</button>}
              {r.status !== "hidden" && <button className="kz-btn kz-btn-secondary kz-btn-sm" disabled={busy === r.id} onClick={() => void run(r.id, () => admin.moderate(r.id, "hide"), "Review hidden", list.reload)}>Hide</button>}
            </div>
          </Card>
        )}
      />
    </>
  );
}

/* ----------------------------------------------------------------- fraud */

function Fraud({ onPerson }: { onPerson?: (id: string) => void }) {
  const [reviewed, setReviewed] = useState<"no" | "yes">("no");
  const [q, setQ] = useState("");
  const [risk, setRisk] = useState("");
  const list = useLoad(() => admin.fraud(reviewed === "yes"), [reviewed]);
  const rows = list.data?.filter((a) => has(q, a.subject?.name, a.subject?.phone, ...a.signals) && (!risk || a.score >= Number(risk))) ?? null;
  const { busy, run } = useAction();
  return (
    <>
      <Bar>
        <Pick label="Alerts" value={reviewed} onChange={setReviewed} options={[["no", "Not reviewed"], ["yes", "Reviewed"]]} />
        <Search value={q} onChange={setQ} placeholder="Search person or signal" />
        <Pick label="Risk" value={risk} onChange={setRisk} options={[["", "Any risk"], ["0.5", "50% or higher"], ["0.7", "70% or higher (high)"]]} />
      </Bar>
      <List
        data={rows}
        error={list.error}
        empty="No alerts."
        render={(a) => (
          <Card key={a.id}>
            <div className="flex flex-wrap items-center gap-3">
              <span className={`grid h-11 w-11 place-items-center rounded-xl font-display text-[15px] font-extrabold ${a.score >= 0.7 ? "bg-danger text-on-danger" : "bg-accent-soft text-accent-ink"}`}>
                {Math.round(a.score * 100)}
              </span>
              <Who name={a.subject?.name} sub={a.subject?.phone} />
              {a.subject_status && <StatusBadge status={a.subject_status} />}
              <span className="ml-auto font-sans text-[12.5px] text-ink3">{ago(a.created_at)}</span>
            </div>
            <ul className="mt-3 list-disc pl-5 font-sans text-[13.5px] text-ink2">
              {a.signals.map((s) => <li key={s}>{s}</li>)}
            </ul>
            <div className="mt-4 flex gap-2">
              {a.subject && onPerson && <button className="kz-btn kz-btn-secondary kz-btn-sm" onClick={() => onPerson(a.subject!.id)}>Open account</button>}
              {reviewed === "no" && (
                <button className="kz-btn kz-btn-quiet kz-btn-sm" disabled={busy === a.id} onClick={() => void run(a.id, () => admin.fraudReviewed(a.id), "Marked as reviewed", list.reload)}>
                  Mark reviewed
                </button>
              )}
            </div>
          </Card>
        )}
      />
    </>
  );
}
