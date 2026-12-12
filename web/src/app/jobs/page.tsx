"use client";

import Link from "next/link";
import { JobCard } from "@/components/JobCard";
import { foldTeams, JobOrTeam } from "@/components/TeamCard";
import { HistoryList } from "@/components/HistoryList";
import { useEffect, useState } from "react";
import { OfferInbox } from "@/components/Dispatch";
import { EmptyState, PageHeader } from "@/components/ui";
import { BRIEFCASE, Icon } from "@/components/Icon";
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
        // History loads itself, a page at a time (HistoryList).
        if (!cancelled) {
          setJobs([]);
          setOpenJobs([]);
        }
      } else {
        const rows = await api.jobs("customer", true).catch(() => []);
        if (!cancelled) {
          setJobs(rows);
          setOpenJobs([]);
        }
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
      <PageHeader
        title={t(["Jobs", "Kazi"] as const)}
        subtitle={t([
          "Track what's in progress and look back at finished work.",
          "Fuatilia kazi zinazoendelea na uangalie zilizokamilika.",
        ] as const)}
        actions={
          // Posting is for customers; a worker's account takes jobs.
          !isWorker && (
            <Link href="/jobs/new" className="kz-btn kz-btn-primary">
              <Icon d="M12 5v14M5 12h14" size={16} width={2.6} />
              {t(["New job", "Kazi mpya"] as const)}
            </Link>
          )
        }
      />

      <div className="kz-scroll -mx-1 flex w-fit max-w-full gap-1 overflow-x-auto rounded-full border border-line bg-surface2/70 p-1">
        {tabs.map((x) => (
          <button
            key={x.id}
            onClick={() => setTab(x.id)}
            aria-pressed={tab === x.id}
            className={`min-h-[38px] flex-none rounded-full px-4 font-sans text-[13.5px] font-bold transition-colors ${
              tab === x.id
                ? "bg-surface text-ink shadow-[var(--shadowSm)]"
                : "text-ink2 hover:text-ink"
            }`}
          >
            {t(x.label)}
          </button>
        ))}
      </div>

      {tab === "history" ? (
        <HistoryList />
      ) : loading ? (
        <div className="grid gap-3 sm:grid-cols-2">
          {[0, 1, 2, 3].map((i) => (
            <div key={i} className="kz-shimmer h-[118px] rounded-2xl" />
          ))}
        </div>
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
            <EmptyState
              icon={BRIEFCASE}
              title={
                tab === "worker"
                  ? t(["No work here right now", "Hakuna kazi kwa sasa"] as const)
                  : t(["No active jobs", "Hakuna kazi zinazoendelea"] as const)
              }
              body={
                tab === "worker"
                  ? t([
                      "New jobs near you will show up here. Check back shortly.",
                      "Kazi mpya karibu nawe zitaonekana hapa. Angalia tena baadaye.",
                    ] as const)
                  : t([
                      "Describe what you need and we'll match you with a verified worker nearby.",
                      "Eleza unachohitaji na tutakuunganisha na mfanyakazi aliyethibitishwa karibu nawe.",
                    ] as const)
              }
              action={
                tab !== "worker" && !isWorker && (
                  <Link href="/jobs/new" className="kz-btn kz-btn-primary kz-btn-lg">
                    {t(["Post a job", "Tuma kazi"] as const)}
                  </Link>
                )
              }
            />
          ) : (
            <div className="grid gap-3 sm:grid-cols-2">
              {/* A team request is one card, not one per person. */}
              {foldTeams(jobs).map((item) => (
                <JobOrTeam key={Array.isArray(item) ? item[0].group_id! : item.id} item={item} lang={lang} />
              ))}
            </div>
          )}
        </>
      )}
    </div>
  );
}
