"use client";

import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { useState } from "react";
import { api, ApiError } from "@/lib/api";
import { tsh } from "@/lib/domain";
import { useOffers, useSecondsLeft } from "@/lib/offers";
import { useSession, useT } from "@/lib/session";
import type { Offer } from "@/lib/types";
import { ARROW_RIGHT, BRIEFCASE, CALENDAR, CAMERA, CHECK, CLOCK, CLOSE, Icon, PIN } from "./Icon";
import { Avatar } from "./ui";

/** KAZI keeps this share of the job price; the rest is the worker's. */
const FEE_RATE = 0.08;

const DECLINE_REASONS = [
  ["Too far for me", "Ni mbali sana"],
  ["I'm busy right now", "Nina kazi nyingine sasa"],
  ["The price is too low", "Bei ni ndogo"],
  ["Not work I do", "Si kazi ninayofanya"],
] as const;

const initialsOf = (name: string) =>
  name
    .split(" ")
    .filter(Boolean)
    .slice(0, 2)
    .map((p) => p[0]?.toUpperCase())
    .join("") || "?";

function clock(seconds: number): string {
  if (seconds < 60) return `${seconds}s`;
  const m = Math.floor(seconds / 60);
  const s = seconds % 60;
  return `${m}:${String(s).padStart(2, "0")}`;
}

function when(offer: Offer, lang: "en" | "sw"): string {
  if (!offer.direct || !offer.scheduled_for) return lang === "sw" ? "Sasa hivi" : "As soon as possible";
  const d = new Date(offer.scheduled_for);
  const today = new Date();
  const tomorrow = new Date(today.getTime() + 86_400_000);
  const time = d.toLocaleTimeString(lang === "sw" ? "sw-TZ" : "en-GB", { hour: "2-digit", minute: "2-digit" });
  if (d.toDateString() === today.toDateString()) return `${lang === "sw" ? "Leo" : "Today"} ${time}`;
  if (d.toDateString() === tomorrow.toDateString()) return `${lang === "sw" ? "Kesho" : "Tomorrow"} ${time}`;
  return d.toLocaleDateString(lang === "sw" ? "sw-TZ" : "en-GB", { weekday: "short", day: "numeric", month: "short" }) + ` ${time}`;
}

function Fact({ d, children }: { d: string; children: React.ReactNode }) {
  return (
    <span className="inline-flex items-center gap-[6px] rounded-full border border-line bg-surface2 px-3 py-[6px] font-sans text-[12.5px] font-semibold text-ink2">
      <Icon d={d} size={13} width={2.2} className="flex-none text-ink3" />
      {children}
    </span>
  );
}

/**
 * One request, with everything a worker needs to say yes or no: who is asking,
 * what the job is, where and when, and what they take home.
 */
export function RequestCard({ offer, onAnswered }: { offer: Offer; onAnswered?: () => void }) {
  const t = useT();
  const router = useRouter();
  const { lang } = useSession();
  const { refresh, fetchedAt } = useOffers();
  const left = useSecondsLeft(offer, fetchedAt);
  const [busy, setBusy] = useState<"accept" | "decline" | null>(null);
  const [declining, setDeclining] = useState(false);
  const [reason, setReason] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);

  const span = offer.window_seconds || 45;
  const share = Math.min(100, (left / span) * 100);
  const urgent = share < 20;
  const earn = Math.round(offer.quoted_price * (1 - FEE_RATE));
  const first = offer.customer_name.split(" ")[0] || t(["A customer", "Mteja"] as const);
  const expired = left <= 0;

  async function accept() {
    setBusy("accept");
    setError(null);
    try {
      const job = await api.acceptOffer(offer.job_id);
      await refresh();
      onAnswered?.();
      router.push(`/jobs/${job.id}`);
    } catch (err) {
      setError(err instanceof ApiError ? err.message : t(["Could not accept", "Imeshindikana kukubali"] as const));
      await refresh();
      setBusy(null);
    }
  }

  async function decline() {
    setBusy("decline");
    setError(null);
    try {
      await api.declineOffer(offer.job_id, reason ?? undefined);
      await refresh();
      onAnswered?.();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : t(["Could not decline", "Imeshindikana kukataa"] as const));
      await refresh();
    } finally {
      setBusy(null);
    }
  }

  return (
    <article
      data-testid="job-request"
      className={`kz-rise overflow-hidden rounded-3xl border bg-surface shadow-[var(--shadowLg)] ${
        offer.direct ? "border-brand/50" : "border-accent/50"
      }`}
    >
      {/* Who is asking, and how long is left */}
      <header className={`flex items-center gap-3 px-5 py-3 sm:px-6 ${offer.direct ? "bg-brand-soft" : "bg-accent-soft"}`}>
        <span className="relative flex h-[10px] w-[10px] flex-none">
          <span className={`kz-ping absolute inline-flex h-full w-full rounded-full ${offer.direct ? "bg-brand" : "bg-accent"}`} />
          <span className={`relative inline-flex h-[10px] w-[10px] rounded-full ${offer.direct ? "bg-brand" : "bg-accent"}`} />
        </span>
        <p className={`min-w-0 flex-1 truncate font-sans text-[13.5px] font-bold ${offer.direct ? "text-brand" : "text-accent-ink"}`}>
          {offer.direct
            ? t([`Hire request · ${first} chose you`, `Ombi la kuajiriwa · ${first} amekuchagua`] as const)
            : t(["Job nearby · first to accept gets it", "Kazi karibu · wa kwanza kukubali anaipata"] as const)}
        </p>
        <span
          className={`flex-none rounded-full px-[10px] py-[3px] font-sans text-[12.5px] font-extrabold tabular-nums ${
            urgent ? "bg-danger text-on-danger" : "bg-surface text-ink"
          }`}
          aria-label={t(["Time left to answer", "Muda uliobaki kujibu"] as const)}
        >
          {clock(left)}
        </span>
      </header>
      <div className="h-[3px] bg-surface2">
        <div
          className={`h-full transition-[width] duration-1000 ease-linear ${urgent ? "bg-danger" : offer.direct ? "bg-brand" : "bg-accent"}`}
          style={{ width: `${share}%` }}
        />
      </div>

      <div className="p-5 sm:p-6">
        <div className="flex flex-col gap-5 sm:flex-row sm:items-start sm:justify-between">
          <div className="min-w-0 flex-1">
            <p className="font-sans text-[12px] font-bold uppercase tracking-[0.08em] text-ink3">{offer.service_name}</p>
            <h3 className="mt-1 font-display text-[22px] font-extrabold leading-tight tracking-[-0.02em] text-ink">
              {offer.task || t(["New job", "Kazi mpya"] as const)}
            </h3>
            {offer.description && offer.description !== offer.task && (
              <p className="mt-2 line-clamp-2 font-sans text-[14.5px] font-medium leading-[1.55] text-ink2">{offer.description}</p>
            )}
          </div>
          <div className="flex-none rounded-2xl border border-line bg-surface2 px-4 py-3 sm:min-w-[170px] sm:text-right">
            <p className="font-sans text-[12px] font-semibold text-ink3">{t(["You earn", "Utapata"] as const)}</p>
            <p className="font-display text-[26px] font-extrabold leading-none tracking-[-0.03em] text-brand tabular-nums">{tsh(earn)}</p>
            <p className="mt-[6px] font-sans text-[11.5px] font-semibold text-ink3">
              {t([`Job price ${tsh(offer.quoted_price)} · 8% KAZI fee`, `Bei ${tsh(offer.quoted_price)} · ada 8%`] as const)}
            </p>
          </div>
        </div>

        <div className="mt-4 flex flex-wrap gap-2">
          {offer.area && <Fact d={PIN}>{offer.area}</Fact>}
          <Fact d={ARROW_RIGHT}>
            {offer.distance_km} km · {offer.eta_minutes} {t(["min away", "dk mbali"] as const)}
          </Fact>
          <Fact d={CALENDAR}>{when(offer, lang)}</Fact>
          {offer.estimated_duration && <Fact d={CLOCK}>{offer.estimated_duration}</Fact>}
          {offer.photo_count > 0 && (
            <Fact d={CAMERA}>
              {offer.photo_count} {t(offer.photo_count === 1 ? (["photo", "picha"] as const) : (["photos", "picha"] as const))}
            </Fact>
          )}
        </div>

        {/* The customer */}
        <div className="mt-5 flex items-center gap-3 border-t border-line pt-4">
          <Avatar initials={initialsOf(offer.customer_name)} size={38} radius={12} font={13} tone />
          <div className="min-w-0 flex-1">
            <p className="truncate font-sans text-[14px] font-bold text-ink">{offer.customer_name}</p>
            <p className="font-sans text-[12.5px] font-medium text-ink3">
              {offer.customer_jobs > 0
                ? t([
                    `${offer.customer_jobs} job${offer.customer_jobs === 1 ? "" : "s"} done on KAZI`,
                    `Kazi ${offer.customer_jobs} zimekamilika KAZI`,
                  ] as const)
                : t(["New customer · verified by KAZI", "Mteja mpya · amethibitishwa na KAZI"] as const)}
            </p>
          </div>
          <span className="hidden items-center gap-1 rounded-full bg-success-soft px-[10px] py-1 font-sans text-[11.5px] font-bold text-success sm:inline-flex">
            <Icon d={CHECK} size={12} width={2.8} />
            {t(["Payment protected", "Malipo yamelindwa"] as const)}
          </span>
        </div>

        {error && (
          <p className="mt-4 rounded-xl border border-danger bg-danger-soft p-3 font-sans text-[13px] font-semibold text-danger">{error}</p>
        )}

        {declining ? (
          <div className="mt-5 rounded-2xl border border-line bg-surface2 p-4">
            <p className="font-sans text-[13.5px] font-bold text-ink">
              {t([`Tell ${first} why (optional)`, `Mweleze ${first} sababu (si lazima)`] as const)}
            </p>
            <div className="mt-3 flex flex-wrap gap-2">
              {DECLINE_REASONS.map((r) => {
                const label = t(r);
                const on = reason === r[0];
                return (
                  <button
                    key={r[0]}
                    type="button"
                    onClick={() => setReason(on ? null : r[0])}
                    aria-pressed={on}
                    className={`rounded-full border px-3 py-[7px] font-sans text-[13px] font-semibold transition-colors ${
                      on ? "border-ink bg-ink text-bg" : "border-line bg-surface text-ink2 hover:text-ink"
                    }`}
                  >
                    {label}
                  </button>
                );
              })}
            </div>
            <div className="mt-4 flex gap-2">
              <button type="button" data-testid="request-back" onClick={() => setDeclining(false)} className="kz-btn kz-btn-quiet flex-1">
                {t(["Back", "Rudi"] as const)}
              </button>
              <button
                type="button"
                onClick={() => void decline()}
                disabled={busy !== null}
                className="kz-btn kz-btn-secondary flex-1 !text-danger"
              >
                {busy === "decline" ? t(["Declining…", "Inakataa…"] as const) : t(["Decline request", "Kataa ombi"] as const)}
              </button>
            </div>
          </div>
        ) : (
          <div className="mt-5 flex gap-3">
            <button
              type="button"
              data-testid="request-decline"
              onClick={() => setDeclining(true)}
              disabled={busy !== null || expired}
              className="kz-btn kz-btn-secondary kz-btn-lg flex-1"
            >
              {t(["Decline", "Kataa"] as const)}
            </button>
            <button
              type="button"
              data-testid="request-accept"
              onClick={() => void accept()}
              disabled={busy !== null || expired}
              className="kz-btn kz-btn-primary kz-btn-lg flex-[2]"
            >
              {expired
                ? t(["Request expired", "Ombi limeisha muda"] as const)
                : busy === "accept"
                  ? t(["Accepting…", "Inakubali…"] as const)
                  : t(["Accept job", "Kubali kazi"] as const)}
              {!expired && busy !== "accept" && <Icon d={ARROW_RIGHT} size={17} width={2.4} />}
            </button>
          </div>
        )}
      </div>
    </article>
  );
}

/**
 * Follows the worker around the site: a new request should not depend on them
 * happening to be on the work dashboard.
 */
export function RequestAlert() {
  const t = useT();
  const pathname = usePathname();
  const { offers, fetchedAt } = useOffers();
  const [dismissed, setDismissed] = useState<string[]>([]);

  const offer = offers.find((o) => !dismissed.includes(o.id));
  if (!offer || pathname === "/work" || pathname === `/jobs/${offer.job_id}`) return null;
  return <AlertCard key={offer.id} offer={offer} more={offers.length - 1} fetchedAt={fetchedAt} t={t} onClose={() => setDismissed((d) => [...d, offer.id])} />;
}

function AlertCard({
  offer,
  more,
  fetchedAt,
  t,
  onClose,
}: {
  offer: Offer;
  more: number;
  fetchedAt: number;
  t: ReturnType<typeof useT>;
  onClose: () => void;
}) {
  const left = useSecondsLeft(offer, fetchedAt);
  const first = offer.customer_name.split(" ")[0] || t(["A customer", "Mteja"] as const);
  return (
    <div
      role="alert"
      data-testid="request-alert"
      className="kz-rise fixed inset-x-4 bottom-24 z-[1200] mx-auto max-w-[420px] rounded-2xl border border-brand/40 bg-surface p-4 shadow-[var(--shadowLg)] md:inset-x-auto md:bottom-6 md:right-6"
    >
      <div className="flex items-start gap-3">
        <span className="relative grid h-11 w-11 flex-none place-items-center rounded-xl bg-brand text-brand-ink">
          <Icon d={BRIEFCASE} size={20} width={2.2} />
          <span className="absolute -right-1 -top-1 h-3 w-3 rounded-full border-2 border-surface bg-danger" />
        </span>
        <div className="min-w-0 flex-1">
          <p className="font-sans text-[14.5px] font-bold text-ink">
            {offer.direct ? t(["New hire request", "Ombi jipya la kazi"] as const) : t(["New job nearby", "Kazi mpya karibu"] as const)}
          </p>
          <p className="mt-[2px] font-sans text-[13px] font-medium leading-[1.45] text-ink2">
            {offer.direct
              ? t([`${first} wants you for ${offer.task}`, `${first} anakuhitaji kwa ${offer.task}`] as const)
              : offer.task}{" "}
            · <span className="font-bold text-ink">{tsh(offer.quoted_price)}</span>
          </p>
          <p className="mt-1 font-sans text-[12px] font-semibold text-ink3 tabular-nums">
            {offer.distance_km} km · {t(["answer within", "jibu ndani ya"] as const)} {clock(left)}
            {more > 0 && ` · +${more} ${t(["more", "zaidi"] as const)}`}
          </p>
        </div>
        <button onClick={onClose} aria-label={t(["Dismiss", "Funga"] as const)} className="grid h-8 w-8 flex-none place-items-center rounded-full text-ink3 hover:bg-surface2 hover:text-ink">
          <Icon d={CLOSE} size={15} width={2.2} />
        </button>
      </div>
      <Link href="/work#requests" className="kz-btn kz-btn-primary mt-3 w-full">
        {t(["View request", "Angalia ombi"] as const)}
        <Icon d={ARROW_RIGHT} size={16} width={2.4} />
      </Link>
    </div>
  );
}
