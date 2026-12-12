"use client";

import { useState } from "react";
import { tsh } from "@/lib/domain";
import { useLiveEvent } from "@/lib/live";
import { fulfil, type CrewMember, type OpenJob, type TeamJob } from "./adminApi";
import { Badge, Empty, ErrorBox, label, Loading, Pick, SectionHead, StatusBadge, useAction, useLoad } from "./kit";

const STEP_LABEL: Record<string, string> = {
  worker_en_route: "Crew is on the way",
  arrived: "Crew has arrived",
  in_progress: "Work has started",
  completed: "Work is complete",
};

function waited(m: number) {
  if (m < 60) return `${m} min`;
  if (m < 60 * 24) return `${Math.round(m / 60)} h`;
  return `${Math.round(m / 1440)} d`;
}

/**
 * Jobs nobody has, for trusted staff to take with a crew they trust: take an
 * instant job inside the customer's range or bid on one taking bids, name the
 * crew, move it along, and share the payout once the customer has paid.
 */
export function Fulfil() {
  const [tab, setTab] = useState<"open" | "mine">("open");
  const [olderThan, setOlderThan] = useState("0");
  const open = useLoad(() => fulfil.open(Number(olderThan)), [olderThan]);
  const mine = useLoad(() => fulfil.mine(), []);
  const { busy, run } = useAction();
  useLiveEvent(["job", "bids"], () => {
    void open.reload();
    void mine.reload();
  });

  const reloadBoth = async () => {
    await open.reload();
    await mine.reload();
  };

  return (
    <div>
      <SectionHead
        title="Take jobs"
        subtitle="Jobs nobody has taken yet. Take an instant job at a price inside the customer's range, or bid on one taking bids — then send people you trust, move the job along, and share the pay once the customer has paid."
      />
      <div className="mb-5 flex flex-wrap items-center gap-2">
        {(
          [
            ["open", `Waiting for someone${open.data ? ` · ${open.data.length}` : ""}`],
            ["mine", `My team's jobs${mine.data ? ` · ${mine.data.length}` : ""}`],
          ] as const
        ).map(([k, l]) => (
          <button
            key={k}
            onClick={() => setTab(k)}
            aria-pressed={tab === k}
            className={`rounded-full border px-4 py-2 font-sans text-[13.5px] font-bold ${tab === k ? "border-brand bg-brand text-brand-ink" : "border-line bg-surface text-ink2 hover:border-ink3"}`}
          >
            {l}
          </button>
        ))}
        {tab === "open" && (
          <div className="ml-auto">
            <Pick
              label="Waiting"
              value={olderThan}
              onChange={setOlderThan}
              options={[["0", "Any time"], ["30", "Over 30 minutes"], ["120", "Over 2 hours"], ["1440", "Over a day"]]}
            />
          </div>
        )}
      </div>

      {tab === "open" ? (
        open.error ? (
          <ErrorBox>{open.error}</ErrorBox>
        ) : !open.data ? (
          <Loading />
        ) : open.data.length === 0 ? (
          <Empty>Every job has someone on it.</Empty>
        ) : (
          <div className="grid gap-4 lg:grid-cols-2">
            {open.data.map((j) => (
              <OpenCard key={j.id} job={j} busy={busy === j.id} run={run} onDone={reloadBoth} />
            ))}
          </div>
        )
      ) : mine.error ? (
        <ErrorBox>{mine.error}</ErrorBox>
      ) : !mine.data ? (
        <Loading />
      ) : mine.data.length === 0 ? (
        <Empty>Your team has no jobs yet. Take one from &ldquo;Waiting for someone&rdquo;.</Empty>
      ) : (
        <div className="grid gap-4">
          {mine.data.map((j) => (
            <TeamCard key={j.id} job={j} busy={busy === j.id} run={run} onDone={reloadBoth} />
          ))}
        </div>
      )}
    </div>
  );
}

type Run = (key: string, fn: () => Promise<unknown>, ok?: string, after?: () => unknown) => Promise<boolean>;

function OpenCard({ job: j, busy, run, onDone }: { job: OpenJob; busy: boolean; run: Run; onDone: () => Promise<void> }) {
  const [price, setPrice] = useState(String(j.budget_max));
  const [mode, setMode] = useState<"idle" | "bid">("idle");
  const [amount, setAmount] = useState(String(j.budget_max));
  const [duration, setDuration] = useState(j.estimated_duration);
  const [message, setMessage] = useState("");
  return (
    <article className="rounded-2xl border border-line bg-surface p-5 shadow-[var(--shadowSm)]">
      <div className="flex flex-wrap items-center gap-2">
        <Badge tone={j.status === "matching" ? "danger" : "info"}>{j.status === "matching" ? "Instant · nobody accepted" : "Taking bids"}</Badge>
        <span className="font-sans text-[12.5px] font-semibold text-ink3">Waiting {waited(j.waiting_minutes)}</span>
        <span className="ml-auto font-sans text-[12.5px] text-ink3">{j.reference}</span>
      </div>
      <h3 className="mt-3 font-display text-[17px] font-bold text-ink">{j.task}</h3>
      <p className="font-sans text-[13px] text-ink2">
        {j.service_en} · {j.address ?? "—"} · for {j.customer_first_name ?? "a customer"}
      </p>
      <p className="mt-2 line-clamp-2 font-sans text-[13.5px] text-ink">{j.description}</p>
      <p className="mt-2 font-sans text-[14px] font-extrabold tabular-nums text-ink">
        {tsh(j.budget_min)} – {tsh(j.budget_max)} <span className="font-semibold text-ink3">· {j.estimated_duration}</span>
      </p>
      {j.status === "bidding" && (
        <p className="mt-1 font-sans text-[12.5px] text-ink3">
          {j.open_bids} other {j.open_bids === 1 ? "offer" : "offers"} so far{j.you_bid ? " · your team has bid" : ""}
        </p>
      )}

      <div className="mt-4 border-t border-line pt-4">
        {j.can_take ? (
          <div className="flex flex-wrap items-end gap-2">
            <label className="flex flex-col gap-1">
              <span className="font-sans text-[12px] font-bold text-ink2">Price (inside their range)</span>
              <input
                type="number"
                min={j.budget_min}
                max={j.budget_max}
                value={price}
                onChange={(e) => setPrice(e.target.value)}
                className="kz-input w-[160px]"
              />
            </label>
            <button
              disabled={busy}
              onClick={() => run(j.id, () => fulfil.take(j.id, Number(price)), "Your team has the job — now name the crew", onDone)}
              className="kz-btn kz-btn-primary"
            >
              Take this job
            </button>
          </div>
        ) : j.you_bid ? (
          <p className="font-sans text-[13px] font-semibold text-ink2">Your bid is with the customer — they choose.</p>
        ) : mode === "idle" ? (
          <button onClick={() => setMode("bid")} className="kz-btn kz-btn-primary">
            Bid with my team
          </button>
        ) : (
          <div className="grid gap-2 sm:grid-cols-[140px_1fr]">
            <label className="flex flex-col gap-1">
              <span className="font-sans text-[12px] font-bold text-ink2">Your price</span>
              <input type="number" value={amount} onChange={(e) => setAmount(e.target.value)} className="kz-input" />
            </label>
            <label className="flex flex-col gap-1">
              <span className="font-sans text-[12px] font-bold text-ink2">How long</span>
              <input value={duration} onChange={(e) => setDuration(e.target.value)} className="kz-input" />
            </label>
            <label className="flex flex-col gap-1 sm:col-span-2">
              <span className="font-sans text-[12px] font-bold text-ink2">Message to the customer (optional)</span>
              <input value={message} onChange={(e) => setMessage(e.target.value)} placeholder="A KAZI team: staff-vetted crew, managed by KAZI." className="kz-input" />
            </label>
            <div className="flex gap-2 sm:col-span-2">
              <button
                disabled={busy || !Number(amount) || !duration.trim()}
                onClick={() => run(j.id, () => fulfil.bid(j.id, Number(amount), duration.trim(), message.trim()), "Bid sent — the customer chooses", onDone)}
                className="kz-btn kz-btn-primary"
              >
                Send bid
              </button>
              <button onClick={() => setMode("idle")} className="kz-btn kz-btn-quiet">
                Cancel
              </button>
            </div>
          </div>
        )}
      </div>
    </article>
  );
}

function TeamCard({ job: j, busy, run, onDone }: { job: TeamJob; busy: boolean; run: Run; onDone: () => Promise<void> }) {
  const [crew, setCrew] = useState<CrewMember[]>(j.crew.length ? j.crew : [{ name: "", phone: "", lead: true }]);
  const [editingCrew, setEditingCrew] = useState(j.crew.length === 0);
  const [shares, setShares] = useState<{ name: string; phone: string; amount: string }[]>(
    (j.crew.length ? j.crew : [{ name: "", phone: "" }]).map((m) => ({ name: m.name, phone: m.phone ?? "", amount: "" })),
  );
  const shareTotal = shares.reduce((n, s) => n + (Number(s.amount) || 0), 0);

  return (
    <article className="rounded-2xl border border-line bg-surface p-5 shadow-[var(--shadowSm)]">
      <div className="flex flex-wrap items-center gap-2">
        <StatusBadge status={j.status} />
        {j.paid && <Badge tone="success">Paid</Badge>}
        <span className="ml-auto font-sans text-[12.5px] text-ink3">{j.reference}</span>
      </div>
      <h3 className="mt-3 font-display text-[17px] font-bold text-ink">{j.task}</h3>
      <p className="font-sans text-[13px] text-ink2">
        {j.address ?? "—"} · {j.agreed_price != null ? tsh(j.agreed_price) : "—"}
      </p>
      {j.customer.name && (
        <p className="mt-1 font-sans text-[13px] text-ink2">
          Customer: <span className="font-semibold text-ink">{j.customer.name}</span>
          {j.customer.phone && (
            <a href={`tel:${j.customer.phone}`} className="ml-2 font-bold text-brand">
              {j.customer.phone}
            </a>
          )}
        </p>
      )}

      {/* The crew */}
      <div className="mt-4 rounded-xl bg-surface2 p-4">
        <div className="flex items-center justify-between">
          <p className="font-sans text-[13px] font-extrabold uppercase tracking-[0.05em] text-ink3">Crew</p>
          {!editingCrew && !j.paid && (
            <button onClick={() => setEditingCrew(true)} className="font-sans text-[13px] font-bold text-brand">
              Edit
            </button>
          )}
        </div>
        {editingCrew ? (
          <div className="mt-2 grid gap-2">
            {crew.map((m, i) => (
              <div key={i} className="grid gap-2 sm:grid-cols-[1fr_180px_auto_auto]">
                <input value={m.name} onChange={(e) => setCrew(crew.map((x, k) => (k === i ? { ...x, name: e.target.value } : x)))} placeholder="Name" className="kz-input" />
                <input value={m.phone ?? ""} onChange={(e) => setCrew(crew.map((x, k) => (k === i ? { ...x, phone: e.target.value } : x)))} placeholder="Phone" className="kz-input" />
                <label className="flex items-center gap-1 font-sans text-[12.5px] font-semibold text-ink2">
                  <input type="radio" checked={!!m.lead} onChange={() => setCrew(crew.map((x, k) => ({ ...x, lead: k === i })))} />
                  Lead
                </label>
                {crew.length > 1 && (
                  <button onClick={() => setCrew(crew.filter((_, k) => k !== i))} className="font-sans text-[12.5px] font-bold text-danger">
                    Remove
                  </button>
                )}
              </div>
            ))}
            <div className="flex flex-wrap gap-2">
              <button onClick={() => setCrew([...crew, { name: "", phone: "" }])} className="kz-btn kz-btn-quiet kz-btn-sm">
                + Add a person
              </button>
              <button
                disabled={busy || crew.some((m) => m.name.trim().length < 2)}
                onClick={async () => {
                  const ok = await run(j.id, () => fulfil.crew(j.id, crew.map((m) => ({ ...m, name: m.name.trim(), phone: m.phone?.trim() || null }))), "Crew saved — the customer has the lead's number", onDone);
                  if (ok) setEditingCrew(false);
                }}
                className="kz-btn kz-btn-primary kz-btn-sm"
              >
                Save crew
              </button>
            </div>
          </div>
        ) : (
          <ul className="mt-2 flex flex-wrap gap-2">
            {j.crew.map((m) => (
              <li key={m.name} className="rounded-full bg-surface px-3 py-1.5 font-sans text-[13px] font-semibold text-ink">
                {m.name}
                {m.lead && <span className="ml-1 text-brand">· lead</span>}
                {m.phone && <span className="ml-1 text-ink3">{m.phone}</span>}
              </li>
            ))}
          </ul>
        )}
      </div>

      {/* Next step */}
      {j.next_step && (
        <div className="mt-4 flex flex-wrap items-center gap-3">
          <button
            disabled={busy || (j.next_step === "worker_en_route" && j.crew.length === 0)}
            onClick={() => run(j.id, () => fulfil.step(j.id, j.next_step!), `${STEP_LABEL[j.next_step!]} — the customer has been told`, onDone)}
            className="kz-btn kz-btn-primary"
          >
            Mark: {STEP_LABEL[j.next_step]}
          </button>
          {j.next_step === "worker_en_route" && j.crew.length === 0 && (
            <span className="font-sans text-[12.5px] font-semibold text-accent-ink">Name the crew first.</span>
          )}
        </div>
      )}
      {j.status === "payment_pending" && (
        <p className="mt-4 font-sans text-[13.5px] font-semibold text-accent-ink">Done — waiting for the customer to pay.</p>
      )}

      {/* Share the pay */}
      {j.paid && j.payout != null && j.shared === 0 && (
        <div className="mt-4 rounded-xl border border-line p-4">
          <p className="font-sans text-[14px] font-extrabold text-ink">Share the pay · {tsh(j.payout)} paid out to you</p>
          <p className="font-sans text-[12.5px] text-ink3">Record what each person got. Whatever is left stays with you.</p>
          <div className="mt-3 grid gap-2">
            {shares.map((s, i) => (
              <div key={i} className="grid gap-2 sm:grid-cols-[1fr_160px_140px_auto]">
                <input value={s.name} onChange={(e) => setShares(shares.map((x, k) => (k === i ? { ...x, name: e.target.value } : x)))} placeholder="Name" className="kz-input" />
                <input value={s.phone} onChange={(e) => setShares(shares.map((x, k) => (k === i ? { ...x, phone: e.target.value } : x)))} placeholder="Phone" className="kz-input" />
                <input type="number" value={s.amount} onChange={(e) => setShares(shares.map((x, k) => (k === i ? { ...x, amount: e.target.value } : x)))} placeholder="TSh" className="kz-input" />
                {shares.length > 1 && (
                  <button onClick={() => setShares(shares.filter((_, k) => k !== i))} className="font-sans text-[12.5px] font-bold text-danger">
                    Remove
                  </button>
                )}
              </div>
            ))}
          </div>
          <div className="mt-3 flex flex-wrap items-center gap-3">
            <button onClick={() => setShares([...shares, { name: "", phone: "", amount: "" }])} className="kz-btn kz-btn-quiet kz-btn-sm">
              + Add a person
            </button>
            <span className={`font-sans text-[13px] font-bold tabular-nums ${shareTotal > j.payout ? "text-danger" : "text-ink2"}`}>
              {tsh(shareTotal)} shared · {tsh(Math.max(0, j.payout - shareTotal))} stays with you
            </span>
            <button
              disabled={busy || shareTotal <= 0 || shareTotal > j.payout || shares.some((s) => Number(s.amount) > 0 && s.name.trim().length < 2)}
              onClick={() =>
                run(
                  j.id,
                  () => fulfil.share(j.id, shares.filter((s) => Number(s.amount) > 0).map((s) => ({ name: s.name.trim(), phone: s.phone.trim() || undefined, amount: Number(s.amount) }))),
                  "Shares recorded",
                  onDone,
                )
              }
              className="kz-btn kz-btn-primary kz-btn-sm ml-auto"
            >
              Record shares
            </button>
          </div>
        </div>
      )}
      {j.status !== "paid" && !j.next_step && j.status !== "payment_pending" && <p className="mt-3 font-sans text-[12.5px] text-ink3">{label(j.status)}</p>}
    </article>
  );
}
