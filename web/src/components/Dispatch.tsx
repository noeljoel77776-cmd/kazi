"use client";

import { useEffect, useRef, useState } from "react";
import { useLiveConnected, useLiveEvent } from "@/lib/live";
import { api } from "@/lib/api";
import { useOffers } from "@/lib/offers";
import { tsh } from "@/lib/domain";
import { useT } from "@/lib/session";
import type { Offer } from "@/lib/types";
import { RequestCard } from "./RequestCard";
import { Avatar, Card } from "./ui";

/**
 * What the customer sees while dispatch is running: who the job is with right
 * now, how far away they are, and how long they have left to answer.
 *
 * The countdown runs locally off `seconds_remaining` so the number moves every
 * second without a request per tick; the parent re-polls the job for the truth.
 */
export function DispatchStatus({ jobId, onlyWhenOffered = false }: { jobId: string; onlyWhenOffered?: boolean }) {
  const t = useT();
  const [offer, setOffer] = useState<Offer | null>(null);
  const connected = useLiveConnected();
  const reload = useRef<() => void>(() => {});
  const [left, setLeft] = useState(0);
  const [attempts, setAttempts] = useState(0);

  useEffect(() => {
    let cancelled = false;
    const load = async () => {
      const next = await api.offer(jobId).catch(() => null);
      if (cancelled) return;
      setOffer(next);
      setLeft(next?.seconds_remaining ?? 0);
      if (next) setAttempts(next.rank + 1);
    };
    void load();
    reload.current = () => void load();
    // Slow while the socket is up: a worker answering is pushed as a job event.
    const poll = setInterval(() => void load(), connected ? 30000 : 5000);
    return () => {
      cancelled = true;
      clearInterval(poll);
    };
  }, [jobId, connected]);
  useLiveEvent(["job", "notification"], (e) => {
    if (e.data.job_id === jobId) reload.current();
  });

  useEffect(() => {
    if (left <= 0) return;
    const tick = setInterval(() => setLeft((s) => Math.max(0, s - 1)), 1000);
    return () => clearInterval(tick);
  }, [left]);

  if (onlyWhenOffered && !offer) return null;
  const direct = !!offer?.direct;
  const span = offer?.window_seconds || 45;
  const first = offer?.worker_name.split(" ")[0] ?? "";

  return (
    <Card className="p-5">
      <div className="flex items-center gap-3">
        <span className="relative flex h-3 w-3 flex-none">
          <span className="kz-pulse absolute inline-flex h-full w-full rounded-full bg-brand opacity-70" />
          <span className="relative inline-flex h-3 w-3 rounded-full bg-brand" />
        </span>
        <h2 className="font-display text-[18px] font-bold tracking-[-0.015em]">
          {direct
            ? t([`Waiting for ${first} to accept`, `Tunamsubiri ${first} akubali`] as const)
            : offer
              ? t(["Finding you someone", "Tunakutafutia mtu"] as const)
              : t(["Looking nearby", "Tunatafuta karibu"] as const)}
        </h2>
      </div>

      {offer ? (
        <>
          <div className="mt-4 flex items-center gap-3">
            <Avatar
              initials={offer.worker_name
                .split(" ")
                .slice(0, 2)
                .map((p) => p[0])
                .join("")}
              tone
            />
            <div className="min-w-0 flex-1">
              <p className="font-sans text-[15px] font-bold text-ink">
                {offer.worker_name}
              </p>
              <p className="mt-[2px] font-sans text-[12.5px] font-semibold text-ink2">
                {offer.distance_km} km · {offer.eta_minutes}{" "}
                {t(["min away", "dk mbali"] as const)} · {tsh(offer.quoted_price)}
              </p>
            </div>
            <div className="flex-none text-right">
              <p className="font-sans text-[20px] font-extrabold leading-none text-brand tabular-nums">
                {left >= 60 ? `${Math.floor(left / 60)}:${String(left % 60).padStart(2, "0")}` : `${left}s`}
              </p>
              <p className="mt-1 font-sans text-[10.5px] font-semibold text-ink3">
                {t(["to answer", "kujibu"] as const)}
              </p>
            </div>
          </div>

          <div className="mt-4 h-[6px] overflow-hidden rounded-full bg-surface2">
            <div
              className="h-full rounded-full bg-brand transition-[width] duration-1000 ease-linear"
              style={{ width: `${Math.min(100, (left / span) * 100)}%` }}
            />
          </div>

          <p className="mt-4 font-sans text-[12.5px] font-medium leading-[1.5] text-ink3">
            {direct
              ? t([
                  `We sent ${first} your request with the job, the area and the price. You'll get a notification the moment they answer.`,
                  `Tumemtumia ${first} ombi lako pamoja na kazi, eneo na bei. Utapata taarifa akijibu.`,
                ] as const)
              : attempts > 1
              ? t([
                  `Asked ${attempts} workers so far — we move on automatically if someone can't take it.`,
                  `Tumeuliza wafanyakazi ${attempts} — tunaendelea kiotomatiki mtu asipoweza.`,
                ] as const)
              : t([
                  "We asked the closest suitable worker first. If they can't take it, we move on automatically.",
                  "Tumemuuliza aliye karibu zaidi. Asipoweza, tunaendelea kiotomatiki.",
                ] as const)}
          </p>
        </>
      ) : (
        <p className="mt-3 font-sans text-[13.5px] font-medium leading-[1.6] text-ink2">
          {t([
            "Checking who is available around you right now.",
            "Tunaangalia nani yupo karibu nawe sasa hivi.",
          ] as const)}
        </p>
      )}
    </Card>
  );
}

/**
 * The worker's side: every request waiting on them, hire requests first.
 * Reads the app-wide poll, so answering here also clears the header badge and
 * the alert.
 */
export function OfferInbox({
  onChanged,
  idle,
}: {
  onChanged?: () => void;
  /** Shown when nothing is waiting; omit to render nothing instead. */
  idle?: React.ReactNode;
}) {
  const t = useT();
  const { offers } = useOffers();

  if (offers.length === 0) return idle ? <>{idle}</> : null;

  return (
    <section id="requests" className="flex scroll-mt-24 flex-col gap-4">
      <div className="flex items-center gap-3">
        <h2 className="font-display text-[21px] font-bold tracking-[-0.025em]">
          {t(["Requests for you", "Maombi kwako"] as const)}
        </h2>
        <span className="grid h-6 min-w-6 place-items-center rounded-full bg-danger px-2 font-sans text-[12px] font-extrabold text-on-danger">
          {offers.length}
        </span>
      </div>
      <div className="grid gap-4 lg:grid-cols-2">
        {offers.map((o) => (
          <RequestCard key={o.id} offer={o} onAnswered={onChanged} />
        ))}
      </div>
    </section>
  );
}
