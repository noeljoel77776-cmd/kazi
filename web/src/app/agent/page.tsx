"use client";

import { useCallback, useEffect, useState } from "react";
import { Card } from "@/components/ui";
import { api } from "@/lib/api";
import { useSession, useT } from "@/lib/session";
import type { Review } from "@/lib/types";

type Tab = "verifications" | "reviews" | "disputes" | "fraud";

export default function AgentPage() {
  const { isAgent } = useSession();
  const t = useT();
  const [tab, setTab] = useState<Tab>("verifications");
  const [verifications, setVerifications] = useState<Record<string, unknown>[]>([]);
  const [reviews, setReviews] = useState<Review[]>([]);
  const [disputes, setDisputes] = useState<Record<string, unknown>[]>([]);
  const [alerts, setAlerts] = useState<Record<string, unknown>[]>([]);

  const load = useCallback(async () => {
    const [v, r, d, f] = await Promise.all([
      api.verificationQueue().catch(() => []),
      api.flaggedReviews().catch(() => []),
      api.disputes().catch(() => []),
      api.fraudAlerts().catch(() => []),
    ]);
    setVerifications(v);
    setReviews(r);
    setDisputes(d);
    setAlerts(f);
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  if (!isAgent) {
    return (
      <p className="rounded-xl border border-danger bg-danger-soft p-4 font-sans text-sm font-semibold text-danger">
        {t(["This area is for agents only.", "Eneo hili ni la maafisa pekee."] as const)}
      </p>
    );
  }

  const tabs: { id: Tab; label: readonly [string, string]; count: number }[] = [
    { id: "verifications", label: ["Verifications", "Uthibitisho"], count: verifications.length },
    { id: "reviews", label: ["Flagged reviews", "Maoni yaliyowekwa alama"], count: reviews.length },
    { id: "disputes", label: ["Disputes", "Migogoro"], count: disputes.length },
    { id: "fraud", label: ["Fraud alerts", "Tahadhari za udanganyifu"], count: alerts.length },
  ];

  return (
    <div className="flex flex-col gap-4">
      <div>
        <h1 className="font-display text-2xl font-bold tracking-[-0.02em]">
          {t(["Trust & safety", "Usalama na uaminifu"] as const)}
        </h1>
        <p className="mt-1 font-sans text-[13px] font-medium text-ink2">
          {t([
            "Every decision here is made by a person. The classifier only sorts the queue.",
            "Kila uamuzi hapa hufanywa na mtu. Mfumo hupanga foleni tu.",
          ] as const)}
        </p>
      </div>

      <div className="kz-scroll flex gap-2 overflow-x-auto pb-1">
        {tabs.map((x) => (
          <button
            key={x.id}
            onClick={() => setTab(x.id)}
            className={`flex flex-none items-center gap-2 rounded-full px-4 py-2 font-sans text-[13px] font-bold ${
              tab === x.id ? "bg-ink text-bg" : "border border-line bg-surface2 text-ink2"
            }`}
          >
            {t(x.label)}
            {x.count > 0 && (
              <span className="rounded-full bg-accent px-[6px] py-[1px] font-sans text-[10px] font-extrabold text-accent-ink">
                {x.count}
              </span>
            )}
          </button>
        ))}
      </div>

      {tab === "verifications" && (
        <Queue empty={t(["Nothing waiting.", "Hakuna kinachosubiri."] as const)} rows={verifications}>
          {(v) => (
            <Card key={String(v.id)} className="p-4">
              <p className="font-sans text-[14px] font-bold text-ink">
                {String(v.level).replace(/_/g, " ")}
              </p>
              <p className="mt-1 font-sans text-[12.5px] font-medium text-ink2">
                {t(["Worker", "Mfanyakazi"] as const)} {String(v.worker_id).slice(0, 8)} ·{" "}
                {t(["submitted", "imewasilishwa"] as const)}{" "}
                {new Date(String(v.submitted_at)).toLocaleDateString()}
              </p>
              <p className="mt-2 font-sans text-[11.5px] font-medium text-ink3">
                {t([
                  "Documents open in secure storage — they are not shown here.",
                  "Nyaraka hufunguliwa kwenye hifadhi salama — hazionyeshwi hapa.",
                ] as const)}
              </p>
            </Card>
          )}
        </Queue>
      )}

      {tab === "reviews" && (
        <Queue empty={t(["No flagged reviews.", "Hakuna maoni yenye alama."] as const)} rows={reviews}>
          {(r) => (
            <Card key={r.id} className="p-4">
              <div className="flex items-baseline justify-between">
                <p className="font-sans text-[14px] font-bold text-ink">{r.author_name}</p>
                <span className="font-sans text-[12px] font-bold text-ink3">{r.rating}/5</span>
              </div>
              <p className="mt-2 font-sans text-[13px] font-medium leading-[1.55] text-ink2">
                &ldquo;{r.comment}&rdquo;
              </p>
              <div className="mt-3 flex gap-2">
                <button
                  onClick={async () => {
                    await api.moderateReview(r.id, "publish");
                    void load();
                  }}
                  className="min-h-[40px] flex-1 rounded-xl border border-line bg-surface2 font-sans text-[13px] font-bold text-ink"
                >
                  {t(["Publish", "Chapisha"] as const)}
                </button>
                <button
                  onClick={async () => {
                    await api.moderateReview(r.id, "hide");
                    void load();
                  }}
                  className="min-h-[40px] flex-1 rounded-xl bg-danger font-sans text-[13px] font-bold text-white"
                >
                  {t(["Hide", "Ficha"] as const)}
                </button>
              </div>
            </Card>
          )}
        </Queue>
      )}

      {tab === "disputes" && (
        <Queue empty={t(["No open disputes.", "Hakuna migogoro."] as const)} rows={disputes}>
          {(d) => (
            <Card key={String(d.id)} className="p-4">
              <p className="font-sans text-[14px] font-bold text-ink">
                {t(["Job", "Kazi"] as const)} {String(d.job_id).slice(0, 8)}
              </p>
              <p className="mt-1 font-sans text-[13px] font-medium text-ink2">{String(d.reason)}</p>
            </Card>
          )}
        </Queue>
      )}

      {tab === "fraud" && (
        <Queue empty={t(["No alerts.", "Hakuna tahadhari."] as const)} rows={alerts}>
          {(a) => (
            <Card key={String(a.id)} className="p-4">
              <div className="flex items-baseline justify-between">
                <p className="font-sans text-[14px] font-bold text-ink">
                  {t(["Risk score", "Alama ya hatari"] as const)}
                </p>
                <span className="rounded-full bg-danger-soft px-2 py-1 font-sans text-[12px] font-extrabold text-danger">
                  {Number(a.score).toFixed(2)}
                </span>
              </div>
              <ul className="mt-2">
                {(a.signals as string[]).map((s, i) => (
                  <li key={i} className="font-sans text-[12.5px] font-medium text-ink2">
                    · {s}
                  </li>
                ))}
              </ul>
            </Card>
          )}
        </Queue>
      )}
    </div>
  );
}

function Queue<T>({
  rows,
  empty,
  children,
}: {
  rows: T[];
  empty: string;
  children: (row: T) => React.ReactNode;
}) {
  if (rows.length === 0) {
    return (
      <p className="rounded-2xl border border-dashed border-line p-10 text-center font-sans text-sm font-semibold text-ink2">
        {empty}
      </p>
    );
  }
  return <div className="grid gap-3 sm:grid-cols-2">{rows.map(children)}</div>;
}
