"use client";

import { useEffect, useState } from "react";
import { Card } from "@/components/ui";
import { api, type AnalyticsShape } from "@/lib/api";
import { tsh } from "@/lib/domain";
import { STATUS_LABEL } from "@/lib/labels";
import { useSession, useT } from "@/lib/session";
import type { JobStatus, User } from "@/lib/types";

export default function AdminPage() {
  const { isAdmin } = useSession();
  const t = useT();
  const [stats, setStats] = useState<AnalyticsShape | null>(null);
  const [users, setUsers] = useState<User[]>([]);
  const [query, setQuery] = useState("");

  useEffect(() => {
    if (!isAdmin) return;
    void api.analytics().then(setStats).catch(() => {});
  }, [isAdmin]);

  useEffect(() => {
    if (!isAdmin) return;
    const timer = setTimeout(() => {
      void api.adminUsers(query || undefined).then(setUsers).catch(() => {});
    }, 250);
    return () => clearTimeout(timer);
  }, [isAdmin, query]);

  if (!isAdmin) {
    return (
      <p className="rounded-xl border border-danger bg-danger-soft p-4 font-sans text-sm font-semibold text-danger">
        {t(["This area is for administrators only.", "Eneo hili ni la wasimamizi pekee."] as const)}
      </p>
    );
  }

  return (
    <div className="flex flex-col gap-5">
      <h1 className="font-display text-2xl font-bold tracking-[-0.02em]">
        {t(["Admin", "Uongozi"] as const)}
      </h1>

      {stats && (
        <>
          <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
            <Metric label={t(["Users", "Watumiaji"] as const)} value={stats.users.toLocaleString()} />
            <Metric label={t(["Workers", "Wafanyakazi"] as const)} value={stats.workers.toLocaleString()} />
            <Metric label={t(["Jobs", "Kazi"] as const)} value={stats.jobs.total.toLocaleString()} />
            <Metric
              label={t(["Platform revenue", "Mapato ya jukwaa"] as const)}
              value={tsh(stats.platform_revenue)}
            />
          </div>

          <Card className="p-4">
            <h2 className="mb-3 font-display text-[15px] font-bold">
              {t(["Jobs by status", "Kazi kwa hali"] as const)}
            </h2>
            <div className="flex flex-col gap-2">
              {Object.entries(stats.jobs.by_status).map(([status, n]) => {
                const pct = stats.jobs.total ? (n / stats.jobs.total) * 100 : 0;
                return (
                  <div key={status}>
                    <div className="mb-1 flex items-baseline justify-between">
                      <span className="font-sans text-[12.5px] font-semibold text-ink2">
                        {t(STATUS_LABEL[status as JobStatus] ?? ([status, status] as const))}
                      </span>
                      <span className="font-sans text-[12.5px] font-extrabold text-ink">{n}</span>
                    </div>
                    <div className="h-[6px] overflow-hidden rounded-[3px] bg-surface2">
                      <div className="h-full rounded-[3px] bg-brand" style={{ width: `${pct}%` }} />
                    </div>
                  </div>
                );
              })}
            </div>
          </Card>

          <Card className="p-4">
            <div className="flex items-baseline justify-between">
              <h2 className="font-display text-[15px] font-bold">
                {t(["Gross marketplace value", "Thamani ya soko"] as const)}
              </h2>
              <span className="font-sans text-[22px] font-extrabold tracking-[-0.02em] text-brand">
                {tsh(stats.gmv)}
              </span>
            </div>
          </Card>
        </>
      )}

      <section>
        <h2 className="mb-2 font-display text-[15px] font-bold">
          {t(["Users", "Watumiaji"] as const)}
        </h2>
        <input
          value={query}
          onChange={(e) => setQuery(e.target.value)}
          placeholder={t(["Search by name or phone", "Tafuta kwa jina au namba"] as const)}
          className="mb-3 min-h-[48px] w-full rounded-xl border-[1.5px] border-line bg-surface px-4 font-sans text-[15px] outline-none focus:border-brand"
        />
        <Card className="overflow-hidden">
          {users.slice(0, 25).map((u, i) => (
            <div
              key={u.id}
              className={`flex items-center gap-3 px-4 py-3 ${i < Math.min(users.length, 25) - 1 ? "border-b border-line" : ""}`}
            >
              <span className="grid h-9 w-9 flex-none place-items-center rounded-xl bg-surface2 font-display text-[13px] font-extrabold text-ink2">
                {u.initials}
              </span>
              <div className="min-w-0 flex-1">
                <p className="truncate font-sans text-[13.5px] font-bold text-ink">{u.full_name}</p>
                <p className="font-sans text-[12px] font-medium text-ink2">{u.phone}</p>
              </div>
              <span className="font-sans text-[11px] font-semibold text-ink3">
                {u.roles.join(", ")}
              </span>
            </div>
          ))}
          {users.length === 0 && (
            <p className="p-4 font-sans text-sm text-ink3">
              {t(["No users match.", "Hakuna anayelingana."] as const)}
            </p>
          )}
        </Card>
      </section>
    </div>
  );
}

function Metric({ label, value }: { label: string; value: string }) {
  return (
    <Card className="p-4">
      <p className="font-sans text-[22px] font-extrabold leading-none tracking-[-0.02em] text-ink">
        {value}
      </p>
      <p className="mt-2 font-sans text-[11.5px] font-semibold text-ink3">{label}</p>
    </Card>
  );
}
