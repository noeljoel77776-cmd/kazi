"use client";

import { useEffect, useRef, useState } from "react";
import { CALENDAR, CHECK, CHEVRON_DOWN, CLOSE, Icon, SEARCH } from "./Icon";
import { tsh } from "@/lib/domain";
import { serviceName } from "@/lib/labels";
import { useSession, useT } from "@/lib/session";
import type { HistoryPage } from "@/lib/types";

export type HistoryStatus = "all" | "done" | "cancelled" | "disputed";
export type HistoryPeriod = "any" | "week" | "month" | "quarter" | "year";
export type HistorySort = "newest" | "oldest" | "priceHigh" | "priceLow";

export interface HistoryFilterValue {
  query: string;
  status: HistoryStatus;
  period: HistoryPeriod;
  service: string | null;
  sort: HistorySort;
}

export const EMPTY_HISTORY_FILTER: HistoryFilterValue = {
  query: "",
  status: "all",
  period: "any",
  service: null,
  sort: "newest",
};

/** The filter as `/jobs/history` parameters. */
export function historyParams(f: HistoryFilterValue): Record<string, string> {
  const p: Record<string, string> = {};
  if (f.query.trim()) p.q = f.query.trim();
  if (f.status !== "all") p.status = f.status;
  if (f.period !== "any") p.period = f.period;
  if (f.service) p.service = f.service;
  if (f.sort !== "newest") {
    p.sort = { newest: "newest", oldest: "oldest", priceHigh: "price_high", priceLow: "price_low" }[f.sort];
  }
  return p;
}

function activeCount(f: HistoryFilterValue) {
  return (
    (f.query.trim() ? 1 : 0) +
    (f.status !== "all" ? 1 : 0) +
    (f.period !== "any" ? 1 : 0) +
    (f.service ? 1 : 0) +
    (f.sort !== "newest" ? 1 : 0)
  );
}

/**
 * Search, status chips with counts, and period / service / sort pickers over
 * finished jobs — a long record is only useful if the job you want is findable.
 */
export function HistoryFilterBar({
  page,
  value,
  onChange,
}: {
  page: HistoryPage;
  value: HistoryFilterValue;
  onChange: (v: HistoryFilterValue) => void;
}) {
  const t = useT();
  const { lang } = useSession();
  // Counts, total and services describe the whole matching history on the
  // server, not just the pages loaded so far.
  const total = page.value;
  const services = page.services;
  const count = (s: HistoryStatus) => page.counts[s] ?? 0;
  const active = activeCount(value);

  const statuses: { id: HistoryStatus; label: readonly [string, string] }[] = [
    { id: "all", label: ["All", "Zote"] },
    { id: "done", label: ["Done", "Zimekamilika"] },
    { id: "cancelled", label: ["Cancelled", "Zimeghairiwa"] },
    { id: "disputed", label: ["Disputed", "Zina mgogoro"] },
  ];

  return (
    <div className="flex flex-col gap-3">
      <label className="relative block">
        <Icon d={SEARCH} size={18} width={2.2} className="pointer-events-none absolute left-4 top-1/2 -translate-y-1/2 text-ink3" />
        <input
          value={value.query}
          onChange={(e) => onChange({ ...value, query: e.target.value })}
          placeholder={t(["Search task, worker or reference", "Tafuta kazi, fundi au namba"] as const)}
          aria-label={t(["Search history", "Tafuta historia"] as const)}
          className="min-h-[48px] w-full rounded-2xl border border-line bg-surface pl-11 pr-11 font-sans text-[14.5px] font-medium text-ink outline-none focus:border-brand"
        />
        {value.query && (
          <button
            onClick={() => onChange({ ...value, query: "" })}
            aria-label={t(["Clear search", "Futa utafutaji"] as const)}
            className="absolute right-3 top-1/2 grid h-7 w-7 -translate-y-1/2 place-items-center rounded-full text-ink3 hover:bg-surface2"
          >
            <Icon d={CLOSE} size={14} width={2.4} />
          </button>
        )}
      </label>

      <div className="kz-scroll flex gap-2 overflow-x-auto">
        {statuses.map((s) => (
          <button
            key={s.id}
            onClick={() => onChange({ ...value, status: s.id })}
            aria-pressed={value.status === s.id}
            className={`min-h-[40px] flex-none rounded-full border px-4 font-sans text-[13px] font-bold transition-colors ${
              value.status === s.id ? "border-brand bg-brand text-brand-ink" : "border-line bg-surface text-ink hover:border-brand"
            }`}
          >
            {t(s.label)} <span className="opacity-70">{count(s.id)}</span>
          </button>
        ))}
      </div>

      <div className="flex flex-wrap items-center gap-2">
        <ChipMenu
          icon={CALENDAR}
          label={t(["When", "Lini"] as const)}
          value={value.period}
          active={value.period !== "any"}
          onChange={(v) => onChange({ ...value, period: v as HistoryPeriod })}
          options={[
            ["any", t(["Any time", "Wakati wowote"] as const)],
            ["week", t(["Last 7 days", "Siku 7 zilizopita"] as const)],
            ["month", t(["Last 30 days", "Siku 30 zilizopita"] as const)],
            ["quarter", t(["Last 3 months", "Miezi 3 iliyopita"] as const)],
            ["year", t(["This year", "Mwaka huu"] as const)],
          ]}
        />
        {services.length > 1 && (
          <ChipMenu
            label={t(["Service", "Huduma"] as const)}
            value={value.service ?? ""}
            active={!!value.service}
            onChange={(v) => onChange({ ...value, service: v || null })}
            options={[
              ["", t(["All services", "Huduma zote"] as const)],
              ...services.map((s) => [s.slug, serviceName(s, lang)] as [string, string]),
            ]}
          />
        )}
        <ChipMenu
          label={t(["Sort by", "Panga kwa"] as const)}
          value={value.sort}
          active={value.sort !== "newest"}
          onChange={(v) => onChange({ ...value, sort: v as HistorySort })}
          options={[
            ["newest", t(["Newest first", "Mpya kwanza"] as const)],
            ["oldest", t(["Oldest first", "Za zamani kwanza"] as const)],
            ["priceHigh", t(["Price: high to low", "Bei: juu hadi chini"] as const)],
            ["priceLow", t(["Price: low to high", "Bei: chini hadi juu"] as const)],
          ]}
        />
      </div>

      <div className="flex items-center justify-between">
        <p className="font-sans text-[13px] font-bold text-ink2">
          {t([`${page.total} ${page.total === 1 ? "job" : "jobs"}`, `Kazi ${page.total}`] as const)}
          {total > 0 && ` · ${tsh(total)}`}
        </p>
        {active > 0 && (
          <button onClick={() => onChange(EMPTY_HISTORY_FILTER)} className="font-sans text-[13px] font-bold text-brand hover:underline">
            {t([`Clear (${active})`, `Futa (${active})`] as const)}
          </button>
        )}
      </div>
    </div>
  );
}

/** A chip that opens a short list — the app's own control, not a native select. */
function ChipMenu({
  label,
  value,
  options,
  onChange,
  active,
  icon,
}: {
  label: string;
  value: string;
  options: [string, string][];
  onChange: (v: string) => void;
  active: boolean;
  icon?: string;
}) {
  const [open, setOpen] = useState(false);
  const wrap = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (!open) return;
    const close = (e: MouseEvent) => wrap.current && !wrap.current.contains(e.target as Node) && setOpen(false);
    const esc = (e: KeyboardEvent) => e.key === "Escape" && setOpen(false);
    document.addEventListener("mousedown", close);
    document.addEventListener("keydown", esc);
    return () => {
      document.removeEventListener("mousedown", close);
      document.removeEventListener("keydown", esc);
    };
  }, [open]);
  const current = options.find(([v]) => v === value)?.[1] ?? label;
  return (
    <div ref={wrap} className="relative">
      <button
        onClick={() => setOpen((o) => !o)}
        aria-haspopup="listbox"
        aria-expanded={open}
        aria-label={`${label}: ${current}`}
        className={`flex min-h-[40px] items-center gap-2 rounded-full border px-4 font-sans text-[13px] font-bold transition-colors ${
          active ? "border-brand bg-brand text-brand-ink" : "border-line bg-surface text-ink hover:border-brand"
        }`}
      >
        {icon && <Icon d={icon} size={15} width={2.2} />}
        {current}
        <Icon d={CHEVRON_DOWN} size={14} width={2.4} />
      </button>
      {open && (
        <ul
          role="listbox"
          aria-label={label}
          className="absolute left-0 top-[calc(100%+6px)] z-40 min-w-[220px] overflow-hidden rounded-2xl border border-line bg-surface py-1 shadow-[var(--shadow)]"
        >
          {options.map(([v, text]) => (
            <li key={v || "_"}>
              <button
                role="option"
                aria-selected={v === value}
                onClick={() => {
                  onChange(v);
                  setOpen(false);
                }}
                className="flex w-full items-center justify-between gap-3 px-4 py-[10px] text-left font-sans text-[14px] font-semibold text-ink hover:bg-surface2"
              >
                {text}
                {v === value && <Icon d={CHECK} size={15} width={2.6} className="text-brand" />}
              </button>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
