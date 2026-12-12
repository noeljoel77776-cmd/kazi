"use client";

import Link from "next/link";
import {
  BADGE_CHECK,
  BRIEFCASE,
  CASH,
  Icon,
  PIN,
  Star,
  STAR_OUTLINE,
  VerifiedBadge,
} from "./Icon";
import { tsh } from "@/lib/domain";
import { VERIFICATION_LABEL } from "@/lib/labels";
import { mediaSrc } from "@/lib/api";
import { useSession, useT } from "@/lib/session";
import type { Worker } from "@/lib/types";

/**
 * Worker card.
 *
 * Header band with the person, a divider, their headline in prose, then a 2×2
 * grid of the facts a customer actually decides on — availability, experience,
 * distance and price — and one full-width action.
 *
 * `featured` is the top-ranked match: it gets the tinted header and the solid
 * button, so the recommendation reads at a glance.
 */
export function WorkerCard({
  worker,
  featured = false,
  action,
  onAction,
  href,
}: {
  worker: Worker;
  featured?: boolean;
  action?: string;
  onAction?: () => void;
  href?: string;
}) {
  const t = useT();
  const { isWorker } = useSession();

  const available = worker.availability === "available";
  const availability = available
    ? t(["Available now", "Yupo sasa"] as const)
    : worker.availability === "busy"
      ? t(["On a job", "Ana kazi"] as const)
      : t(["Offline", "Hayupo"] as const);

  // A worker browsing can look at profiles but not hire: worker accounts
  // take jobs, they do not post them.
  const canHire = !isWorker;
  const label =
    action ??
    (canHire && worker.quoted_price !== null
      ? t(["Request this worker", "Mwombe mfanyakazi huyu"] as const)
      : t(["View profile", "Angalia wasifu"] as const));
  // With a service in play we know what they'd be hired for, so go straight
  // to the request; otherwise show the profile.
  const target =
    href ??
    (canHire && worker.quoted_price !== null && worker.skills[0]
      ? `/jobs/new?service=${worker.skills[0].slug}&worker=${worker.id}`
      : `/workers/${worker.id}`);

  const isNew = worker.rating_count === 0 || worker.rating === 0;
  const price =
    worker.quoted_price !== null
      ? tsh(worker.quoted_price)
      : worker.price_items[0]
        ? tsh(worker.price_items[0].amount)
        : null;

  const buttonClass = `kz-btn kz-btn-sm min-h-[40px] px-4 ${
    featured ? "kz-btn-primary" : "kz-btn-secondary"
  }`;

  return (
    <article
      className={`kz-lift relative flex flex-col rounded-[22px] border bg-surface p-5 ${
        featured ? "border-brand/50 shadow-[var(--shadow)]" : "border-line"
      }`}
    >
      {featured && (
        <span className="absolute -top-[11px] left-5 rounded-full bg-brand px-[10px] py-[3px] font-sans text-[10.5px] font-extrabold uppercase tracking-[0.08em] text-brand-ink shadow-[var(--shadowBrand)]">
          {t(["Best match", "Bora zaidi"] as const)}
        </span>
      )}

      <header className="flex items-start gap-[14px]">
        <span className="relative flex-none">
          <span
            className={`relative grid h-14 w-14 place-items-center overflow-hidden rounded-2xl font-display text-[17px] font-extrabold ${
              featured ? "bg-brand text-brand-ink" : "bg-brand-soft text-brand"
            }`}
          >
            {worker.initials}
            {worker.avatar_url && (
              /* eslint-disable-next-line @next/next/no-img-element -- signed and
                 short-lived; the optimiser would cache it past its expiry. An
                 expired link hides itself and leaves the initials underneath. */
              <img
                src={mediaSrc(worker.avatar_url)}
                alt=""
                onError={(e) => {
                  e.currentTarget.hidden = true;
                }}
                className="absolute inset-0 h-full w-full bg-surface2 object-cover"
              />
            )}
          </span>
          <span
            aria-hidden
            className={`absolute -bottom-[2px] -right-[2px] h-[14px] w-[14px] rounded-full ring-[3px] ring-surface ${
              available ? "bg-success" : worker.availability === "busy" ? "bg-accent" : "bg-ink3"
            }`}
          />
        </span>

        <div className="min-w-0 flex-1">
          <div className="flex items-center gap-[6px]">
            <h3 className="truncate font-sans text-[16px] font-bold tracking-[-0.01em] text-ink">
              {worker.name}
            </h3>
            {worker.verification && <VerifiedBadge size={15} />}
          </div>
          <p className="mt-[2px] truncate font-sans text-[13px] font-medium text-ink2">
            {worker.headline}
          </p>
          <div className="mt-[6px] flex items-center gap-2 font-sans text-[12.5px] font-semibold">
            {isNew ? (
              <span className="rounded-full bg-info-soft px-2 py-[2px] text-[11px] font-bold text-info">
                {t(["New on KAZI", "Mpya KAZI"] as const)}
              </span>
            ) : (
              <span className="flex items-center gap-1 text-ink">
                <Star size={12} />
                {worker.rating.toFixed(1)}
                <span className="font-medium text-ink3">({worker.rating_count})</span>
              </span>
            )}
            {worker.verification && (
              <>
                <span className="text-ink3">·</span>
                <span className="truncate text-brand">
                  {t(VERIFICATION_LABEL[worker.verification])}
                </span>
              </>
            )}
          </div>
        </div>
      </header>

      <p className="mt-4 line-clamp-2 font-sans text-[13.5px] font-medium leading-[1.55] text-ink2">
        {worker.bio ??
          t([
            `${worker.headline} across Dar es Salaam.`,
            `${worker.headline} kote Dar es Salaam.`,
          ] as const)}
      </p>

      <dl className="mb-4 mt-4 flex flex-wrap gap-2">
        <Fact
          icon={BADGE_CHECK}
          tone={available ? "success" : "muted"}
          value={availability}
        />
        {worker.distance_km !== null ? (
          <Fact
            icon={PIN}
            value={`${worker.distance_km} km${
              worker.eta_minutes !== null ? ` · ${worker.eta_minutes} min` : ""
            }`}
          />
        ) : (
          <Fact
            icon={STAR_OUTLINE}
            value={`${worker.rating_count} ${t(["reviews", "maoni"] as const)}`}
          />
        )}
        <Fact
          icon={BRIEFCASE}
          value={`${worker.completed_jobs.toLocaleString("en-US")} ${t([
            "jobs",
            "kazi",
          ] as const)}`}
        />
      </dl>

      <div className="mt-auto flex items-center justify-between gap-3 border-t border-line pt-4">
        <div className="min-w-0">
          <p className="font-sans text-[11px] font-bold uppercase tracking-[0.06em] text-ink3">
            {worker.quoted_price !== null
              ? t(["Quote", "Bei"] as const)
              : t(["From", "Kuanzia"] as const)}
          </p>
          <p className="flex items-center gap-[6px] font-display text-[18px] font-bold tracking-[-0.02em] text-ink">
            <Icon d={CASH} size={15} width={2} className="text-ink3" />
            {price ?? t(["On request", "Kwa ombi"] as const)}
          </p>
        </div>
        {onAction ? (
          <button onClick={onAction} className={buttonClass}>
            {label}
          </button>
        ) : (
          <Link href={target} className={buttonClass}>
            {label}
          </Link>
        )}
      </div>
    </article>
  );
}

function Fact({
  icon,
  value,
  tone = "default",
}: {
  icon: string;
  value: string;
  tone?: "default" | "success" | "muted";
}) {
  const color =
    tone === "success"
      ? "bg-success-soft text-success"
      : tone === "muted"
        ? "bg-surface2 text-ink3"
        : "bg-surface2 text-ink2";
  return (
    <div className={`flex min-w-0 items-center gap-[6px] rounded-full px-[10px] py-[5px] ${color}`}>
      <Icon d={icon} size={13} width={2.2} className="flex-none" />
      <dd className="truncate font-sans text-[12px] font-bold">{value}</dd>
    </div>
  );
}
