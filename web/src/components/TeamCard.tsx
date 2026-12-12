"use client";

import Link from "next/link";
import { useT } from "@/lib/session";
import type { Job } from "@/lib/types";
import { JobCard } from "./JobCard";

/** Jobs to show: a team request's places folded into one entry, others alone. */
export function foldTeams(jobs: Job[]): (Job | Job[])[] {
  const out: (Job | Job[])[] = [];
  const teams = new Map<string, Job[]>();
  for (const j of jobs) {
    if (!j.group_id) {
      out.push(j);
    } else if (teams.has(j.group_id)) {
      teams.get(j.group_id)!.push(j);
    } else {
      const list = [j];
      teams.set(j.group_id, list);
      out.push(list);
    }
  }
  return out;
}

/** A customer's team request in their list: how many people are hired. */
export function TeamCard({ jobs }: { jobs: Job[] }) {
  const t = useT();
  const first = jobs[0];
  const hired = jobs.filter((j) => !["bidding", "matching", "cancelled"].includes(j.status)).length;
  return (
    <Link
      href={`/team-requests/${first.group_id}`}
      className="kz-lift flex items-center gap-4 rounded-2xl border border-line bg-surface p-4 no-underline hover:no-underline"
    >
      <span className="grid h-12 w-12 flex-none place-items-center rounded-xl bg-brand-soft text-brand">
        <svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden>
          <path d="M16 11a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM8 11a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM2.5 20c.6-3 2.8-4.5 5.5-4.5s4.9 1.5 5.5 4.5M13.5 16c.7-.4 1.6-.5 2.5-.5 2.7 0 4.9 1.5 5.5 4.5" />
        </svg>
      </span>
      <span className="min-w-0 flex-1">
        <span className="block truncate font-sans text-[15.5px] font-extrabold text-ink">{first.group_title ?? first.task}</span>
        <span className="block truncate font-sans text-[12.5px] font-semibold text-ink3">
          {t(["Team request", "Ombi la timu"] as const)} · {first.address.line1}
        </span>
        <span className="mt-2 flex items-center gap-3">
          <span className="h-1.5 flex-1 overflow-hidden rounded-full bg-surface2">
            <span className="block h-full rounded-full bg-brand" style={{ width: `${(100 * hired) / jobs.length}%` }} />
          </span>
          <span className="font-sans text-[12.5px] font-extrabold text-ink2">
            {t([`${hired} of ${jobs.length} hired`, `${hired} kati ya ${jobs.length}`] as const)}
          </span>
        </span>
      </span>
    </Link>
  );
}

/** Renders a folded list: TeamCard for requests, JobCard for the rest. */
export function JobOrTeam({ item, lang }: { item: Job | Job[]; lang: string }) {
  return Array.isArray(item) ? <TeamCard jobs={item} /> : <JobCard job={item} lang={lang} />;
}
