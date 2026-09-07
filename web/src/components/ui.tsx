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
      className={`flex min-h-[56px] w-full items-center justify-center gap-[9px] rounded-2xl font-sans text-base font-bold shadow-[var(--shadow)] transition-colors ${
        disabled
          ? "bg-surface3 text-ink3"
          : "bg-brand text-brand-ink hover:bg-brand-deep"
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
      className={`rounded-2xl bg-surface shadow-[var(--shadow)] ${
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

/** Square-ish avatar with the worker's initials. */
export function Avatar({
  initials,
  tone = false,
  size = 46,
  radius = 15,
  font = 15,
}: {
  initials: string;
  tone?: boolean;
  size?: number;
  radius?: number;
  font?: number;
}) {
  return (
    <span
      className={`grid flex-none place-items-center font-display font-extrabold ${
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
