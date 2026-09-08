"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { Icon, SLIDERS } from "./Icon";
import { api } from "@/lib/api";
import { useSession, useT } from "@/lib/session";

/**
 * What this account has waiting, shown above the customer content.
 *
 * Every role used to land on the same screen: an agent signed in and was asked
 * "what do you need help with?", which is the one thing an agent is not there
 * to answer. This does not replace the home page — a worker or an agent may
 * genuinely want to hire someone — it just puts their own work first.
 */
export function YourDesk() {
  const { isWorker, isAgent } = useSession();
  const t = useT();
  const [openJobs, setOpenJobs] = useState<number | null>(null);
  const [queue, setQueue] = useState<number | null>(null);

  useEffect(() => {
    if (!isWorker) return;
    void api
      .openJobs()
      .then((rows) => setOpenJobs(rows.length))
      .catch(() => setOpenJobs(null));
  }, [isWorker]);

  useEffect(() => {
    if (!isAgent) return;
    void Promise.all([
      api.verificationQueue().catch(() => []),
      api.flaggedReviews().catch(() => []),
      api.disputes().catch(() => []),
    ])
      .then((lists) => setQueue(lists.reduce((n, l) => n + l.length, 0)))
      .catch(() => setQueue(null));
  }, [isAgent]);

  if (!isWorker && !isAgent) return null;

  return (
    <div className="flex flex-col gap-3 sm:flex-row">
      {isWorker && (
        <DeskCard
          href="/jobs"
          title={t(["Work near you", "Kazi karibu nawe"] as const)}
          detail={
            openJobs === null
              ? t(["Open your board", "Fungua ubao wako"] as const)
              : openJobs === 1
                ? t(["1 job you can take", "Kazi 1 unaweza kuchukua"] as const)
                : t([
                    `${openJobs} jobs you can take`,
                    `Kazi ${openJobs} unaweza kuchukua`,
                  ] as const)
          }
          count={openJobs}
        />
      )}
      {isAgent && (
        <DeskCard
          href="/agent"
          title={t(["Waiting for review", "Inasubiri ukaguzi"] as const)}
          detail={
            queue === null
              ? t(["Open the queue", "Fungua foleni"] as const)
              : queue === 0
                ? t(["Nothing waiting", "Hakuna kinachosubiri"] as const)
                : t([
                    `${queue} to look at`,
                    `${queue} za kuangalia`,
                  ] as const)
          }
          count={queue}
        />
      )}
    </div>
  );
}

function DeskCard({
  href,
  title,
  detail,
  count,
}: {
  href: string;
  title: string;
  detail: string;
  count: number | null;
}) {
  const waiting = (count ?? 0) > 0;
  return (
    <Link
      href={href}
      className={`flex flex-1 items-center gap-3 rounded-2xl border bg-surface px-5 py-4 no-underline shadow-[var(--shadow)] transition-colors hover:border-brand ${
        waiting ? "border-brand" : "border-line"
      }`}
    >
      <span
        className={`grid h-10 w-10 flex-none place-items-center rounded-xl ${
          waiting ? "bg-brand text-brand-ink" : "bg-surface2 text-ink3"
        }`}
      >
        <Icon d={SLIDERS} size={18} width={2} />
      </span>
      <span className="min-w-0">
        <span className="block font-sans text-[15px] font-bold text-ink">{title}</span>
        <span className="mt-[2px] block font-sans text-[13px] font-semibold text-ink2">
          {detail}
        </span>
      </span>
    </Link>
  );
}
