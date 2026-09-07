"use client";

import { useEffect, useRef, useState } from "react";
import { CHEVRON_DOWN, CLOSE, Icon, SEARCH, SLIDERS } from "./Icon";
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
 * Search bar in the Airbnb shape: one rounded pill holding the segments a
 * customer thinks in — what, where, how much — with everything else behind a
 * single Filters control rather than a wall of chips.
 */
export function FilterBar({
  services,
  value,
  onChange,
  resultCount,
}: {
  services: Service[];
  value: WorkerFilters;
  onChange: (next: WorkerFilters) => void;
  resultCount: number;
}) {
  const { lang } = useSession();
  const t = useT();
  const [open, setOpen] = useState(false);
  const panelRef = useRef<HTMLDivElement>(null);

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

  const set = (patch: Partial<WorkerFilters>) => onChange({ ...value, ...patch });

  const activeCount =
    (value.service ? 1 : 0) +
    (value.verifiedOnly ? 1 : 0) +
    (value.maxPrice !== null ? 1 : 0) +
    (value.sort !== "nearest" ? 1 : 0);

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
      <div className="flex flex-col gap-3 sm:flex-row sm:items-center">
        {/* The pill: search, then service, then the filters control. */}
        <div className="flex flex-1 items-center rounded-full border border-line bg-surface p-[6px] shadow-[var(--shadow)]">
          <label className="flex min-w-0 flex-1 items-center gap-2 rounded-full px-4 py-2">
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
              className="min-w-0 flex-1 border-0 bg-transparent font-sans text-[14px] font-medium text-ink outline-none placeholder:text-ink3"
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

          <div className="hidden h-6 w-px bg-line sm:block" />

          <button
            onClick={() => setOpen((v) => !v)}
            className="hidden items-center gap-2 rounded-full px-4 py-2 font-sans text-[14px] font-semibold text-ink sm:flex"
          >
            {serviceLabel}
            <Icon d={CHEVRON_DOWN} size={13} width={2.6} className="text-ink3" />
          </button>

          <button
            onClick={() => setOpen((v) => !v)}
            aria-expanded={open}
            className={`ml-auto flex min-h-[40px] flex-none items-center gap-2 rounded-full px-4 font-sans text-[13.5px] font-bold transition-colors ${
              activeCount > 0
                ? "bg-brand text-brand-ink"
                : "bg-surface2 text-ink hover:bg-surface3"
            }`}
          >
            <Icon d={SLIDERS} size={16} width={2} />
            <span className="hidden sm:inline">
              {t(["Filters", "Vichujio"] as const)}
            </span>
            {activeCount > 0 && (
              <span className="grid h-5 min-w-5 place-items-center rounded-full bg-white/25 px-1 font-sans text-[11px] font-extrabold">
                {activeCount}
              </span>
            )}
          </button>
        </div>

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

          <Group label={t(["Sort by", "Panga kwa"] as const)}>
            <div className="flex flex-wrap gap-2">
              {(
                [
                  ["nearest", ["Nearest", "Karibu zaidi"]],
                  ["rating", ["Top rated", "Nyota nyingi"]],
                  ["cheapest", ["Lowest price", "Bei nafuu"]],
                ] as const
              ).map(([key, label]) => (
                <Pill
                  key={key}
                  selected={value.sort === key}
                  onClick={() => set({ sort: key })}
                >
                  {t(label)}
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
