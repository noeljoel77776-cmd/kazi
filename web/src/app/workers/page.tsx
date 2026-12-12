"use client";

import { useSearchParams } from "next/navigation";
import { Suspense, useEffect, useMemo, useState } from "react";
import {
  defaultFilters,
  FilterBar,
  type WorkerFilters,
} from "@/components/FilterBar";
import { Icon, LIST_ROWS, MAP_FOLD, SEARCH } from "@/components/Icon";
import { EmptyState, PageHeader } from "@/components/ui";
import { KaziMap, type MapPoint } from "@/components/KaziMap";
import { WorkerCard } from "@/components/WorkerCard";
import { api } from "@/lib/api";
import { tsh } from "@/lib/domain";
import { useCustomerLocation } from "@/lib/location";
import { useSession, useT } from "@/lib/session";
import type { Service, Worker } from "@/lib/types";

export default function WorkersPage() {
  return (
    <Suspense fallback={<div className="kz-shimmer h-72 rounded-2xl" />}>
      <WorkersBrowser />
    </Suspense>
  );
}

function WorkersBrowser() {
  const params = useSearchParams();
  const t = useT();
  const { theme } = useSession();
  const [services, setServices] = useState<Service[]>([]);
  const [workers, setWorkers] = useState<Worker[]>([]);
  const [filters, setFilters] = useState<WorkerFilters>({
    ...defaultFilters,
    service: params.get("service"),
  });
  const [loading, setLoading] = useState(true);
  const { coords, ready: locationReady } = useCustomerLocation();
  const [view, setView] = useState<"list" | "map">(
    params.get("view") === "map" ? "map" : "list",
  );
  const [selected, setSelected] = useState<string | null>(null);

  useEffect(() => {
    void api.services().then(setServices);
  }, []);

  // The service and verification filters go to the API, which knows about
  // skills and radius; the rest is refinement over the returned set.
  useEffect(() => {
    if (!locationReady) return;
    let cancelled = false;
    setLoading(true);
    void (async () => {
      const rows = await api
        .workers({
          lat: coords.lat,
          lng: coords.lng,
          ...(filters.service ? { service: filters.service } : {}),
          ...(filters.verifiedOnly ? { verified_only: true } : {}),
        })
        .catch(() => []);
      if (!cancelled) {
        setWorkers(rows);
        setLoading(false);
      }
    })();
    return () => {
      cancelled = true;
    };
  }, [filters.service, filters.verifiedOnly, coords, locationReady]);

  const visible = useMemo(() => {
    const query = filters.query.trim().toLowerCase();
    let rows = workers;

    if (query) {
      rows = rows.filter(
        (w) =>
          w.name.toLowerCase().includes(query) ||
          w.headline.toLowerCase().includes(query) ||
          w.skills.some(
            (s) =>
              s.name_en.toLowerCase().includes(query) ||
              s.name_sw.toLowerCase().includes(query),
          ),
      );
    }

    if (filters.maxPrice !== null) {
      const cap = filters.maxPrice;
      rows = rows.filter((w) => {
        const price = w.quoted_price ?? w.price_items[0]?.amount ?? null;
        return price === null || price <= cap;
      });
    }

    const sorted = [...rows];
    if (filters.sort === "rating") {
      sorted.sort((a, b) => b.rating - a.rating);
    } else if (filters.sort === "cheapest") {
      const price = (w: Worker) =>
        w.quoted_price ?? w.price_items[0]?.amount ?? Number.MAX_SAFE_INTEGER;
      sorted.sort((a, b) => price(a) - price(b));
    } else {
      sorted.sort(
        (a, b) => (a.distance_km ?? Infinity) - (b.distance_km ?? Infinity),
      );
    }
    return sorted;
  }, [workers, filters]);

  // Nearest first is already the default sort, so the head of the list is the
  // sensible pre-selection.
  const chosen = selected
    ? (visible.find((w) => w.id === selected) ?? visible[0])
    : visible[0];

  const points: MapPoint[] = visible.map((w) => ({
    id: w.id,
    lat: w.lat,
    lng: w.lng,
    initial: w.initials[0],
    label:
      w.quoted_price !== null
        ? tsh(w.quoted_price)
        : w.price_items[0]
          ? tsh(w.price_items[0].amount)
          : w.name.split(" ")[0],
    focused: chosen?.id === w.id,
  }));

  return (
    <div className="flex flex-col gap-6">
      <PageHeader
        title={t(["Workers near you", "Wafanyakazi karibu nawe"] as const)}
        subtitle={t([
          "Every worker is rated by the customers who hired them.",
          "Kila mfanyakazi hukadiriwa na wateja waliomwajiri.",
        ] as const)}
      />

      <FilterBar
        services={services}
        value={filters}
        onChange={setFilters}
        resultCount={visible.length}
        view={
          /* An underlined tab pair rather than a segmented pill: this switches
             what you are looking at, which is a different kind of control from
             the filters above it, and should not look like one of them. */
          <div className="flex gap-1">
            {(
              [
                ["list", LIST_ROWS, ["List", "Orodha"]],
                ["map", MAP_FOLD, ["Map", "Ramani"]],
              ] as const
            ).map(([key, icon, label]) => (
              <button
                key={key}
                onClick={() => setView(key)}
                aria-pressed={view === key}
                className={`flex min-h-[38px] items-center gap-[7px] border-b-2 px-3 font-sans text-[13.5px] font-bold transition-colors ${
                  view === key
                    ? "border-brand text-brand"
                    : "border-transparent text-ink3 hover:text-ink2"
                }`}
              >
                <Icon d={icon} size={15} width={2.1} />
                {t(label)}
              </button>
            ))}
          </div>
        }
      />

      {loading ? (
        <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
          {[0, 1, 2, 3, 4, 5].map((i) => (
            <div key={i} className="kz-shimmer h-[260px] rounded-[22px]" />
          ))}
        </div>
      ) : visible.length === 0 ? (
        <EmptyState
          icon={SEARCH}
          title={t([
            "No workers match those filters.",
            "Hakuna wafanyakazi wanaolingana.",
          ] as const)}
          body={t([
            "Try another service, raise your price limit or switch off verified-only.",
            "Jaribu huduma nyingine, ongeza bei au zima 'waliothibitishwa pekee'.",
          ] as const)}
          action={
            <button className="kz-btn kz-btn-secondary" onClick={() => setFilters(defaultFilters)}>
              {t(["Clear filters", "Futa vichujio"] as const)}
            </button>
          }
        />
      ) : view === "map" ? (
        <div className="flex flex-col gap-4 lg:flex-row">
          <div className="overflow-hidden rounded-2xl border border-line lg:flex-1">
            <KaziMap
              theme={theme}
              home={coords}
              points={points}
              radiusMeters={3000}
              onPick={setSelected}
              height={520}
            />
          </div>

          {/* Tapping a pin brings that worker forward; otherwise show the
              nearest, which is what most customers want. */}
          <div className="lg:w-[360px] lg:flex-none">
            {chosen && <WorkerCard worker={chosen} featured />}
            <p className="mt-3 text-center font-sans text-[12.5px] font-medium text-ink3">
              {t([
                "Tap a price on the map to see that worker.",
                "Gusa bei kwenye ramani kumwona mfanyakazi huyo.",
              ] as const)}
            </p>
          </div>
        </div>
      ) : (
        <div className="grid gap-x-5 gap-y-6 pt-2 sm:grid-cols-2 lg:grid-cols-3">
          {visible.map((w, i) => (
            <WorkerCard key={w.id} worker={w} featured={i === 0} />
          ))}
        </div>
      )}
    </div>
  );
}
