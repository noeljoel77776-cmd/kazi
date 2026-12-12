"use client";

import Link from "next/link";
import { useParams, useRouter } from "next/navigation";
import { useCallback, useEffect, useState } from "react";
import { DispatchStatus } from "@/components/Dispatch";
import { CancelDialog } from "@/components/CancelDialog";
import { ReportDialog } from "@/components/ReportDialog";
import {
  CALENDAR,
  CASH,
  CHAT_BUBBLE,
  CHECK,
  CLOCK,
  Icon,
  PHONE_CALL,
  PIN,
  RECEIPT,
  Star,
  VerifiedBadge,
} from "@/components/Icon";
import { KaziMap, type MapPoint } from "@/components/KaziMap";
import { WorkerCard } from "@/components/WorkerCard";
import { Avatar, Radio } from "@/components/ui";
import { api, ApiError, mediaSrc } from "@/lib/api";
import { C, RATING_WORDS } from "@/lib/copy";
import { platformFee, tsh } from "@/lib/domain";
import {
  NEXT_WORKER_ACTION,
  serviceName,
  STATUS_LABEL,
  statusTone,
  TRACKED,
} from "@/lib/labels";
import { useSession, useT } from "@/lib/session";
import { useLiveConnected, useLiveEvent, useSynced } from "@/lib/live";
import type {
  Bid,
  Job,
  Media,
  PaymentMethod,
  PaymentQuote,
  Worker,
} from "@/lib/types";

/** Statuses where the job is still changing under us and worth re-reading. */
const LIVE = [
  "bidding",
  "matching",
  "worker_selected",
  "worker_en_route",
  "arrived",
  "in_progress",
];

export default function JobPage() {
  const { id } = useParams<{ id: string }>();
  const router = useRouter();
  const { user, theme, lang } = useSession();
  const t = useT();

  const [job, setJob] = useState<Job | null>(null);
  const [bids, setBids] = useState<Bid[]>([]);
  const [matches, setMatches] = useState<Worker[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [cancelling, setCancelling] = useState(false);
  const [reporting, setReporting] = useState(false);

  const load = useCallback(async () => {
    try {
      const j = await api.job(id);
      setJob(j);
      if (j.status === "bidding") {
        const [b, m] = await Promise.all([
          api.bids(id).catch(() => []),
          j.customer_id === user?.id
            ? api.matches(id).catch(() => [])
            : Promise.resolve([]),
        ]);
        setBids(b);
        setMatches(m);
      }
    } catch (err) {
      setError(err instanceof ApiError ? err.message : "Could not load the job");
    }
  }, [id, user?.id]);

  useEffect(() => {
    void load();
  }, [load]);

  // Bids, status changes and news about this job arrive over the socket the
  // moment they happen; the timer only runs while the socket is down.
  const connected = useLiveConnected();
  useLiveEvent(["bids", "job", "notification"], (e) => {
    if (e.data.job_id === id) void load();
  });
  // Acted on from this person's phone (or a reconnect): re-read.
  useSynced(["jobs", "billing"], (e) => {
    if (!e.data.job_id || e.data.job_id === id) void load();
  });
  useEffect(() => {
    if (!job || !LIVE.includes(job.status) || connected) return;
    const timer = setInterval(() => void load(), 8000);
    return () => clearInterval(timer);
  }, [job, load, connected]);

  if (error) return <Banner tone="danger">{error}</Banner>;
  if (!job) return <div className="kz-shimmer h-72 rounded-3xl" />;

  const isCustomer = job.customer_id === user?.id;
  const myBid =
    !isCustomer && user
      ? bids.find(
          (b) =>
            b.worker_user_id === user.id &&
            ["submitted", "countered", "revised"].includes(b.status),
        )
      : undefined;
  const isWorker = job.worker?.user_id === user?.id;

  async function act(fn: () => Promise<unknown>) {
    setBusy(true);
    setError(null);
    try {
      await fn();
      await load();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : "Something went wrong");
    } finally {
      setBusy(false);
    }
  }

  // Whoever the other side is — the worker for a customer, the customer for
  // the worker.
  const counterpartId = isCustomer ? job.worker?.user_id : job.customer_id;
  const counterpartName = isCustomer
    ? (job.worker?.name.split(" ")[0] ?? "")
    : job.customer_name.split(" ")[0];

  const tone = statusTone(job.status);
  const toneClass = {
    brand: "bg-brand-soft text-brand",
    accent: "bg-accent-soft text-accent-ink",
    success: "bg-success-soft text-success",
    danger: "bg-danger-soft text-danger",
  }[tone];

  return (
    <div className="mx-auto flex max-w-3xl flex-col gap-5">
      <button
        onClick={() => router.back()}
        className="flex w-fit items-center gap-1 font-sans text-[13.5px] font-bold text-ink2 hover:text-ink"
      >
        ← {t(C.back)}
      </button>

      <header className="flex flex-wrap items-start justify-between gap-4">
        <div className="min-w-0">
          <h1 className="font-display text-[28px] font-bold leading-[1.15] tracking-[-0.03em] sm:text-[34px]">
            {job.task}
          </h1>
          <p className="mt-2 font-sans text-[14px] font-medium text-ink2">
            {serviceName(job.service, lang)} · {job.address.line1}
          </p>
        </div>
        <span
          className={`flex-none rounded-full px-[14px] py-[7px] font-sans text-[12.5px] font-bold ${toneClass}`}
        >
          {t(STATUS_LABEL[job.status])}
        </span>
      </header>

      {error && <Banner tone="danger">{error}</Banner>}

      {job.status === "matching" && isCustomer && <DispatchStatus jobId={job.id} />}
      {/* A hire request can be out on a job that is also collecting bids. */}
      {job.status === "bidding" && isCustomer && <DispatchStatus jobId={job.id} onlyWhenOffered />}

      {job.status === "bidding" && isCustomer && (
        <BiddingView
          job={job}
          bids={bids}
          matches={matches}
          theme={theme}
          busy={busy}
          onAccept={(bidId) => act(() => api.acceptBid(job.id, bidId))}
          onCounter={(bidId, amount, note) =>
            act(() => api.counterBid(job.id, bidId, amount, note || undefined))
          }
          onDecline={(bidId) => act(() => api.withdrawBid(job.id, bidId))}
          onAssign={(workerId) => act(() => api.assign(job.id, workerId))}
        />
      )}

      {job.status === "bidding" && !isCustomer && (
        myBid ? (
          <WorkerBidStatus
            bid={myBid}
            busy={busy}
            onRevise={(amount, note) =>
              act(() => api.counterBid(job.id, myBid.id, amount, note || undefined))
            }
            onWithdraw={() => act(() => api.withdrawBid(job.id, myBid.id))}
            onAccept={() => act(() => api.acceptBid(job.id, myBid.id))}
          />
        ) : (
          <WorkerBidView
            job={job}
            busy={busy}
            onBid={(body) => act(() => api.submitBid(job.id, body))}
          />
        )
      )}

      {TRACKED.includes(job.status) && job.worker && (
        <TrackView
          job={job}
          theme={theme}
          isWorker={isWorker}
          busy={busy}
          onAdvance={(status) => act(() => api.setStatus(job.id, status))}
        />
      )}

      {job.status === "payment_pending" && isCustomer && (
        <PayView job={job} busy={busy} onPaid={load} />
      )}

      {job.status === "paid" && <RateView job={job} isCustomer={isCustomer} />}

      {job.status === "cancelled" && job.cancel_reason && (
        <div className="flex gap-3 rounded-2xl border border-line bg-surface p-4">
          <span aria-hidden className="mt-[3px] h-2.5 w-2.5 flex-none rounded-full bg-danger" />
          <div>
            <p className="font-sans text-[14.5px] font-extrabold text-ink">
              {(job.cancelled_by === "customer" && isCustomer) || (job.cancelled_by === "worker" && isWorker)
                ? t(["You cancelled", "Uliisitisha"] as const)
                : job.cancelled_by === "customer"
                  ? t(["The customer cancelled", "Mteja aliisitisha"] as const)
                  : job.cancelled_by === "worker"
                    ? t(["The worker cancelled", "Fundi aliisitisha"] as const)
                    : t(["KAZI cancelled this job", "KAZI iliisitisha kazi hii"] as const)}
            </p>
            <p className="mt-0.5 font-sans text-[13.5px] font-medium text-ink2">{job.cancel_reason}</p>
          </div>
        </div>
      )}

      <JobDetails job={job} />

      <div className="flex flex-wrap items-center justify-center gap-x-6 gap-y-2">
        {((isCustomer &&
          ["requested", "bidding", "matching", "worker_selected", "worker_en_route", "arrived"].includes(job.status)) ||
          (isWorker && ["worker_selected", "worker_en_route", "arrived"].includes(job.status))) && (
            <button
              onClick={() => setCancelling(true)}
              disabled={busy}
              className="min-h-[44px] font-sans text-[13.5px] font-bold text-ink3 underline underline-offset-4 hover:text-danger"
            >
              {t(C.cancelJob)}
            </button>
          )}

        {/* Reporting stays available for the whole life of the job, not just
            at the end — the reason to report often appears mid-job. */}
        {counterpartId && (
          <button
            onClick={() => setReporting(true)}
            className="min-h-[44px] font-sans text-[13.5px] font-bold text-ink3 underline underline-offset-4 hover:text-danger"
          >
            {t([`Report ${counterpartName}`, `Ripoti ${counterpartName}`] as const)}
          </button>
        )}
      </div>

      {reporting && counterpartId && (
        <ReportDialog
          subjectId={counterpartId}
          subjectName={counterpartName}
          jobId={job.id}
          onClose={() => setReporting(false)}
        />
      )}

      {cancelling && (
        <CancelDialog
          jobId={job.id}
          onClose={() => setCancelling(false)}
          onCancelled={() => {
            setCancelling(false);
            void load();
          }}
        />
      )}
    </div>
  );
}

// --------------------------------------------------------------------------- shared

function Banner({
  tone,
  children,
}: {
  tone: "danger" | "success";
  children: React.ReactNode;
}) {
  const cls =
    tone === "danger"
      ? "border-danger bg-danger-soft text-danger"
      : "border-success bg-success-soft text-success";
  return (
    <p
      role="alert"
      className={`rounded-2xl border p-4 font-sans text-[13.5px] font-semibold ${cls}`}
    >
      {children}
    </p>
  );
}

function Panel({
  title,
  children,
  className = "",
}: {
  title?: string;
  children: React.ReactNode;
  className?: string;
}) {
  return (
    <section
      className={`rounded-3xl border border-line bg-surface p-5 sm:p-6 ${className}`}
    >
      {title && (
        <h2 className="mb-4 font-display text-[17px] font-bold tracking-[-0.015em]">
          {title}
        </h2>
      )}
      {children}
    </section>
  );
}

/**
 * One fact from the job, as its own tile. Reads faster than a label/value list,
 * and the price — the number people look for — stays visually distinct.
 */
function Tile({
  icon,
  label,
  value,
  accent = false,
}: {
  icon: string;
  label: string;
  value: string;
  accent?: boolean;
}) {
  return (
    <div
      className={`rounded-2xl p-[14px] ${
        accent ? "bg-brand-soft" : "border border-line bg-surface"
      }`}
    >
      <Icon
        d={icon}
        size={17}
        width={2}
        className={accent ? "text-brand" : "text-ink3"}
      />
      <dd
        className={`mt-[10px] font-sans text-[15px] font-extrabold leading-tight ${
          accent ? "text-brand" : "text-ink"
        }`}
      >
        {value}
      </dd>
      <dt className="mt-1 font-sans text-[11.5px] font-semibold text-ink3">{label}</dt>
    </div>
  );
}

function JobDetails({ job }: { job: Job }) {
  const t = useT();
  return (
    <Panel>
      <div className="mb-4 flex items-baseline justify-between gap-3">
        <h2 className="font-display text-[17px] font-bold tracking-[-0.015em]">
          {t(["Job details", "Maelezo ya kazi"] as const)}
        </h2>
        <span className="font-sans text-[12px] font-semibold text-ink3">
          {job.reference}
        </span>
      </div>

      <blockquote className="rounded-2xl bg-surface2 p-4 font-sans text-[14px] font-medium leading-[1.6] text-ink2">
        {job.description}
      </blockquote>

      {job.photos.length > 0 && <JobPhotos photos={job.photos} />}

      <dl className="mt-4 grid grid-cols-2 gap-3 lg:grid-cols-4">
        <Tile
          icon={CLOCK}
          label={t(["Estimated time", "Muda"] as const)}
          value={job.estimated_duration}
        />
        <Tile
          icon={CASH}
          label={
            job.agreed_price !== null
              ? t(["Agreed price", "Bei iliyokubaliwa"] as const)
              : t(["Fair price", "Bei inayofaa"] as const)
          }
          value={
            job.agreed_price !== null
              ? tsh(job.agreed_price)
              : `${tsh(job.budget_min)}–${job.budget_max.toLocaleString("en-US")}`
          }
          accent
        />
        <Tile
          icon={PIN}
          label={t(["Where", "Wapi"] as const)}
          value={job.address.line1}
        />
        <Tile
          icon={CALENDAR}
          label={t(["When", "Lini"] as const)}
          value={new Date(job.scheduled_for).toLocaleString(undefined, {
            day: "numeric",
            month: "short",
            hour: "2-digit",
            minute: "2-digit",
          })}
        />
      </dl>
    </Panel>
  );
}

// --------------------------------------------------------------------------- bidding

function BiddingView({
  job,
  bids,
  matches,
  theme,
  busy,
  onAccept,
  onCounter,
  onDecline,
  onAssign,
}: {
  job: Job;
  bids: Bid[];
  matches: Worker[];
  theme: "light" | "dark";
  busy: boolean;
  onAccept: (bidId: string) => void;
  onCounter: (bidId: string, amount: number, note: string) => void;
  onDecline: (bidId: string) => void;
  onAssign: (workerId: string) => void;
}) {
  const t = useT();
  const [focus, setFocus] = useState<string | null>(null);

  const points: MapPoint[] = matches.map((w) => ({
    id: w.id,
    lat: w.lat,
    lng: w.lng,
    initial: w.initials[0],
    label: tsh(w.quoted_price ?? 0),
    focused: focus === w.id,
  }));

  return (
    <>
      {matches.length > 0 && (
        <div className="overflow-hidden rounded-3xl border border-line">
          <KaziMap
            theme={theme}
            home={{ lat: job.address.lat, lng: job.address.lng }}
            points={points}
            radiusMeters={2600}
            onPick={setFocus}
            height={300}
          />
        </div>
      )}

      <section>
        <h2 className="mb-4 font-display text-[17px] font-bold tracking-[-0.015em]">
          {bids.length > 0
            ? t([`${bids.length} bids received`, `Bei ${bids.length} zimefika`] as const)
            : t(["Waiting for bids", "Inasubiri bei"] as const)}
        </h2>
        <div className="flex flex-col gap-4">
          {bids.map((b) => (
            <BidCard
              key={b.id}
              bid={b}
              busy={busy}
              onAccept={() => onAccept(b.id)}
              onCounter={(amount, note) => onCounter(b.id, amount, note)}
              onDecline={() => onDecline(b.id)}
            />
          ))}
          {bids.length === 0 && (
            <p className="rounded-3xl border border-dashed border-line p-8 text-center font-sans text-[13.5px] font-medium text-ink2">
              {t([
                "Workers nearby have been notified. Offers usually arrive within a few minutes.",
                "Wafanyakazi wa karibu wamearifiwa. Bei kawaida hufika ndani ya dakika chache.",
              ] as const)}
            </p>
          )}
        </div>
      </section>

      {matches.length > 0 && (
        <section>
          <h2 className="mb-4 font-display text-[17px] font-bold tracking-[-0.015em]">
            {t(["Available now — hire instantly", "Wapo sasa — ajiri sasa"] as const)}
          </h2>
          <div className="grid gap-4 sm:grid-cols-2">
            {matches.slice(0, 6).map((w, i) => (
              <WorkerCard
                key={w.id}
                worker={w}
                featured={focus ? focus === w.id : i === 0}
                action={t(["Hire now", "Ajiri sasa"] as const)}
                onAction={() => onAssign(w.id)}
              />
            ))}
          </div>
        </section>
      )}
    </>
  );
}

function BidCard({
  bid,
  busy,
  onAccept,
  onCounter,
  onDecline,
}: {
  bid: Bid;
  busy: boolean;
  onAccept: () => void;
  onCounter: (amount: number, note: string) => void;
  onDecline: () => void;
}) {
  const t = useT();
  const [countering, setCountering] = useState(false);
  const [amount, setAmount] = useState(bid.current_amount);
  const [note, setNote] = useState("");

  const yourMove = bid.awaiting === "customer";
  const settled = bid.awaiting === null;

  return (
    <article
      className={`overflow-hidden rounded-3xl border bg-surface ${
        bid.best_match ? "border-brand" : "border-line"
      }`}
    >
      <div className={`p-5 ${bid.best_match ? "bg-brand-soft" : ""}`}>
        {bid.best_match && (
          <span className="mb-3 inline-flex rounded-full bg-brand px-[10px] py-1 font-sans text-[10px] font-extrabold uppercase tracking-[0.09em] text-brand-ink">
            {t(C.bestMatch)}
          </span>
        )}
        <div className="flex items-start gap-3">
          <Avatar initials={bid.worker_initials} tone={bid.best_match} />
          <div className="min-w-0 flex-1">
            <div className="flex items-center gap-[6px]">
              <span className="truncate font-sans text-[15.5px] font-bold text-ink">
                {bid.worker_name}
              </span>
              {bid.worker_verification && <VerifiedBadge size={15} />}
            </div>
            <div className="mt-1 flex items-center gap-2 font-sans text-[12.5px] font-semibold text-ink2">
              <span className="flex items-center gap-[3px]">
                <Star size={12} />
                {bid.worker_rating.toFixed(2)}
              </span>
              <span>·</span>
              <span>
                {bid.worker_completed_jobs.toLocaleString("en-US")} {t(C.jobsLabel)}
              </span>
            </div>
          </div>
          <div className="flex-none text-right">
            <p className="font-sans text-[22px] font-extrabold leading-none text-brand">
              {tsh(bid.current_amount)}
            </p>
            <p className="mt-[6px] font-sans text-[11.5px] font-semibold text-ink3">
              {bid.estimated_duration}
            </p>
          </div>
        </div>
      </div>

      <div className="p-5 pt-4">
        {/* The whole exchange, so it is obvious what was offered and by whom. */}
        <ol className="flex flex-col gap-2">
          {bid.messages.map((m, i) => {
            const fromWorker = m.author_role === "worker";
            return (
              <li
                key={i}
                className={`max-w-[85%] rounded-2xl px-4 py-3 ${
                  fromWorker
                    ? "self-start bg-surface2"
                    : "self-end bg-brand-soft"
                }`}
              >
                <p
                  className={`font-sans text-[13px] font-extrabold ${
                    fromWorker ? "text-ink" : "text-brand"
                  }`}
                >
                  {tsh(m.amount)}
                </p>
                {m.note && (
                  <p className="mt-1 font-sans text-[13px] font-medium leading-[1.55] text-ink2">
                    {m.note}
                  </p>
                )}
              </li>
            );
          })}
        </ol>

        {bid.rounds > 0 && (
          <p className="mt-3 font-sans text-[11.5px] font-semibold text-ink3">
            {yourMove
              ? t(["Your move", "Zamu yako"] as const)
              : settled
                ? t(["Closed", "Imefungwa"] as const)
                : t([
                    "Waiting for their reply",
                    "Inasubiri jibu lao",
                  ] as const)}
          </p>
        )}

        {countering ? (
          <div className="mt-4 rounded-2xl border border-line bg-surface2 p-4">
            <label className="block">
              <span className="mb-2 block font-sans text-[13px] font-bold">
                {t(["Your offer (TSh)", "Bei yako (TSh)"] as const)}
              </span>
              <input
                type="number"
                value={amount}
                onChange={(e) => setAmount(Number(e.target.value))}
                className="min-h-[50px] w-full rounded-xl border border-line bg-surface px-4 font-sans text-[16px] font-bold text-ink outline-none focus:border-brand"
              />
            </label>
            <input
              value={note}
              onChange={(e) => setNote(e.target.value)}
              placeholder={t([
                "Why? e.g. the lawn is small",
                "Kwa nini? mfano nyasi ni chache",
              ] as const)}
              className="mt-3 min-h-[46px] w-full rounded-xl border border-line bg-surface px-4 font-sans text-[14px] font-medium outline-none focus:border-brand"
            />
            <div className="mt-3 flex gap-2">
              <button
                onClick={() => setCountering(false)}
                className="min-h-[44px] flex-1 rounded-full border border-line font-sans text-[13.5px] font-bold text-ink2"
              >
                {t(C.back)}
              </button>
              <button
                onClick={() => {
                  onCounter(amount, note);
                  setCountering(false);
                  setNote("");
                }}
                disabled={busy || amount <= 0}
                className="min-h-[44px] flex-[2] rounded-full bg-ink font-sans text-[13.5px] font-bold text-bg"
              >
                {t(["Send offer", "Tuma bei"] as const)}
              </button>
            </div>
          </div>
        ) : (
          yourMove && (
            <div className="mt-4 flex flex-wrap gap-2">
              <button
                onClick={onAccept}
                disabled={busy}
                className="flex min-h-[48px] flex-[2] items-center justify-center gap-2 rounded-full bg-brand font-sans text-[14px] font-bold text-brand-ink hover:bg-brand-deep"
              >
                <Icon d={CHECK} size={17} width={2.6} />
                {t([`Accept ${tsh(bid.current_amount)}`, `Kubali ${tsh(bid.current_amount)}`] as const)}
              </button>
              <button
                onClick={() => {
                  setAmount(bid.current_amount);
                  setCountering(true);
                }}
                disabled={busy || bid.rounds >= 6}
                className="min-h-[48px] flex-1 rounded-full border-[1.5px] border-ink font-sans text-[13.5px] font-bold text-ink disabled:border-line disabled:text-ink3"
              >
                {t(["Negotiate", "Jadili bei"] as const)}
              </button>
              <button
                onClick={onDecline}
                disabled={busy}
                className="min-h-[48px] rounded-full px-4 font-sans text-[13px] font-bold text-ink3 hover:text-danger"
              >
                {t(["Decline", "Kataa"] as const)}
              </button>
            </div>
          )
        )}
      </div>
    </article>
  );
}

/**
 * The worker's half of a negotiation.
 *
 * They see the number currently on the table and, when it is their turn, a way
 * to come back with a different one. Before this the API accepted a worker's
 * counter-offer on a bid it refused to show them, so this view could not exist.
 */
function WorkerBidStatus({
  bid,
  busy,
  onRevise,
  onWithdraw,
  onAccept,
}: {
  bid: Bid;
  busy: boolean;
  onRevise: (amount: number, note: string) => void;
  onWithdraw: () => void;
  /** Takes the customer's counter: the job is booked at that price. */
  onAccept: () => void;
}) {
  const t = useT();
  const [revising, setRevising] = useState(false);
  // Accepting books the worker for the job, so it asks once first.
  const [confirming, setConfirming] = useState(false);
  const [amount, setAmount] = useState(bid.current_amount);
  const [note, setNote] = useState("");

  const yourMove = bid.awaiting === "worker";
  const input =
    "min-h-[52px] w-full rounded-2xl border border-line bg-surface2 px-4 font-sans text-[15px] font-semibold text-ink outline-none focus:border-brand focus:bg-surface";

  return (
    <Panel
      title={
        yourMove
          ? t(["The customer countered", "Mteja ametoa bei yake"] as const)
          : t(["Your bid is in", "Bei yako imewekwa"] as const)
      }
    >
      <p className="font-sans text-[13.5px] font-medium leading-[1.55] text-ink2">
        {yourMove
          ? t([
              "Take their price, come back with another, or walk away.",
              "Kubali bei yao, toa nyingine, au jitoe.",
            ] as const)
          : t([
              "You will be told as soon as the customer answers.",
              "Utaambiwa mara mteja atakapojibu.",
            ] as const)}
      </p>

      <div className="mt-4 flex items-end justify-between gap-4">
        <div>
          <p className="font-sans text-[11.5px] font-bold uppercase tracking-[0.07em] text-ink3">
            {t(["On the table", "Bei iliyopo"] as const)}
          </p>
          <p className="mt-1 font-display text-[30px] font-bold leading-none text-brand">
            {tsh(bid.current_amount)}
          </p>
        </div>
        {bid.current_amount !== bid.amount && (
          <div className="text-right">
            <p className="font-sans text-[11.5px] font-bold uppercase tracking-[0.07em] text-ink3">
              {t(["You asked", "Uliomba"] as const)}
            </p>
            <p className="mt-1 font-sans text-[16px] font-bold text-ink2">
              {tsh(bid.amount)}
            </p>
          </div>
        )}
      </div>

      {bid.messages.length > 1 && (
        <ol className="mt-5 flex flex-col gap-2">
          {bid.messages.map((m, i) => {
            const mine = m.author_role === "worker";
            return (
              <li
                key={i}
                className={`max-w-[85%] rounded-2xl px-4 py-3 ${
                  mine ? "self-end bg-brand-soft" : "self-start bg-surface2"
                }`}
              >
                <p
                  className={`font-sans text-[13px] font-extrabold ${
                    mine ? "text-brand" : "text-ink"
                  }`}
                >
                  {tsh(m.amount)}
                </p>
                {m.note && (
                  <p className="mt-1 font-sans text-[13px] font-medium leading-[1.55] text-ink2">
                    {m.note}
                  </p>
                )}
              </li>
            );
          })}
        </ol>
      )}

      {revising ? (
        <div className="mt-5 rounded-2xl border border-line bg-surface2 p-4">
          <label className="block">
            <span className="mb-2 block font-sans text-[13px] font-bold">
              {t(["Your price (TSh)", "Bei yako (TSh)"] as const)}
            </span>
            <input
              type="number"
              value={amount}
              onChange={(e) => setAmount(Number(e.target.value))}
              className={input}
            />
          </label>
          <input
            value={note}
            onChange={(e) => setNote(e.target.value)}
            placeholder={t([
              "Why? e.g. it needs two of us",
              "Kwa nini? mfano tunahitaji wawili",
            ] as const)}
            className={`mt-3 ${input}`}
          />
          <p className="mt-3 font-sans text-[11.5px] font-semibold text-ink3">
            {t([
              `${6 - bid.rounds} rounds left before it has to be settled.`,
              `Zamu ${6 - bid.rounds} zimebaki kabla ya kuamua.`,
            ] as const)}
          </p>
          <div className="mt-3 flex gap-2">
            <button
              onClick={() => setRevising(false)}
              className="min-h-[44px] flex-1 rounded-full border border-line font-sans text-[13.5px] font-bold text-ink2"
            >
              {t(C.back)}
            </button>
            <button
              onClick={() => {
                onRevise(amount, note);
                setRevising(false);
                setNote("");
              }}
              disabled={busy || amount <= 0}
              className="min-h-[44px] flex-[2] rounded-full bg-brand font-sans text-[13.5px] font-bold text-brand-ink"
            >
              {t(["Send price", "Tuma bei"] as const)}
            </button>
          </div>
        </div>
      ) : (
        yourMove &&
        (confirming ? (
          <div className="mt-5 rounded-2xl border border-brand/40 bg-brand-soft p-4" role="alertdialog" aria-live="polite">
            <p className="font-sans text-[15px] font-bold text-ink">
              {t([
                `Take this job for ${tsh(bid.current_amount)}?`,
                `Chukua kazi hii kwa ${tsh(bid.current_amount)}?`,
              ] as const)}
            </p>
            <p className="mt-1 font-sans text-[13px] font-medium leading-[1.5] text-ink2">
              {t([
                "You are booked as soon as you accept. The customer is told right away.",
                "Unapangiwa kazi mara unapokubali. Mteja ataarifiwa papo hapo.",
              ] as const)}
            </p>
            <div className="mt-3 flex gap-2">
              <button
                onClick={() => setConfirming(false)}
                className="min-h-[44px] flex-1 rounded-full border border-line bg-surface font-sans text-[13.5px] font-bold text-ink2"
              >
                {t(["Not yet", "Bado"] as const)}
              </button>
              <button
                onClick={() => {
                  setConfirming(false);
                  onAccept();
                }}
                disabled={busy}
                className="min-h-[44px] flex-[2] rounded-full bg-brand font-sans text-[13.5px] font-bold text-brand-ink hover:bg-brand-deep"
              >
                {t(["Yes, accept", "Ndiyo, kubali"] as const)}
              </button>
            </div>
          </div>
        ) : (
          <div className="mt-5 flex flex-col gap-2">
            {/* Taking the customer's number is the usual answer, so it leads. */}
            <button
              onClick={() => setConfirming(true)}
              disabled={busy}
              className="min-h-[52px] w-full rounded-full bg-brand font-sans text-[15px] font-bold text-brand-ink hover:bg-brand-deep disabled:bg-surface3 disabled:text-ink3"
            >
              {t([`Accept ${tsh(bid.current_amount)}`, `Kubali ${tsh(bid.current_amount)}`] as const)}
            </button>
            <div className="flex gap-2">
              <button
                onClick={() => {
                  setAmount(bid.current_amount);
                  setRevising(true);
                }}
                disabled={busy || bid.rounds >= 6}
                className="min-h-[48px] flex-1 rounded-full border border-line bg-surface font-sans text-[14px] font-bold text-ink hover:border-brand disabled:text-ink3"
              >
                {t(["Counter", "Toa bei nyingine"] as const)}
              </button>
              <button
                onClick={onWithdraw}
                disabled={busy}
                className="min-h-[48px] flex-1 rounded-full font-sans text-[13.5px] font-bold text-danger"
              >
                {t(["Withdraw", "Jitoe"] as const)}
              </button>
            </div>
          </div>
        ))
      )}
    </Panel>
  );
}

function WorkerBidView({
  job,
  busy,
  onBid,
}: {
  job: Job;
  busy: boolean;
  onBid: (body: { amount: number; estimated_duration: string; message: string }) => void;
}) {
  const t = useT();
  const [amount, setAmount] = useState(job.budget_min);
  const [duration, setDuration] = useState(job.estimated_duration);
  const [message, setMessage] = useState("");

  const input =
    "min-h-[52px] w-full rounded-2xl border border-line bg-surface2 px-4 font-sans text-[15px] font-semibold text-ink outline-none focus:border-brand focus:bg-surface";

  return (
    <Panel title={t(["Place your bid", "Weka bei yako"] as const)}>
      <div className="grid gap-4 sm:grid-cols-2">
        <label className="block">
          <span className="mb-2 block font-sans text-[13px] font-bold">
            {t(["Your price (TSh)", "Bei yako (TSh)"] as const)}
          </span>
          <input
            type="number"
            value={amount}
            onChange={(e) => setAmount(Number(e.target.value))}
            className={input}
          />
        </label>
        <label className="block">
          <span className="mb-2 block font-sans text-[13px] font-bold">
            {t(C.duration)}
          </span>
          <input
            value={duration}
            onChange={(e) => setDuration(e.target.value)}
            className={input}
          />
        </label>
      </div>
      <textarea
        rows={3}
        value={message}
        onChange={(e) => setMessage(e.target.value)}
        placeholder={t([
          "Tell the customer how you will do it.",
          "Mwambie mteja utafanyaje.",
        ] as const)}
        className="mt-4 w-full resize-none rounded-2xl border border-line bg-surface2 p-4 font-sans text-[15px] font-medium leading-[1.6] outline-none focus:border-brand focus:bg-surface"
      />
      <button
        onClick={() => onBid({ amount, estimated_duration: duration, message })}
        disabled={busy || !message.trim()}
        className="mt-4 flex min-h-[52px] w-full items-center justify-center rounded-full bg-brand font-sans text-[15px] font-bold text-brand-ink disabled:bg-surface3 disabled:text-ink3"
      >
        {t(["Submit bid", "Tuma bei"] as const)}
      </button>
    </Panel>
  );
}

// --------------------------------------------------------------------------- tracking

function TrackView({
  job,
  theme,
  isWorker,
  busy,
  onAdvance,
}: {
  job: Job;
  theme: "light" | "dark";
  isWorker: boolean;
  busy: boolean;
  onAdvance: (status: string) => void;
}) {
  const t = useT();
  const worker = job.worker!;
  const next = NEXT_WORKER_ACTION[job.status];
  const currentIndex = TRACKED.indexOf(job.status);

  return (
    <>
      <div className="overflow-hidden rounded-3xl border border-line">
        <KaziMap
          theme={theme}
          home={{ lat: job.address.lat, lng: job.address.lng }}
          route={[
            [worker.lat, worker.lng],
            [job.address.lat, job.address.lng],
          ]}
          height={300}
        />
      </div>

      <Panel>
        <div className="flex items-center gap-4">
          <Avatar
            initials={worker.initials}
            src={worker.avatar_url ? mediaSrc(worker.avatar_url) : null}
            tone
            size={56}
            radius={20}
            font={19}
          />
          <div className="min-w-0 flex-1">
            <p className="font-sans text-[17px] font-bold">{worker.name}</p>
            <p className="mt-[3px] font-sans text-[13px] font-semibold text-ink2">
              {worker.headline} · ★ {worker.rating.toFixed(2)}
              {job.agreed_price !== null && ` · ${tsh(job.agreed_price)}`}
            </p>
          </div>
        </div>

        <div className="mt-5 flex gap-3">
          <button className="flex min-h-[50px] flex-1 items-center justify-center gap-2 rounded-full bg-brand font-sans text-[14px] font-bold text-brand-ink">
            <Icon d={PHONE_CALL} size={17} width={2.2} />
            {t(C.call)}
          </button>
          <button className="flex min-h-[50px] flex-1 items-center justify-center gap-2 rounded-full border border-line bg-surface2 font-sans text-[14px] font-bold text-ink">
            <Icon d={CHAT_BUBBLE} size={17} width={2.2} />
            {t(C.chat)}
          </button>
        </div>

        <ol className="mt-6 rounded-2xl bg-surface2 p-5">
          {TRACKED.map((status, i) => {
            const done = i < currentIndex;
            const current = i === currentIndex;
            return (
              <li key={status} className="flex gap-4">
                <div className="flex flex-none flex-col items-center">
                  <span
                    className={`h-3 w-3 rounded-full ${
                      i <= currentIndex ? "bg-brand" : "bg-line"
                    } ${current ? "shadow-[0_0_0_4px_var(--brandSoft)]" : ""}`}
                  />
                  {i < TRACKED.length - 1 && (
                    <span
                      className={`min-h-[22px] w-[2px] flex-1 ${
                        done ? "bg-brand" : "bg-line"
                      }`}
                    />
                  )}
                </div>
                <p
                  className={`flex-1 pb-4 font-sans text-[14px] ${
                    current ? "font-bold" : "font-semibold"
                  } ${i <= currentIndex ? "text-ink" : "text-ink3"}`}
                >
                  {t(STATUS_LABEL[status])}
                </p>
              </li>
            );
          })}
        </ol>

        {isWorker && next && (
          <button
            onClick={() => onAdvance(next.next)}
            disabled={busy}
            className="mt-5 flex min-h-[54px] w-full items-center justify-center rounded-full bg-ink font-sans text-[15px] font-bold text-bg"
          >
            {t(next.label)}
          </button>
        )}
      </Panel>
    </>
  );
}

// --------------------------------------------------------------------------- payment

function PayView({
  job,
  busy,
  onPaid,
}: {
  job: Job;
  busy: boolean;
  onPaid: () => void;
}) {
  const t = useT();
  const [quote, setQuote] = useState<PaymentQuote | null>(null);
  const [methods, setMethods] = useState<PaymentMethod[]>([]);
  const [selected, setSelected] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [paying, setPaying] = useState(false);

  useEffect(() => {
    void (async () => {
      const [q, m] = await Promise.all([
        api.quote(job.id).catch(() => null),
        api.paymentMethods().catch(() => []),
      ]);
      setQuote(q);
      setMethods(m);
      const preferred = m.find((x) => x.is_default) ?? m[0];
      if (preferred) setSelected(preferred.id);
    })();
  }, [job.id]);

  const amount = job.agreed_price ?? job.budget_max;
  const fee = quote?.platform_fee ?? platformFee(amount);
  const total = quote?.total ?? amount + fee;

  async function pay() {
    setPaying(true);
    setError(null);
    try {
      const payment = await api.pay(job.id, selected);
      if (payment.status === "failed") {
        setError(payment.failure_reason ?? "Payment declined");
        return;
      }
      onPaid();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : "Payment failed");
    } finally {
      setPaying(false);
    }
  }

  return (
    <Panel title={t(C.payTitle)}>
      <div className="rounded-2xl bg-surface2 p-5">
        <div className="flex items-center justify-between">
          <span className="font-sans text-[13.5px] font-semibold text-ink2">
            {t(C.jobPrice)}
          </span>
          <span className="font-sans text-[14px] font-bold">{tsh(amount)}</span>
        </div>
        <div className="mt-3 flex items-center justify-between">
          <span className="font-sans text-[13.5px] font-semibold text-ink2">
            {t(C.platformFee)}
          </span>
          <span className="font-sans text-[14px] font-bold">{tsh(fee)}</span>
        </div>
        <div className="mt-4 flex items-baseline justify-between border-t border-line pt-4">
          <span className="font-sans text-[15px] font-bold">{t(C.totalLabel)}</span>
          <span className="font-display text-[30px] font-extrabold leading-none tracking-[-0.03em] text-brand">
            {tsh(total)}
          </span>
        </div>
      </div>

      <h3 className="mb-3 mt-6 font-sans text-[14px] font-bold">
        {t(C.paymentMethod)}
      </h3>
      {methods.length === 0 ? (
        <Banner tone="danger">
          {t([
            "Add a payment method in your account first.",
            "Ongeza njia ya malipo kwenye akaunti yako.",
          ] as const)}
        </Banner>
      ) : (
        <div className="flex flex-col gap-2">
          {methods.map((m) => (
            <button
              key={m.id}
              onClick={() => setSelected(m.id)}
              className={`flex w-full items-center justify-between gap-3 rounded-2xl border p-4 transition-colors ${
                selected === m.id
                  ? "border-brand bg-brand-soft"
                  : "border-line bg-surface hover:border-ink3"
              }`}
            >
              <span className="text-left">
                <span className="block font-sans text-[14.5px] font-bold text-ink">
                  {m.label}
                </span>
                <span className="mt-[2px] block font-sans text-[12px] font-semibold text-ink3">
                  {m.masked_ref}
                </span>
              </span>
              <Radio on={selected === m.id} />
            </button>
          ))}
        </div>
      )}

      {error && <Banner tone="danger">{error}</Banner>}

      <button
        onClick={pay}
        disabled={busy || paying || !selected}
        className="mt-5 flex min-h-[54px] w-full items-center justify-center gap-2 rounded-full bg-brand font-sans text-[15px] font-bold text-brand-ink disabled:bg-surface3 disabled:text-ink3"
      >
        <Icon d={RECEIPT} size={18} width={2.2} />
        {paying
          ? t(["Processing…", "Inachakata…"] as const)
          : t([`Pay ${tsh(total)}`, `Lipa ${tsh(total)}`] as const)}
      </button>
      <p className="mt-3 text-center font-sans text-[12px] font-medium leading-[1.5] text-ink3">
        {t(C.escrowNote)}
      </p>
    </Panel>
  );
}

// --------------------------------------------------------------------------- review

const DIMENSIONS = [
  { key: "quality", label: ["Quality of work", "Ubora wa kazi"] as const },
  { key: "professionalism", label: ["Professionalism", "Uadilifu"] as const },
  { key: "punctuality", label: ["Punctuality", "Kuwa kwa wakati"] as const },
  { key: "communication", label: ["Communication", "Mawasiliano"] as const },
  { key: "value", label: ["Value for money", "Thamani ya pesa"] as const },
];

function RateView({ job, isCustomer }: { job: Job; isCustomer: boolean }) {
  const t = useT();
  const [rating, setRating] = useState(0);
  const [dims, setDims] = useState<Record<string, number>>({});
  const [comment, setComment] = useState("");
  const [done, setDone] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  if (done) return <Banner tone="success">{t(C.reviewPublished)}</Banner>;

  async function submit() {
    setBusy(true);
    setError(null);
    try {
      await api.review(job.id, { rating, ...dims, comment: comment || null });
      setDone(true);
    } catch (err) {
      setError(err instanceof ApiError ? err.message : "Could not submit the review");
    } finally {
      setBusy(false);
    }
  }

  const subject = isCustomer ? job.worker?.name : job.customer_name;

  return (
    <Panel>
      <h2 className="font-display text-[20px] font-bold tracking-[-0.02em]">
        {t([
          `How did ${subject?.split(" ")[0]} do?`,
          `${subject?.split(" ")[0]} alifanyaje?`,
        ] as const)}
      </h2>

      <div className="mt-4 flex gap-1">
        {[1, 2, 3, 4, 5].map((n) => (
          <button
            key={n}
            onClick={() => setRating(n)}
            aria-label={`${n} star${n > 1 ? "s" : ""}`}
            className="grid h-12 w-12 place-items-center"
          >
            <Star size={36} fill={n <= rating ? "var(--accent)" : "var(--line)"} />
          </button>
        ))}
      </div>
      <p className="mb-5 min-h-[22px] font-sans text-[14px] font-bold text-brand">
        {t(RATING_WORDS[rating] ?? RATING_WORDS[0])}
      </p>

      <div className="rounded-2xl bg-surface2 p-5">
        {DIMENSIONS.map((d) => (
          <div key={d.key} className="flex items-center justify-between gap-3 py-2">
            <span className="font-sans text-[13.5px] font-semibold text-ink">
              {t(d.label)}
            </span>
            <span className="flex gap-1">
              {[1, 2, 3, 4, 5].map((n) => (
                <button
                  key={n}
                  onClick={() => setDims((p) => ({ ...p, [d.key]: n }))}
                  aria-label={`${t(d.label)}: ${n}`}
                  className="grid h-8 w-8 place-items-center"
                >
                  <Star
                    size={18}
                    fill={n <= (dims[d.key] ?? 0) ? "var(--accent)" : "var(--line)"}
                  />
                </button>
              ))}
            </span>
          </div>
        ))}
      </div>

      <textarea
        rows={3}
        value={comment}
        onChange={(e) => setComment(e.target.value)}
        placeholder={t(C.commentPlaceholder)}
        className="mt-4 w-full resize-none rounded-2xl border border-line bg-surface2 p-4 font-sans text-[14px] font-medium leading-[1.6] outline-none focus:border-brand focus:bg-surface"
      />

      {error && <Banner tone="danger">{error}</Banner>}

      <button
        onClick={submit}
        disabled={busy || !rating}
        className="mt-4 flex min-h-[54px] w-full items-center justify-center rounded-full bg-brand font-sans text-[15px] font-bold text-brand-ink disabled:bg-surface3 disabled:text-ink3"
      >
        {t(C.submitRating)}
      </button>
    </Panel>
  );
}

/**
 * The photos the customer posted with the job.
 *
 * Shown to everyone who can see the job, which includes a worker deciding
 * whether to bid — being able to look at the leak before quoting for it is
 * most of the point of attaching one. Each opens full size in a new tab,
 * because a thumbnail is not enough to judge a job by.
 */
function JobPhotos({ photos }: { photos: Media[] }) {
  const t = useT();
  return (
    <figure className="mt-3">
      <figcaption className="mb-2 font-sans text-[11px] font-extrabold uppercase tracking-[0.07em] text-ink3">
        {t(["Photos", "Picha"] as const)}
      </figcaption>
      <div className="kz-scroll flex gap-2 overflow-x-auto pb-1">
        {photos.map((photo) => (
          <a
            key={photo.id}
            href={mediaSrc(photo.url)}
            target="_blank"
            rel="noreferrer"
            className="h-[100px] w-[100px] flex-none overflow-hidden rounded-2xl border border-line bg-surface2"
          >
            {/* eslint-disable-next-line @next/next/no-img-element -- signed and
                short-lived; the optimiser would cache it past its expiry. */}
            <img
              src={mediaSrc(photo.url)}
              alt={t(["Photo of the job", "Picha ya kazi"] as const)}
              className="h-full w-full object-cover"
            />
          </a>
        ))}
      </div>
    </figure>
  );
}
