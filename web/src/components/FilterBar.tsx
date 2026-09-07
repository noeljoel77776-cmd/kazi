"use client";

import { useEffect, useRef, useState } from "react";
import { CHEVRON_DOWN, CLOSE, Icon, SEARCH, SLIDERS, SORT } from "./Icon";
import { serviceName } from "@/lib/labels";
import { useSession, useT } from "@/lib/session";
import type { Service } from "@/lib/types";

export interface WorkerFilters {
  query: string;
  service: string | null;
  verifiedOnly: boolean;
  maxPrice: number | null;
  sort: "nearest" | "rating" | "cheapest";
}

export const defaultFilters: WorkerFilters = {
  query: "",
  service: null,
  verifiedOnly: false,
  maxPrice: null,
  sort: "nearest",
};

/**
 * Search on its own line, then the two controls that change the list: what is
 * filtered, and how it is ordered.
 *
 * Sort used to be buried inside the Filters panel, which made the current
 * order invisible until you opened it. It now sits beside Filters and shows
 * the order it is in, so "nearest first" is a fact on the screen rather than
 * something to go and check.
 */
export function FilterBar({
  services,
  value,
  onChange,
  resultCount,
  view,
}: {
  services: Service[];
  value: WorkerFilters;
  onChange: (next: WorkerFilters) => void;
  resultCount: number;
  /** The list/map switch, rendered beside the result count. */
  view?: React.ReactNode;
}) {
  const { lang } = useSession();
  const t = useT();
  const [open, setOpen] = useState(false);
  const [sortOpen, setSortOpen] = useState(false);
  const panelRef = useRef<HTMLDivElement>(null);
  const sortRef = useRef<HTMLDivElement>(null);

  // Close the panel on outside click or Escape, as a dialog should.
  useEffect(() => {
    if (!open) return;
    const onDown = (e: MouseEvent) => {
      if (panelRef.current && !panelRef.current.contains(e.target as Node)) {
        setOpen(false);
      }
    };
    const onKey = (e: KeyboardEvent) => e.key === "Escape" && setOpen(false);

    document.addEventListener("mousedown", onDown);
    document.addEventListener("keydown", onKey);
    return () => {
      document.removeEventListener("mousedown", onDown);
      document.removeEventListener("keydown", onKey);
    };
  }, [open]);

  // The sort popover dismisses on the same gestures. Kept as its own effect so
  // opening one does not depend on the other being closed.
  useEffect(() => {
    if (!sortOpen) return;
    const onDown = (e: MouseEvent) => {
      if (sortRef.current && !sortRef.current.contains(e.target as Node)) {
        setSortOpen(false);
      }
    };
    const onKey = (e: KeyboardEvent) => e.key === "Escape" && setSortOpen(false);
    document.addEventListener("mousedown", onDown);
    document.addEventListener("keydown", onKey);
    return () => {
      document.removeEventListener("mousedown", onDown);
      document.removeEventListener("keydown", onKey);
    };
  }, [sortOpen]);

  const set = (patch: Partial<WorkerFilters>) => onChange({ ...value, ...patch });

  // Sort is visible on its own control, so counting it here would report a
  // hidden filter that is in plain sight.
  const activeCount =
    (value.service ? 1 : 0) +
    (value.verifiedOnly ? 1 : 0) +
    (value.maxPrice !== null ? 1 : 0);

  const SORTS = [
    ["nearest", ["Nearest", "Karibu zaidi"]],
    ["rating", ["Top rated", "Nyota nyingi"]],
    ["cheapest", ["Lowest price", "Bei nafuu"]],
  ] as const;
  const sortLabel = t(SORTS.find(([k]) => k === value.sort)![1]);

  const serviceLabel = value.service
    ? serviceName(
        services.find((s) => s.slug === value.service) ?? {
          name_en: value.service,
          name_sw: value.service,
        },
        lang,
      )
    : t(["Any service", "Huduma yoyote"] as const);

  return (
    <div className="relative">
      {/* Search on its own line: it is the widest thing a person types. */}
      <label className="flex min-h-[50px] items-center gap-[10px] rounded-2xl border border-line bg-surface px-4 shadow-[var(--shadow)] focus-within:border-brand">
        <Icon d={SEARCH} size={17} width={2.2} className="flex-none text-ink3" />
        <span className="sr-only">
          {t(["Search workers", "Tafuta wafanyakazi"] as const)}
        </span>
        <input
          value={value.query}
          onChange={(e) => set({ query: e.target.value })}
          placeholder={t([
            "Search by name or skill",
            "Tafuta kwa jina au ujuzi",
          ] as const)}
          className="min-w-0 flex-1 border-0 bg-transparent font-sans text-[14.5px] font-medium text-ink outline-none placeholder:text-ink3"
        />
        {value.query && (
          <button
            onClick={() => set({ query: "" })}
            aria-label={t(["Clear search", "Futa utafutaji"] as const)}
            className="grid h-6 w-6 flex-none place-items-center rounded-full text-ink3 hover:bg-surface2"
          >
            <Icon d={CLOSE} size={13} width={2.4} />
          </button>
        )}
      </label>

      <div className="mt-[10px] flex items-center gap-[10px]">
        <button
          onClick={() => setOpen((v) => !v)}
          aria-expanded={open}
          className={`flex min-h-[46px] flex-1 items-center justify-center gap-2 rounded-2xl border font-sans text-[14px] font-bold transition-colors ${
            activeCount > 0
              ? "border-brand bg-brand text-brand-ink"
              : "border-line bg-surface text-ink hover:border-ink3"
          }`}
        >
          <Icon d={SLIDERS} size={16} width={2} />
          {t(["Filters", "Vichujio"] as const)}
          {activeCount > 0 && (
            <span className="grid h-[21px] min-w-[21px] place-items-center rounded-full bg-white/25 px-1 font-sans text-[11.5px] font-extrabold">
              {activeCount}
            </span>
          )}
        </button>

        <div className="relative flex-1" ref={sortRef}>
          <button
            onClick={() => setSortOpen((v) => !v)}
            aria-expanded={sortOpen}
            className="flex min-h-[46px] w-full items-center justify-center gap-2 rounded-2xl border border-line bg-surface font-sans text-[14px] font-bold text-ink transition-colors hover:border-ink3"
          >
            <Icon d={SORT} size={16} width={2} className="text-ink3" />
            {sortLabel}
            <Icon d={CHEVRON_DOWN} size={13} width={2.6} className="text-ink3" />
          </button>

          {sortOpen && (
            <div className="kz-up absolute inset-x-0 top-full z-50 mt-2 overflow-hidden rounded-2xl border border-line bg-surface shadow-[0_20px_50px_rgba(0,0,0,.18)]">
              {SORTS.map(([key, label]) => (
                <button
                  key={key}
                  onClick={() => {
                    set({ sort: key });
                    setSortOpen(false);
                  }}
                  aria-pressed={value.sort === key}
                  className={`flex w-full items-center gap-2 px-4 py-3 text-left font-sans text-[13.5px] font-semibold transition-colors hover:bg-surface2 ${
                    value.sort === key ? "text-brand" : "text-ink2"
                  }`}
                >
                  {t(label)}
                </button>
              ))}
            </div>
          )}
        </div>
      </div>

      <div className="mt-3 flex items-center justify-between gap-3">
        {view}
        <p className="flex-none font-sans text-[13px] font-semibold text-ink2">
          {resultCount}{" "}
          {t(
            resultCount === 1
              ? (["worker", "mfanyakazi"] as const)
              : (["workers", "wafanyakazi"] as const),
          )}
        </p>
      </div>

      {open && (
        <div
          ref={panelRef}
          role="dialog"
          aria-label={t(["Filters", "Vichujio"] as const)}
          className="kz-up absolute inset-x-0 top-full z-50 mt-2 rounded-3xl border border-line bg-surface p-5 shadow-[0_20px_50px_rgba(0,0,0,.18)]"
        >
          <Group label={t(["Service", "Huduma"] as const)}>
            <div className="flex flex-wrap gap-2">
              <Pill
                selected={value.service === null}
                onClick={() => set({ service: null })}
              >
                {t(["Any", "Yoyote"] as const)}
              </Pill>
              {services.map((s) => (
                <Pill
                  key={s.slug}
                  selected={value.service === s.slug}
                  onClick={() => set({ service: s.slug })}
                >
                  {serviceName(s, lang)}
                </Pill>
              ))}
            </div>
          </Group>

          <Group label={t(["Maximum price", "Bei ya juu"] as const)}>
            <div className="flex flex-wrap gap-2">
              <Pill
                selected={value.maxPrice === null}
                onClick={() => set({ maxPrice: null })}
              >
                {t(["Any", "Yoyote"] as const)}
              </Pill>
              {[15000, 25000, 40000, 60000].map((p) => (
                <Pill
                  key={p}
                  selected={value.maxPrice === p}
                  onClick={() => set({ maxPrice: p })}
                >
                  {`TSh ${p.toLocaleString("en-US")}`}
                </Pill>
              ))}
            </div>
          </Group>

          <Group label={t(["Trust", "Uaminifu"] as const)}>
            <Pill
              selected={value.verifiedOnly}
              onClick={() => set({ verifiedOnly: !value.verifiedOnly })}
            >
              {t(["Verified workers only", "Waliothibitishwa tu"] as const)}
            </Pill>
          </Group>

          <div className="mt-5 flex items-center justify-between border-t border-line pt-4">
            <button
              onClick={() => onChange(defaultFilters)}
              className="font-sans text-[13.5px] font-bold text-ink2 underline underline-offset-4"
            >
              {t(["Clear all", "Futa zote"] as const)}
            </button>
            <button
              onClick={() => setOpen(false)}
              className="min-h-[44px] rounded-full bg-ink px-6 font-sans text-[13.5px] font-bold text-bg"
            >
              {t([`Show ${resultCount} results`, `Onyesha matokeo ${resultCount}`] as const)}
            </button>
          </div>
        </div>
      )}
    </div>
  );
}

function Group({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <div className="mb-5 last:mb-0">
      <p className="mb-2 font-sans text-[12px] font-extrabold uppercase tracking-[0.07em] text-ink3">
        {label}
      </p>
      {children}
    </div>
  );
}

function Pill({
  selected,
  onClick,
  children,
}: {
  selected: boolean;
  onClick: () => void;
  children: React.ReactNode;
}) {
  return (
    <button
      onClick={onClick}
      aria-pressed={selected}
      className={`min-h-[38px] rounded-full border px-[14px] font-sans text-[13px] font-semibold transition-colors ${
        selected
          ? "border-ink bg-ink text-bg"
          : "border-line bg-surface text-ink2 hover:border-ink3"
      }`}
    >
      {children}
    </button>
  );
}
