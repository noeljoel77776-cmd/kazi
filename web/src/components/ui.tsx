"use client";

import Link from "next/link";
import type { ReactNode } from "react";
import { ARROW_LEFT, CHEVRON_DOWN, Icon } from "./Icon";
import { C } from "@/lib/copy";
import { useT } from "@/lib/session";

/** Full-width brand call to action. 56px tall, icon plus label. */
export function PrimaryButton({
  onClick,
  children,
  icon,
  disabled,
  className = "",
}: {
  onClick?: () => void;
  children: ReactNode;
  icon?: ReactNode;
  disabled?: boolean;
  className?: string;
}) {
  return (
    <button
      onClick={onClick}
      disabled={disabled}
      className={`flex min-h-[54px] w-full items-center justify-center gap-[9px] rounded-2xl font-sans text-[15.5px] font-bold transition-[background-color,box-shadow,transform] duration-150 ${
        disabled
          ? "cursor-not-allowed bg-surface3 text-ink3"
          : "bg-brand text-brand-ink shadow-[var(--shadowBrand)] hover:-translate-y-px hover:bg-brand-deep active:translate-y-0"
      } ${className}`}
    >
      {icon}
      <span>{children}</span>
    </button>
  );
}

/**
 * Light call to action for a brand-coloured surface — the assist banner and the
 * landing footer. The colours come from the `on-brand` tokens rather than
 * `text-brand`, which resolves to a pale green in dark mode and only reaches
 * 2.9:1 against white.
 */
export function InverseButton({
  href,
  children,
  icon,
  className = "",
}: {
  href: string;
  children: ReactNode;
  icon?: ReactNode;
  className?: string;
}) {
  return (
    <Link
      href={href}
      className={`inline-flex min-h-[48px] items-center justify-center gap-[7px] rounded-full bg-on-brand px-6 font-sans text-[15px] font-bold text-on-brand-ink no-underline shadow-[var(--shadow)] transition hover:bg-on-brand-hover active:scale-[0.98] focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-[3px] focus-visible:outline-white ${className}`}
    >
      {icon}
      <span>{children}</span>
    </Link>
  );
}

/**
 * A select that looks like the rest of the app.
 *
 * Deliberately still a native `<select>` rather than a custom listbox: it keeps
 * real keyboard support and, on a phone, the OS picker wheel — both of which a
 * hand-rolled menu tends to lose. `appearance-none` drops the OS chevron so the
 * closed control matches every other field, and this draws its own.
 *
 * The open menu is still drawn by the OS. That is the trade: styling it would
 * mean owning focus management, type-ahead and screen-reader semantics, which
 * is not worth it for a category list.
 */
export function Select({
  value,
  onChange,
  children,
  className = "",
}: {
  value: string;
  onChange: (value: string) => void;
  children: ReactNode;
  className?: string;
}) {
  return (
    <span className="relative block">
      <select
        value={value}
        onChange={(e) => onChange(e.target.value)}
        className={`min-h-[52px] w-full appearance-none rounded-[14px] border-[1.5px] border-line bg-surface pl-4 pr-11 font-sans text-[15px] font-medium text-ink shadow-[var(--shadow)] outline-none focus:border-brand ${className}`}
      >
        {children}
      </select>
      <span
        aria-hidden
        className="pointer-events-none absolute right-4 top-1/2 -translate-y-1/2 text-ink3"
      >
        <Icon d={CHEVRON_DOWN} size={15} width={2.6} />
      </span>
    </span>
  );
}

/** Secondary action: outlined, same height class as the primary. */
export function GhostButton({
  onClick,
  children,
  className = "",
}: {
  onClick?: () => void;
  children: ReactNode;
  className?: string;
}) {
  return (
    <button
      onClick={onClick}
      className={`min-h-[48px] w-full font-sans text-[14.5px] font-bold text-ink2 ${className}`}
    >
      {children}
    </button>
  );
}

/** Back chevron plus title, used at the top of every pushed screen. */
export function ScreenHeader({
  onBack,
  title,
  right,
}: {
  onBack: () => void;
  title?: string;
  right?: ReactNode;
}) {
  return (
    <div className="flex items-center gap-[10px] px-[18px] pb-[14px]">
      <button
        onClick={onBack}
        aria-label="Back"
        className="grid h-10 w-10 flex-none place-items-center rounded-xl text-ink"
      >
        <Icon d={ARROW_LEFT} width={2.4} />
      </button>
      {title && (
        <h2 className="font-display text-[18px] font-bold tracking-[-0.01em]">
          {title}
        </h2>
      )}
      {right && <div className="ml-auto flex-none">{right}</div>}
    </div>
  );
}

/** Plain text back link, used on the onboarding steps. */
export function BackLink({ onClick }: { onClick: () => void }) {
  const t = useT();
  return (
    <button
      onClick={onClick}
      className="flex min-h-[44px] items-center gap-[7px] font-sans text-sm font-bold text-ink2"
    >
      <Icon d={ARROW_LEFT} size={18} width={2.4} />
      <span>{t(C.back)}</span>
    </button>
  );
}

/** Three-segment progress bar across phone → code → location. */
export function StepBar({ step }: { step: 1 | 2 | 3 }) {
  return (
    <div className="my-[14px] mb-[26px] flex gap-[6px]">
      {[1, 2, 3].map((n) => (
        <div
          key={n}
          className={`h-1 flex-1 rounded-sm ${n <= step ? "bg-brand" : "bg-line"}`}
        />
      ))}
    </div>
  );
}

/** Section heading inside the phone body. */
export function SectionTitle({
  children,
  action,
  className = "",
}: {
  children: ReactNode;
  action?: ReactNode;
  className?: string;
}) {
  return (
    <div
      className={`flex items-baseline justify-between px-5 pb-3 ${className}`}
    >
      <h3 className="font-display text-base font-bold tracking-[-0.01em]">
        {children}
      </h3>
      {action}
    </div>
  );
}

/** The rounded white card used for lists and panels. */
export function Card({
  children,
  className = "",
  active = false,
}: {
  children: ReactNode;
  className?: string;
  active?: boolean;
}) {
  return (
    <div
      className={`rounded-2xl bg-surface shadow-[var(--shadowSm)] ${
        active ? "border-[1.5px] border-brand" : "border border-line"
      } ${className}`}
    >
      {children}
    </div>
  );
}

/** Filled circle that reads as a radio button. */
export function Radio({ on }: { on: boolean }) {
  return (
    <span
      className={`h-[22px] w-[22px] flex-none rounded-full border-2 ${
        on ? "border-brand" : "border-line"
      }`}
      style={{
        background: on
          ? "radial-gradient(circle, var(--brand) 0 5px, transparent 6px)"
          : "transparent",
      }}
    />
  );
}

/**
 * Square-ish avatar: the person's picture when they have set one, their
 * initials when they have not.
 *
 * Initials are the fallback rather than a silhouette because they are always
 * available and they distinguish two people in a list, which a generic outline
 * does not. The picture sits on top of them, opaque, so a PNG with
 * transparency reads as a picture rather than as letters showing through; a
 * link that has expired hides itself and leaves the initials it was covering.
 */
export function Avatar({
  initials,
  src,
  tone = false,
  size = 46,
  radius = 15,
  font = 15,
}: {
  initials: string;
  src?: string | null;
  tone?: boolean;
  size?: number;
  radius?: number;
  font?: number;
}) {
  return (
    <span
      className={`relative grid flex-none place-items-center overflow-hidden font-display font-extrabold ${
        tone ? "bg-brand-soft text-brand" : "bg-surface2 text-ink2"
      }`}
      style={{
        width: size,
        height: size,
        borderRadius: radius,
        fontSize: font,
      }}
    >
      {initials}
      {src && (
        /* eslint-disable-next-line @next/next/no-img-element -- a signed,
           short-lived URL cannot be run through the image optimiser, which
           would cache it past its expiry. */
        <img
          src={src}
          alt=""
          width={size}
          height={size}
          onError={(e) => {
            e.currentTarget.hidden = true;
          }}
          className={`absolute inset-0 h-full w-full object-cover ${
            tone ? "bg-brand-soft" : "bg-surface2"
          }`}
        />
      )}
    </span>
  );
}

/** Pill used for the KAZI Assist marker and status chips. */
export function Pill({
  children,
  tone = "brand",
  className = "",
}: {
  children: ReactNode;
  tone?: "brand" | "accent" | "success" | "danger";
  className?: string;
}) {
  const tones = {
    brand: "bg-brand-soft text-brand",
    accent: "bg-accent-soft text-accent-ink",
    success: "bg-success-soft text-success",
    danger: "bg-danger-soft text-danger",
  } as const;
  return (
    <span
      className={`inline-flex items-center gap-[6px] rounded-full px-[13px] py-2 font-sans text-xs font-bold ${tones[tone]} ${className}`}
    >
      {children}
    </span>
  );
}

/** Top-of-page heading shared by every signed-in screen. */
export function PageHeader({
  eyebrow,
  title,
  subtitle,
  actions,
}: {
  eyebrow?: ReactNode;
  title: ReactNode;
  subtitle?: ReactNode;
  actions?: ReactNode;
}) {
  return (
    <header className="flex flex-col gap-4 sm:flex-row sm:items-end sm:justify-between">
      <div className="min-w-0">
        {eyebrow && <span className="kz-eyebrow mb-2">{eyebrow}</span>}
        <h1 className="font-display text-[28px] font-bold leading-[1.1] tracking-[-0.03em] text-ink sm:text-[34px]">
          {title}
        </h1>
        {subtitle && (
          <p className="mt-2 max-w-2xl font-sans text-[15px] font-medium leading-[1.55] text-ink2">
            {subtitle}
          </p>
        )}
      </div>
      {actions && <div className="flex flex-none flex-wrap gap-2">{actions}</div>}
    </header>
  );
}

/** A friendly empty state: icon, a line of explanation, one way forward. */
export function EmptyState({
  icon,
  title,
  body,
  action,
}: {
  icon: string;
  title: ReactNode;
  body?: ReactNode;
  action?: ReactNode;
}) {
  return (
    <div className="flex flex-col items-center rounded-3xl border border-dashed border-line bg-surface/60 px-6 py-16 text-center">
      <span className="grid h-14 w-14 place-items-center rounded-2xl bg-brand-soft text-brand">
        <Icon d={icon} size={24} width={2} />
      </span>
      <h3 className="mt-5 font-display text-[19px] font-bold tracking-[-0.02em] text-ink">{title}</h3>
      {body && (
        <p className="mt-2 max-w-sm font-sans text-[14px] font-medium leading-[1.6] text-ink2">{body}</p>
      )}
      {action && <div className="mt-6">{action}</div>}
    </div>
  );
}
