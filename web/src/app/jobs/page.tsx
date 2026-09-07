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
  const [tab, setTab] = useState<Tab>("active");
  const [jobs, setJobs] = useState<Job[]>([]);
  const [openJobs, setOpenJobs] = useState<Job[]>([]);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    let cancelled = false;
    setLoading(true);
    (async () => {
      if (tab === "worker") {
        const [mine, open] = await Promise.all([
          api.jobs("worker").catch(() => []),
          api.openJobs().catch(() => []),
        ]);
        if (!cancelled) {
          setJobs(mine);
          setOpenJobs(open);
        }
      } else {
        const rows = await api.jobs("customer", tab === "active").catch(() => []);
        if (!cancelled) setJobs(rows);
      }
      if (!cancelled) setLoading(false);
    })();
    return () => {
      cancelled = true;
    };
  }, [tab]);

  const tabs: { id: Tab; label: readonly [string, string] }[] = [
    { id: "active", label: ["Active", "Zinazoendelea"] },
    { id: "history", label: ["History", "Zilizopita"] },
    ...(isWorker ? ([{ id: "worker" as const, label: ["My work", "Kazi zangu"] as const }]) : []),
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
                {t(["Nothing here yet.", "Bado hakuna kitu."] as const)}
              </p>
              <div className="mx-auto mt-4 max-w-xs">
                <Link href="/jobs/new" className="no-underline">
                  <PrimaryButton>{t(["Post a job", "Tuma kazi"] as const)}</PrimaryButton>
                </Link>
              </div>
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
