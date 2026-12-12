"use client";

import Link from "next/link";
import { Card } from "@/components/ui";
import { tsh } from "@/lib/domain";
import { serviceName, STATUS_LABEL, statusTone } from "@/lib/labels";
import { useT } from "@/lib/session";
import type { Job } from "@/lib/types";

/**
 * One job as a row: what it is, where, its status and its price.
 *
 * Lived in `app/page.tsx` and was imported across from `app/jobs/page.tsx`,
 * which Next rejects — a route module may only export route symbols.
 */
export function JobCard({ job, lang }: { job: Job; lang: string }) {
  const t = useT();
  const tone = statusTone(job.status);
  const toneClass = {
    brand: "bg-brand-soft text-brand",
    accent: "bg-accent-soft text-accent-ink",
    success: "bg-success-soft text-success",
    danger: "bg-danger-soft text-danger",
  }[tone];

  return (
    <Link href={`/jobs/${job.id}`} className="block no-underline hover:no-underline">
      <Card className="kz-lift p-5">
        <div className="flex items-start justify-between gap-3">
          <div className="min-w-0">
            <p className="font-sans text-[16px] font-bold tracking-[-0.01em] text-ink">{job.task}</p>
            <p className="mt-1 font-sans text-[12.5px] font-semibold text-ink2">
              {serviceName(job.service, lang)} · {job.address.line1}
            </p>
          </div>
          <span
            className={`flex-none rounded-full px-[10px] py-1 font-sans text-[11px] font-bold ${toneClass}`}
          >
            {t(STATUS_LABEL[job.status])}
          </span>
        </div>
        <div className="mt-4 flex items-baseline justify-between border-t border-line pt-3">
          <span className="font-sans text-[12px] font-semibold text-ink3">
            {job.reference}
          </span>
          <span className="font-display text-[17px] font-bold tracking-[-0.02em] text-ink">
            {job.agreed_price
              ? tsh(job.agreed_price)
              : `${tsh(job.budget_min)}–${job.budget_max.toLocaleString("en-US")}`}
          </span>
        </div>
      </Card>
    </Link>
  );
}
