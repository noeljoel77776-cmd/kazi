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
import { useT } from "@/lib/session";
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

  const available = worker.availability === "available";
  const availability = available
    ? t(["Available now", "Yupo sasa"] as const)
    : worker.availability === "busy"
      ? t(["On a job", "Ana kazi"] as const)
      : t(["Offline", "Hayupo"] as const);

  const label =
    action ??
    (worker.quoted_price !== null
      ? t(["Request this worker", "Mwombe mfanyakazi huyu"] as const)
      : t(["View profile", "Angalia wasifu"] as const));
  // With a service in play we know what they'd be hired for, so go straight
  // to the request; otherwise show the profile.
  const target =
    href ??
    (worker.quoted_price !== null && worker.skills[0]
      ? `/jobs/new?service=${worker.skills[0].slug}&worker=${worker.id}`
      : `/workers/${worker.id}`);

  return (
    <article
      className={`flex flex-col overflow-hidden rounded-2xl border bg-surface transition-shadow hover:shadow-[var(--shadow)] ${
        featured ? "border-brand" : "border-line"
      }`}
    >
      <header
        className={`flex items-center gap-3 px-4 py-[14px] ${
          featured ? "bg-brand-soft" : "bg-surface"
        }`}
      >
        <span
          className={`grid h-11 w-11 flex-none place-items-center rounded-full font-display text-[15px] font-extrabold ${
            featured ? "bg-brand text-brand-ink" : "bg-surface2 text-ink2"
          }`}
        >
          {worker.initials}
        </span>
        <div className="min-w-0 flex-1">
          <div className="flex items-center gap-[6px]">
            <h3 className="truncate font-sans text-[15.5px] font-bold text-ink">
              {worker.name}
            </h3>
            {worker.verification && <VerifiedBadge size={15} />}
          </div>
          <p className="truncate font-sans text-[12.5px] font-medium text-ink2">
            {worker.headline}
          </p>
        </div>
        <span className="flex flex-none items-center gap-1 rounded-full bg-accent-soft px-2 py-1 font-sans text-[11.5px] font-bold text-accent-ink">
          <Star size={11} />
          {worker.rating.toFixed(2)}
        </span>
      </header>

      <div className="h-px bg-line" />

      <div className="flex flex-1 flex-col p-4">
        <p className="mb-4 font-sans text-[13.5px] font-medium leading-[1.55] text-ink2">
          {worker.bio ??
            t([
              `${worker.headline} across Dar es Salaam.`,
              `${worker.headline} kote Dar es Salaam.`,
            ] as const)}
        </p>

        <dl className="mb-4 grid grid-cols-2 gap-x-4 gap-y-3">
          <Fact
            icon={BADGE_CHECK}
            tone={available ? "success" : "muted"}
            value={availability}
          />
          <Fact
            icon={BRIEFCASE}
            value={`${worker.completed_jobs.toLocaleString("en-US")} ${t([
              "jobs",
              "kazi",
            ] as const)}`}
          />
          {/* Distance is the fact customers decide on. When it is genuinely
              unknown, show how many people have rated them instead of padding
              the slot with something that isn't an answer. */}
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
            icon={CASH}
            value={
              worker.quoted_price !== null
                ? tsh(worker.quoted_price)
                : worker.price_items[0]
                  ? tsh(worker.price_items[0].amount)
                  : t(["On request", "Kwa ombi"] as const)
            }
          />
        </dl>

        {worker.verification && (
          <p className="mb-4 font-sans text-[11.5px] font-semibold text-brand">
            {t(VERIFICATION_LABEL[worker.verification])}
          </p>
        )}

        <div className="mt-auto">
          {onAction ? (
            <button
              onClick={onAction}
              className={`flex min-h-[44px] w-full items-center justify-center rounded-full font-sans text-[13.5px] font-bold transition-colors ${
                featured
                  ? "bg-brand text-brand-ink hover:bg-brand-deep"
                  : "border-[1.5px] border-brand text-brand hover:bg-brand-soft"
              }`}
            >
              {label}
            </button>
          ) : (
            <Link
              href={target}
              className={`flex min-h-[44px] w-full items-center justify-center rounded-full font-sans text-[13.5px] font-bold no-underline transition-colors ${
                featured
                  ? "bg-brand text-brand-ink hover:bg-brand-deep hover:no-underline"
                  : "border-[1.5px] border-brand text-brand hover:bg-brand-soft hover:no-underline"
              }`}
            >
              {label}
            </Link>
          )}
        </div>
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
      ? "text-success"
      : tone === "muted"
        ? "text-ink3"
        : "text-ink2";
  return (
    <div className="flex min-w-0 items-center gap-2">
      <Icon d={icon} size={16} width={1.9} className={`flex-none ${color}`} />
      <dd className="truncate font-sans text-[12.5px] font-semibold text-ink">
        {value}
      </dd>
    </div>
  );
}
