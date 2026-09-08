"use client";

import Link from "next/link";
import { JobCard } from "@/components/JobCard";
import { useEffect, useState } from "react";
import { OfferInbox } from "@/components/Dispatch";
import { PrimaryButton } from "@/components/ui";
import { api } from "@/lib/api";
import { useSession, useT } from "@/lib/session";
import type { Job } from "@/lib/types";

type Tab = "active" | "history" | "worker";

export default function JobsPage() {
  const { lang, isWorker } = useSession();
  const t = useT();
  // Null until they choose, so the default can depend on who they are. A
  // worker landing on "Active" saw their own *customer* jobs — usually none —
  // and was told to post one, on the screen they opened to find work.
  const [chosen, setChosen] = useState<Tab | null>(null);
  const tab: Tab = chosen ?? (isWorker ? "worker" : "active");
  const setTab = setChosen;
  const [jobs, setJobs] = useState<Job[]>([]);
  const [openJobs, setOpenJobs] = useState<Job[]>([]);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    let cancelled = false;
    setLoading(true);
    (async () => {
      if (tab === "worker") {
        const [mine, open] = await Promise.all([
          // Active only. Unfiltered this returned every job the worker had
          // ever been assigned, so cancelled and paid work sat on the board
          // they open to find something to do.
          api.jobs("worker", true).catch(() => []),
          api.openJobs().catch(() => []),
        ]);
        if (!cancelled) {
          setJobs(mine);
          setOpenJobs(open);
        }
      } else if (tab === "history") {
        // Both sides: one account can hire and be hired, and asking only the
        // customer side left a worker's finished jobs in no tab at all.
        const [asCustomer, asWorker] = await Promise.all([
          api.jobs("customer", false).catch(() => []),
          isWorker ? api.jobs("worker", false).catch(() => []) : Promise.resolve([]),
        ]);
        const byId = new Map(asCustomer.map((j) => [j.id, j]));
        for (const j of asWorker) byId.set(j.id, j);
        if (!cancelled) setJobs([...byId.values()]);
      } else {
        const rows = await api.jobs("customer", true).catch(() => []);
        if (!cancelled) setJobs(rows);
      }
      if (!cancelled) setLoading(false);
    })();
    return () => {
      cancelled = true;
    };
  }, [tab, isWorker]);

  const tabs: { id: Tab; label: readonly [string, string] }[] = [
    // "Find work", not "My work": the tab is mostly the open board, and the
    // old name described the smaller half of it.
    ...(isWorker
      ? ([{ id: "worker" as const, label: ["Find work", "Pata kazi"] as const }])
      : []),
    { id: "active", label: ["Active", "Zinazoendelea"] },
    { id: "history", label: ["History", "Zilizopita"] },
  ];

  return (
    <div className="flex flex-col gap-5">
      <div className="flex items-center justify-between gap-4">
        <h1 className="font-display text-2xl font-bold tracking-[-0.02em]">
          {t(["Jobs", "Kazi"] as const)}
        </h1>
        <Link href="/jobs/new" className="no-underline">
          <span className="inline-flex min-h-[44px] items-center rounded-xl bg-brand px-4 font-sans text-sm font-bold text-brand-ink">
            {t(["New job", "Kazi mpya"] as const)}
          </span>
        </Link>
      </div>

      <div className="kz-scroll flex gap-2 overflow-x-auto">
        {tabs.map((x) => (
          <button
            key={x.id}
            onClick={() => setTab(x.id)}
            className={`flex-none rounded-full px-4 py-2 font-sans text-[13px] font-bold ${
              tab === x.id ? "bg-ink text-bg" : "border border-line bg-surface2 text-ink2"
            }`}
          >
            {t(x.label)}
          </button>
        ))}
      </div>

      {loading ? (
        <div className="kz-shimmer h-32 rounded-2xl" />
      ) : (
        <>
          {tab === "worker" && (
            <OfferInbox
              onChanged={() => {
                void api.jobs("worker").then(setJobs).catch(() => {});
                void api.openJobs().then(setOpenJobs).catch(() => {});
              }}
            />
          )}

          {tab === "worker" && openJobs.length > 0 && (
            <section>
              <h2 className="mb-3 font-display text-base font-bold">
                {t(["Open near you", "Zinazopatikana karibu"] as const)}
              </h2>
              <div className="grid gap-3 sm:grid-cols-2">
                {openJobs.map((j) => (
                  <JobCard key={j.id} job={j} lang={lang} />
                ))}
              </div>
            </section>
          )}

          {jobs.length === 0 && openJobs.length === 0 ? (
            <div className="rounded-2xl border border-dashed border-line p-10 text-center">
              <p className="font-sans text-sm font-semibold text-ink2">
                {tab === "worker"
                  ? t([
                      "No work here right now. Check back shortly.",
                      "Hakuna kazi kwa sasa. Angalia tena baadaye.",
                    ] as const)
                  : t(["Nothing here yet.", "Bado hakuna kitu."] as const)}
              </p>
              {tab !== "worker" && (
                <div className="mx-auto mt-4 max-w-xs">
                  <Link href="/jobs/new" className="no-underline">
                    <PrimaryButton>{t(["Post a job", "Tuma kazi"] as const)}</PrimaryButton>
                  </Link>
                </div>
              )}
            </div>
          ) : (
            <div className="grid gap-3 sm:grid-cols-2">
              {jobs.map((j) => (
                <JobCard key={j.id} job={j} lang={lang} />
              ))}
            </div>
          )}
        </>
      )}
    </div>
  );
}
