"use client";

import Link from "next/link";
import { useEffect, useRef, useState } from "react";
import { EMPTY_HISTORY_FILTER, HistoryFilterBar, historyParams } from "./HistoryFilter";
import { JobCard } from "./JobCard";
import { EmptyState } from "./ui";
import { BRIEFCASE } from "./Icon";
import { api } from "@/lib/api";
import { useSession, useT } from "@/lib/session";
import type { HistoryPage } from "@/lib/types";

/**
 * Finished jobs, searched, filtered and sorted by the server and loaded a
 * page at a time as the end of the list scrolls into view. The whole record
 * is reachable — the old list stopped at the latest hundred jobs.
 */
export function HistoryList() {
  const { lang, isWorker } = useSession();
  const t = useT();
  const [filter, setFilter] = useState(EMPTY_HISTORY_FILTER);
  // What was last sent: typing waits for a pause before asking the server.
  const [sent, setSent] = useState(EMPTY_HISTORY_FILTER);
  const [page, setPage] = useState<HistoryPage | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(true);
  const loadingMore = useRef(false);
  const sentinel = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (filter === sent) return;
    const typing = filter.query !== sent.query;
    const timer = setTimeout(() => setSent(filter), typing ? 350 : 0);
    return () => clearTimeout(timer);
  }, [filter, sent]);

  useEffect(() => {
    let stale = false;
    setBusy(true);
    api
      .jobHistory(historyParams(sent))
      .then((p) => {
        if (stale) return;
        setPage(p);
        setError(null);
      })
      .catch((e: Error) => !stale && setError(e.message))
      .finally(() => !stale && setBusy(false));
    return () => {
      stale = true;
    };
  }, [sent]);

  // Fetch the next page when the foot of the list comes near the viewport.
  useEffect(() => {
    const el = sentinel.current;
    if (!el || !page?.next_offset) return;
    const watcher = new IntersectionObserver(
      ([entry]) => {
        if (!entry.isIntersecting || loadingMore.current || page.next_offset == null) return;
        loadingMore.current = true;
        const from = page;
        api
          .jobHistory(historyParams(sent), page.next_offset)
          .then((next) =>
            setPage((now) => {
              // The filter changed meanwhile: that page belongs to another list.
              if (now !== from) return now;
              const have = new Set(now.items.map((j) => j.id));
              return { ...next, items: [...now.items, ...next.items.filter((j) => !have.has(j.id))] };
            }),
          )
          .catch(() => {})
          .finally(() => {
            loadingMore.current = false;
          });
      },
      { rootMargin: "600px" },
    );
    watcher.observe(el);
    return () => watcher.disconnect();
  }, [page, sent]);

  if (!page) {
    return error ? (
      <EmptyState icon={BRIEFCASE} title={t(["Couldn't load history", "Imeshindwa kupakia historia"] as const)} body={error} />
    ) : (
      <div className="grid gap-3 sm:grid-cols-2">
        {[0, 1, 2, 3].map((i) => (
          <div key={i} className="kz-shimmer h-[118px] rounded-2xl" />
        ))}
      </div>
    );
  }

  const unfiltered = Object.keys(historyParams(sent)).length === 0;
  if (page.counts.all === 0 && unfiltered) {
    return (
      <EmptyState
        icon={BRIEFCASE}
        title={t(["No finished jobs yet", "Bado hakuna kazi zilizokamilika"] as const)}
        body={t([
          "Describe what you need and we'll match you with a verified worker nearby.",
          "Eleza unachohitaji na tutakuunganisha na mfanyakazi aliyethibitishwa karibu nawe.",
        ] as const)}
        action={
          !isWorker && (
            <Link href="/jobs/new" className="kz-btn kz-btn-primary kz-btn-lg">
              {t(["Post a job", "Tuma kazi"] as const)}
            </Link>
          )
        }
      />
    );
  }

  return (
    <>
      <HistoryFilterBar page={page} value={filter} onChange={setFilter} />
      <div className={`h-0.5 overflow-hidden rounded-full ${busy ? "bg-brand/15" : ""}`} aria-hidden>
        {busy && <div className="kz-progress h-full w-1/3 rounded-full bg-brand" />}
      </div>
      {page.items.length === 0 ? (
        <EmptyState
          icon={BRIEFCASE}
          title={t(["No jobs match these filters", "Hakuna kazi inayolingana"] as const)}
          body={t(["Try a wider time range or clear the search.", "Jaribu muda mpana zaidi au futa utafutaji."] as const)}
          action={
            <button onClick={() => setFilter(EMPTY_HISTORY_FILTER)} className="kz-btn kz-btn-secondary">
              {t(["Clear filters", "Futa vichujio"] as const)}
            </button>
          }
        />
      ) : (
        <div className="grid gap-3 sm:grid-cols-2">
          {page.items.map((j) => (
            <JobCard key={j.id} job={j} lang={lang} />
          ))}
        </div>
      )}
      {page.next_offset != null && (
        <div ref={sentinel} className="grid place-items-center py-4" aria-live="polite">
          <span className="kz-spin block h-5 w-5 rounded-full border-2 border-brand/25 border-t-brand" aria-label={t(["Loading more", "Inapakia zaidi"] as const)} />
        </div>
      )}
    </>
  );
}
