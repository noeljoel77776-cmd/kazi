"use client";

import { createContext, type ReactNode, useCallback, useContext, useEffect, useRef, useState } from "react";
import { ApiError } from "@/lib/api";
import { CLOSE, Icon, SEARCH } from "../Icon";

/* ----------------------------------------------------------------- data */

/** Loads once, reloads on demand or when `deps` change, and keeps the last good data while reloading. */
export function useLoad<T>(fn: () => Promise<T>, deps: unknown[] = []) {
  const [data, setData] = useState<T | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);
  const fnRef = useRef(fn);
  fnRef.current = fn;

  const reload = useCallback(async () => {
    setLoading(true);
    try {
      setData(await fnRef.current());
      setError(null);
    } catch (e) {
      setError(errorText(e));
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    void reload();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, deps);

  return { data, error, loading, reload, setData };
}

export function errorText(e: unknown): string {
  if (e instanceof ApiError) return e.message;
  return e instanceof Error ? e.message : "Something went wrong";
}

/* ----------------------------------------------------------------- flash */

type Tone = "success" | "danger" | "info";
const FlashContext = createContext<(msg: string, tone?: Tone) => void>(() => {});

export function FlashProvider({ children }: { children: ReactNode }) {
  const [items, setItems] = useState<{ id: number; msg: string; tone: Tone }[]>([]);
  const flash = useCallback((msg: string, tone: Tone = "success") => {
    const id = Date.now() + Math.random();
    setItems((x) => [...x, { id, msg, tone }]);
    setTimeout(() => setItems((x) => x.filter((i) => i.id !== id)), 4200);
  }, []);
  return (
    <FlashContext.Provider value={flash}>
      {children}
      <div className="pointer-events-none fixed inset-x-4 bottom-24 z-[1500] flex flex-col items-center gap-2 md:bottom-6">
        {items.map((i) => (
          <div
            key={i.id}
            role="status"
            className={`kz-rise pointer-events-auto rounded-xl px-4 py-3 font-sans text-[13.5px] font-semibold shadow-[var(--shadowLg)] ${
              i.tone === "danger" ? "bg-danger text-on-danger" : i.tone === "info" ? "bg-ink text-bg" : "bg-brand text-brand-ink"
            }`}
          >
            {i.msg}
          </div>
        ))}
      </div>
    </FlashContext.Provider>
  );
}

export const useFlash = () => useContext(FlashContext);

/**
 * Runs an admin action with the usual ceremony: busy flag, success message,
 * error message, then a refresh.
 */
export function useAction() {
  const flash = useFlash();
  const [busy, setBusy] = useState<string | null>(null);
  const run = useCallback(
    async (key: string, fn: () => Promise<unknown>, ok?: string, after?: () => unknown) => {
      setBusy(key);
      try {
        await fn();
        if (ok) flash(ok);
        await after?.();
        return true;
      } catch (e) {
        flash(errorText(e), "danger");
        return false;
      } finally {
        setBusy(null);
      }
    },
    [flash],
  );
  return { busy, run };
}

/* ----------------------------------------------------------------- format */

export function when(iso: string | null | undefined): string {
  if (!iso) return "—";
  const d = new Date(iso);
  return d.toLocaleString("en-GB", { day: "numeric", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit" });
}

export function ago(iso: string | null | undefined): string {
  if (!iso) return "—";
  const s = Math.max(0, (Date.now() - new Date(iso).getTime()) / 1000);
  if (s < 60) return "just now";
  if (s < 3600) return `${Math.floor(s / 60)}m ago`;
  if (s < 86400) return `${Math.floor(s / 3600)}h ago`;
  if (s < 86400 * 30) return `${Math.floor(s / 86400)}d ago`;
  return new Date(iso).toLocaleDateString("en-GB", { day: "numeric", month: "short", year: "numeric" });
}

export const label = (s: string) => s.replace(/_/g, " ").replace(/^\w/, (c) => c.toUpperCase());

/* ----------------------------------------------------------------- layout */

export function SectionHead({ title, subtitle, actions }: { title: string; subtitle?: string; actions?: ReactNode }) {
  return (
    <div className="mb-5 flex flex-col gap-3 sm:flex-row sm:items-end sm:justify-between">
      <div>
        <h2 className="font-display text-[24px] font-extrabold tracking-[-0.03em] text-ink">{title}</h2>
        {subtitle && <p className="mt-1 max-w-2xl font-sans text-[14px] font-medium text-ink2">{subtitle}</p>}
      </div>
      {actions && <div className="flex flex-wrap gap-2">{actions}</div>}
    </div>
  );
}

export function Panel({
  title,
  actions,
  children,
  className = "",
  pad = true,
}: {
  title?: ReactNode;
  actions?: ReactNode;
  children: ReactNode;
  className?: string;
  pad?: boolean;
}) {
  return (
    <section className={`overflow-hidden rounded-2xl border border-line bg-surface shadow-[var(--shadowSm)] ${className}`}>
      {(title || actions) && (
        <header className="flex items-center justify-between gap-3 border-b border-line px-5 py-3">
          <h3 className="font-sans text-[14.5px] font-bold text-ink">{title}</h3>
          {actions}
        </header>
      )}
      <div className={pad ? "p-5" : ""}>{children}</div>
    </section>
  );
}

const TONES = {
  neutral: "bg-surface2 text-ink2",
  brand: "bg-brand-soft text-brand",
  success: "bg-success-soft text-success",
  warning: "bg-accent-soft text-accent-ink",
  danger: "bg-danger-soft text-danger",
  info: "bg-info-soft text-info",
} as const;
export type BadgeTone = keyof typeof TONES;

export function Badge({ tone = "neutral", children }: { tone?: BadgeTone; children: ReactNode }) {
  return (
    <span className={`inline-flex items-center whitespace-nowrap rounded-full px-[9px] py-[3px] font-sans text-[11.5px] font-bold ${TONES[tone]}`}>
      {children}
    </span>
  );
}

/** One colour per status word, wherever it appears. */
export function toneFor(status: string): BadgeTone {
  if (["active", "approved", "paid", "captured", "settled", "published", "resolved", "available", "completed", "accepted"].includes(status))
    return "success";
  if (["suspended", "rejected", "failed", "cancelled", "hidden", "disputed", "declined", "deleted", "danger"].includes(status))
    return "danger";
  if (["pending", "open", "under_review", "escalated", "flagged", "payment_pending", "held", "matching", "bidding", "offered", "unsubmitted", "busy"].includes(status))
    return "warning";
  if (["worker_selected", "worker_en_route", "arrived", "in_progress", "authorized", "initiated"].includes(status)) return "info";
  return "neutral";
}

export function StatusBadge({ status }: { status: string }) {
  return <Badge tone={toneFor(status)}>{label(status)}</Badge>;
}

/** Change against the previous period, coloured by whether up is good. */
export function Delta({ now, before, invert = false, period }: { now: number; before: number; invert?: boolean; period?: string }) {
  let text: string;
  let good: boolean | null;
  if (now === before) {
    text = "No change";
    good = null;
  } else if (before === 0) {
    text = "New";
    good = !invert;
  } else {
    const pct = ((now - before) / Math.abs(before)) * 100;
    const shown = Math.abs(pct) >= 100 ? Math.round(pct) : Math.round(pct * 10) / 10;
    text = `${pct > 0 ? "▲" : "▼"} ${Math.abs(shown)}%`;
    good = invert ? pct < 0 : pct > 0;
  }
  return (
    <span className="inline-flex min-w-0 items-center gap-[6px] font-sans text-[12px] font-semibold text-ink3">
      <span
        className={`whitespace-nowrap rounded-md px-[6px] py-[2px] font-bold ${
          good === null ? "bg-surface2 text-ink2" : good ? "bg-success-soft text-success" : "bg-danger-soft text-danger"
        }`}
      >
        {text}
      </span>
      {period && <span className="hidden truncate sm:inline">vs {period}</span>}
    </span>
  );
}

/** One headline number. */
export function Stat({
  label: l,
  value,
  hint,
  tone,
  icon,
  delta,
}: {
  label: string;
  value: ReactNode;
  hint?: ReactNode;
  tone?: BadgeTone;
  icon?: string;
  delta?: ReactNode;
}) {
  const chip =
    tone === "danger" ? "bg-danger-soft text-danger" : tone === "success" ? "bg-success-soft text-success" : tone === "warning" ? "bg-accent-soft text-accent-ink" : "bg-brand-soft text-brand";
  return (
    <div className="flex min-w-0 flex-col rounded-2xl border border-line bg-surface p-4 shadow-[var(--shadowSm)] sm:p-5">
      <div className="flex items-center justify-between gap-2">
        <p className="font-sans text-[13px] font-semibold leading-tight text-ink2">{l}</p>
        {icon && (
          <span className={`grid h-8 w-8 flex-none place-items-center rounded-lg ${chip}`}>
            <Icon d={icon} size={16} width={2.2} />
          </span>
        )}
      </div>
      <p
        className={`mt-2 truncate font-display text-[22px] font-extrabold leading-tight tracking-[-0.03em] tabular-nums sm:text-[26px] ${
          tone === "danger" ? "text-danger" : "text-ink"
        }`}
      >
        {value}
      </p>
      {(delta || hint) && (
        <div className="mt-2 flex flex-col gap-1">
          {delta}
          {hint && <p className="truncate font-sans text-[12px] font-medium text-ink3">{hint}</p>}
        </div>
      )}
    </div>
  );
}

export function Empty({ children }: { children: ReactNode }) {
  return <p className="px-5 py-10 text-center font-sans text-[14px] font-medium text-ink3">{children}</p>;
}

export function Loading() {
  return (
    <div className="flex flex-col gap-2 p-5">
      {[0, 1, 2].map((i) => (
        <div key={i} className="kz-shimmer h-10 rounded-xl" />
      ))}
    </div>
  );
}

export function ErrorBox({ children }: { children: ReactNode }) {
  return (
    <p className="rounded-xl border border-danger bg-danger-soft px-4 py-3 font-sans text-[13.5px] font-semibold text-danger">{children}</p>
  );
}

/* ----------------------------------------------------------------- tables */

export const TH = "whitespace-nowrap px-4 py-3 text-left font-sans text-[11.5px] font-bold uppercase tracking-[0.06em] text-ink3";
export const TD = "whitespace-nowrap px-4 py-3 align-middle font-sans text-[13.5px] text-ink2";

export function Table({ head, children }: { head: ReactNode[]; children: ReactNode }) {
  return (
    <div className="overflow-x-auto">
      <table className="w-full min-w-[640px] border-collapse">
        <thead className="border-b border-line bg-surface2/60">
          <tr>
            {head.map((h, i) => (
              <th key={i} className={TH}>
                {h}
              </th>
            ))}
          </tr>
        </thead>
        <tbody className="divide-y divide-line">{children}</tbody>
      </table>
    </div>
  );
}

export function Who({ name, sub }: { name?: string | null; sub?: string | null }) {
  if (!name) return <span className="text-ink3">—</span>;
  return (
    <span className="flex min-w-0 max-w-[300px] flex-col">
      <span className="truncate font-semibold text-ink">{name}</span>
      {sub && <span className="truncate text-[12px] text-ink3">{sub}</span>}
    </span>
  );
}

/* ----------------------------------------------------------------- inputs */

/**
 * The filter row above every admin table: one quiet card holding a search box
 * and compact dropdowns of equal height. On a phone the search takes the full
 * width and the dropdowns sit two to a row; on a desktop they line up.
 */
export function FilterBar({ children, className = "" }: { children: ReactNode; className?: string }) {
  return (
    <div
      role="search"
      className={`mb-4 flex flex-wrap items-center gap-2 rounded-2xl border border-line bg-surface p-2 shadow-[var(--shadowSm)] ${className}`}
    >
      {children}
    </div>
  );
}

export function Search({ value, onChange, placeholder }: { value: string; onChange: (v: string) => void; placeholder: string }) {
  const [draft, setDraft] = useState(value);
  useEffect(() => {
    const id = setTimeout(() => draft !== value && onChange(draft), 350);
    return () => clearTimeout(id);
  }, [draft, value, onChange]);
  // A "Clear filters" elsewhere resets the value; follow it.
  useEffect(() => setDraft(value), [value]);
  return (
    <label className="relative order-first flex min-w-0 basis-full items-center md:min-w-[220px] md:flex-[2] md:basis-[240px]">
      <Icon d={SEARCH} size={16} className="pointer-events-none absolute left-3 text-ink3" />
      <input
        type="search"
        value={draft}
        onChange={(e) => setDraft(e.target.value)}
        placeholder={placeholder}
        aria-label={placeholder}
        className="h-10 w-full rounded-xl border border-transparent bg-surface2 pl-9 pr-3 font-sans text-[14px] font-medium text-ink outline-none transition-colors placeholder:text-ink3 focus:border-brand focus:bg-surface focus:shadow-[var(--ring)]"
      />
      {draft && (
        <button
          type="button"
          aria-label="Clear search"
          onClick={() => {
            setDraft("");
            onChange("");
          }}
          className="absolute right-2 grid h-6 w-6 place-items-center rounded-full text-ink3 hover:bg-line hover:text-ink"
        >
          <Icon d={CLOSE} size={12} width={2.6} />
        </button>
      )}
    </label>
  );
}

/**
 * A dropdown. In a filter bar it is a compact chip that turns green while it
 * is filtering, so it is obvious which filters are on; `field` gives the full
 * form-input look for use inside forms.
 */
export function Pick<V extends string>({
  value,
  onChange,
  options,
  label: l,
  field = false,
}: {
  value: V;
  onChange: (v: V) => void;
  options: [V, string][];
  label: string;
  field?: boolean;
}) {
  const on = !field && options.length > 0 && value !== options[0][0];
  return (
    <select
      aria-label={l}
      title={l}
      value={value}
      onChange={(e) => onChange(e.target.value as V)}
      className={
        field
          ? "kz-input kz-select cursor-pointer"
          : `kz-select h-10 min-w-0 basis-[calc(50%-4px)] cursor-pointer truncate rounded-xl border pl-3 pr-8 font-sans text-[13.5px] font-semibold outline-none transition-colors focus:shadow-[var(--ring)] md:min-w-[140px] md:max-w-[230px] md:flex-1 md:basis-[140px] ${
              on ? "border-brand bg-brand-soft text-brand" : "border-line bg-surface text-ink2 hover:border-ink3 hover:text-ink"
            }`
      }
    >
      {options.map(([v, text]) => (
        <option key={v} value={v}>
          {text}
        </option>
      ))}
    </select>
  );
}

/** An on/off filter with the same shape as a dropdown. */
export function Toggle({ on, onChange, children }: { on: boolean; onChange: (v: boolean) => void; children: ReactNode }) {
  return (
    <button
      type="button"
      aria-pressed={on}
      onClick={() => onChange(!on)}
      className={`flex h-10 basis-[calc(50%-4px)] items-center justify-center gap-2 whitespace-nowrap rounded-xl border px-3 font-sans text-[13.5px] font-semibold transition-colors md:basis-auto md:flex-none ${
        on ? "border-brand bg-brand-soft text-brand" : "border-line bg-surface text-ink2 hover:border-ink3 hover:text-ink"
      }`}
    >
      <span className={`grid h-4 w-4 place-items-center rounded-[5px] border ${on ? "border-brand bg-brand text-brand-ink" : "border-ink3"}`}>
        {on && <svg width="10" height="10" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="4" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true"><path d="M5 12.5 10 17.5 19.5 7" /></svg>}
      </span>
      {children}
    </button>
  );
}

export function Field({ label: l, hint, children }: { label: string; hint?: string; children: ReactNode }) {
  return (
    <label className="flex flex-col gap-[6px]">
      <span className="font-sans text-[13px] font-bold text-ink">{l}</span>
      {children}
      {hint && <span className="font-sans text-[12px] font-medium text-ink3">{hint}</span>}
    </label>
  );
}

export function Pager({ total, limit, offset, onChange }: { total: number; limit: number; offset: number; onChange: (o: number) => void }) {
  if (total <= limit) return null;
  return (
    <div className="flex items-center justify-between gap-3 border-t border-line px-4 py-3 font-sans text-[13px] text-ink2">
      <span>
        {offset + 1}–{Math.min(offset + limit, total)} of {total.toLocaleString()}
      </span>
      <div className="flex gap-2">
        <button className="kz-btn kz-btn-secondary kz-btn-sm" disabled={offset === 0} onClick={() => onChange(Math.max(0, offset - limit))}>
          Previous
        </button>
        <button className="kz-btn kz-btn-secondary kz-btn-sm" disabled={offset + limit >= total} onClick={() => onChange(offset + limit)}>
          Next
        </button>
      </div>
    </div>
  );
}

/* ----------------------------------------------------------------- overlays */

export function Drawer({ open, onClose, title, children, wide }: { open: boolean; onClose: () => void; title: ReactNode; children: ReactNode; wide?: boolean }) {
  useEffect(() => {
    if (!open) return;
    const esc = (e: KeyboardEvent) => e.key === "Escape" && onClose();
    window.addEventListener("keydown", esc);
    const prev = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    return () => {
      window.removeEventListener("keydown", esc);
      document.body.style.overflow = prev;
    };
  }, [open, onClose]);
  if (!open) return null;
  return (
    <div className="fixed inset-0 z-[1300] flex justify-end" role="dialog" aria-modal="true">
      <button aria-label="Close" onClick={onClose} className="absolute inset-0 bg-black/40" />
      <div className={`relative flex h-full w-full flex-col bg-bg shadow-[var(--shadowLg)] ${wide ? "max-w-[880px]" : "max-w-[640px]"}`}>
        <header className="flex items-center gap-3 border-b border-line bg-surface px-5 py-4">
          <div className="min-w-0 flex-1 font-display text-[18px] font-extrabold tracking-[-0.02em] text-ink">{title}</div>
          <button onClick={onClose} aria-label="Close" className="grid h-9 w-9 place-items-center rounded-full text-ink3 hover:bg-surface2 hover:text-ink">
            <Icon d={CLOSE} size={17} />
          </button>
        </header>
        <div className="flex-1 overflow-y-auto p-5">{children}</div>
      </div>
    </div>
  );
}

export interface AskOptions {
  title: string;
  body?: string;
  confirm: string;
  danger?: boolean;
  /** Ask for a written reason (minimum 3 characters). */
  reason?: boolean | string;
}

/**
 * A confirmation box, optionally with a reason field. Every action that
 * affects a person asks first, and the reason is what they are told.
 */
export function useAsk() {
  const [state, setState] = useState<(AskOptions & { resolve: (v: string | null) => void }) | null>(null);
  const [text, setText] = useState("");
  const ask = useCallback(
    (opts: AskOptions) =>
      new Promise<string | null>((resolve) => {
        setText("");
        setState({ ...opts, resolve });
      }),
    [],
  );
  const close = (v: string | null) => {
    state?.resolve(v);
    setState(null);
  };
  const needs = !!state?.reason;
  const dialog = state ? (
    <div className="fixed inset-0 z-[1400] grid place-items-center p-4" role="alertdialog" aria-modal="true" aria-label={state.title}>
      <button aria-label="Cancel" onClick={() => close(null)} className="absolute inset-0 bg-black/45" />
      <div className="kz-rise relative w-full max-w-[460px] rounded-2xl border border-line bg-surface p-6 shadow-[var(--shadowLg)]">
        <h3 className="font-display text-[19px] font-extrabold tracking-[-0.02em] text-ink">{state.title}</h3>
        {state.body && <p className="mt-2 font-sans text-[14px] font-medium leading-[1.55] text-ink2">{state.body}</p>}
        {needs && (
          <textarea
            autoFocus
            value={text}
            onChange={(e) => setText(e.target.value)}
            rows={3}
            placeholder={typeof state.reason === "string" ? state.reason : "Reason (the person will see this)"}
            className="kz-input mt-4 !h-auto py-3"
          />
        )}
        <div className="mt-5 flex justify-end gap-2">
          <button className="kz-btn kz-btn-quiet" onClick={() => close(null)}>
            Cancel
          </button>
          <button
            autoFocus={!needs}
            disabled={needs && text.trim().length < 3}
            onClick={() => close(needs ? text.trim() : "ok")}
            className={`kz-btn ${state.danger ? "kz-btn-secondary !border-danger !text-danger" : "kz-btn-primary"}`}
          >
            {state.confirm}
          </button>
        </div>
      </div>
    </div>
  ) : null;
  return { ask, dialog };
}

/** A round number at or above `v`, so the scale reads 0 · 5 · 10 rather than 0 · 3.5 · 7. */
function niceMax(v: number): number {
  if (v <= 0) return 1;
  const p = 10 ** Math.floor(Math.log10(v));
  return ([1, 2, 2.5, 5, 10].find((m) => m * p >= v) ?? 10) * p;
}

function shortDate(iso: string) {
  return new Date(iso).toLocaleDateString("en-GB", { day: "numeric", month: "short" });
}

/**
 * Bars per day with a scale, gridlines, dates along the bottom and the total
 * in the header. Drawn with plain elements — no chart library to load.
 */
export function Chart({
  title,
  points,
  format = (v: number) => v.toLocaleString(),
  compact = (v: number) => (v >= 1_000_000 ? `${Math.round(v / 100_000) / 10}M` : v >= 1000 ? `${Math.round(v / 100) / 10}k` : String(v)),
  tone = "brand",
}: {
  title: string;
  points: { date: string; value: number }[];
  format?: (v: number) => string;
  compact?: (v: number) => string;
  tone?: "brand" | "accent";
}) {
  const total = points.reduce((n, p) => n + p.value, 0);
  const max = niceMax(Math.max(0, ...points.map((p) => p.value)));
  const best = points.reduce((a, b) => (b.value > a.value ? b : a), points[0] ?? { date: "", value: 0 });
  const ticks = [max, max / 2, 0];
  const bar = tone === "brand" ? "bg-brand" : "bg-accent";
  return (
    <section className="rounded-2xl border border-line bg-surface p-5 shadow-[var(--shadowSm)]">
      <div className="flex flex-wrap items-end justify-between gap-2">
        <div>
          <h3 className="font-sans text-[13px] font-semibold text-ink2">{title}</h3>
          <p className="font-display text-[22px] font-extrabold tracking-[-0.03em] text-ink tabular-nums">{format(total)}</p>
        </div>
        <p className="font-sans text-[12px] font-medium text-ink3">
          {total > 0 ? <>Best day {shortDate(best.date)} · {format(best.value)}</> : "Nothing in this period"}
        </p>
      </div>
      <div className="mt-4 flex gap-2">
        <div className="flex h-[140px] w-9 flex-none flex-col justify-between text-right font-sans text-[10.5px] font-semibold tabular-nums text-ink3">
          {ticks.map((t) => (
            <span key={t} className="-translate-y-1/2 first:translate-y-0 last:translate-y-0">{compact(t)}</span>
          ))}
        </div>
        <div className="relative h-[140px] flex-1">
          {ticks.map((t, i) => (
            <div key={t} className={`absolute inset-x-0 border-t ${i === 2 ? "border-line" : "border-dashed border-line/70"}`} style={{ top: `${(i / 2) * 100}%` }} />
          ))}
          <div className="absolute inset-0 flex items-end gap-[2px]">
            {points.map((p) => (
              <div key={p.date} className="group relative flex h-full flex-1 items-end">
                <div
                  className={`w-full rounded-t-[3px] ${p.value ? bar : "bg-transparent"} opacity-85 transition-opacity group-hover:opacity-100`}
                  style={{ height: `${(p.value / max) * 100}%`, minHeight: p.value ? 3 : 0 }}
                />
                <span className="pointer-events-none absolute bottom-full left-1/2 z-10 mb-1 hidden -translate-x-1/2 whitespace-nowrap rounded-md bg-ink px-2 py-1 font-sans text-[11px] font-bold text-bg shadow-[var(--shadowLg)] group-hover:block">
                  {shortDate(p.date)} · {format(p.value)}
                </span>
              </div>
            ))}
          </div>
        </div>
      </div>
      {points.length > 1 && (
        <div className="mt-2 flex justify-between pl-11 font-sans text-[11px] font-semibold text-ink3">
          <span>{shortDate(points[0].date)}</span>
          <span className="hidden sm:inline">{shortDate(points[Math.floor(points.length / 2)].date)}</span>
          <span>{shortDate(points[points.length - 1].date)}</span>
        </div>
      )}
    </section>
  );
}

/** Splits an already-loaded list into pages, for the queues the API returns whole. */
export function usePaged<T>(items: T[] | null | undefined, size = 20) {
  const [offset, setOffset] = useState(0);
  const all = items ?? [];
  const safe = offset >= all.length && all.length > 0 ? Math.max(0, Math.floor((all.length - 1) / size) * size) : offset;
  return {
    page: all.slice(safe, safe + size),
    pager: <Pager total={all.length} limit={size} offset={safe} onChange={setOffset} />,
    reset: () => setOffset(0),
  };
}

/** The same period choices on every table that has dates. */
export const PERIODS: [string, string][] = [
  ["", "Any time"],
  ["1", "Last 24 hours"],
  ["7", "Last 7 days"],
  ["30", "Last 30 days"],
  ["90", "Last 90 days"],
  ["365", "Last year"],
];

/** Shows how many filters are on and clears them all at once. */
export function ClearFilters({ active, onClear }: { active: number; onClear: () => void }) {
  if (!active) return null;
  return (
    <button
      type="button"
      onClick={onClear}
      className="flex h-10 items-center gap-1 whitespace-nowrap rounded-xl px-3 font-sans text-[13px] font-bold text-brand hover:bg-brand-soft"
    >
      <Icon d={CLOSE} size={12} width={2.6} />
      Clear {active} {active > 1 ? "filters" : "filter"}
    </button>
  );
}
