"use client";

import { useEffect, useState } from "react";
import { api, ApiError } from "@/lib/api";
import { tsh } from "@/lib/domain";
import { useT } from "@/lib/session";
import type { Offer } from "@/lib/types";
import { Avatar, Card } from "./ui";

/**
 * What the customer sees while dispatch is running: who the job is with right
 * now, how far away they are, and how long they have left to answer.
 *
 * The countdown runs locally off `seconds_remaining` so the number moves every
 * second without a request per tick; the parent re-polls the job for the truth.
 */
export function DispatchStatus({ jobId }: { jobId: string }) {
  const t = useT();
  const [offer, setOffer] = useState<Offer | null>(null);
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
    const poll = setInterval(() => void load(), 5000);
    return () => {
      cancelled = true;
      clearInterval(poll);
    };
  }, [jobId]);

  useEffect(() => {
    if (left <= 0) return;
    const tick = setInterval(() => setLeft((s) => Math.max(0, s - 1)), 1000);
    return () => clearInterval(tick);
  }, [left]);

  return (
    <Card className="p-5">
      <div className="flex items-center gap-3">
        <span className="relative flex h-3 w-3 flex-none">
          <span className="kz-pulse absolute inline-flex h-full w-full rounded-full bg-brand opacity-70" />
          <span className="relative inline-flex h-3 w-3 rounded-full bg-brand" />
        </span>
        <h2 className="font-display text-[18px] font-bold tracking-[-0.015em]">
          {offer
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
                {left}s
              </p>
              <p className="mt-1 font-sans text-[10.5px] font-semibold text-ink3">
                {t(["to answer", "kujibu"] as const)}
              </p>
            </div>
          </div>

          <div className="mt-4 h-[6px] overflow-hidden rounded-full bg-surface2">
            <div
              className="h-full rounded-full bg-brand transition-[width] duration-1000 ease-linear"
              style={{ width: `${Math.min(100, (left / 45) * 100)}%` }}
            />
          </div>

          <p className="mt-4 font-sans text-[12.5px] font-medium leading-[1.5] text-ink3">
            {attempts > 1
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
 * The worker's side: an incoming job with a countdown, accept and decline.
 * Declining moves the job to the next candidate immediately.
 */
export function OfferInbox({ onChanged }: { onChanged?: () => void }) {
  const t = useT();
  const [offers, setOffers] = useState<Offer[]>([]);
  const [busy, setBusy] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);

  const load = async () => {
    const rows = await api.myOffers().catch(() => []);
    setOffers(rows);
  };

  useEffect(() => {
    void load();
    const poll = setInterval(() => void load(), 5000);
    return () => clearInterval(poll);
  }, []);

  if (offers.length === 0) return null;

  const act = async (jobId: string, accept: boolean) => {
    setBusy(jobId);
    setError(null);
    try {
      if (accept) await api.acceptOffer(jobId);
      else await api.declineOffer(jobId);
      await load();
      onChanged?.();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : "Could not respond");
      await load();
    } finally {
      setBusy(null);
    }
  };

  return (
    <section className="flex flex-col gap-3">
      <h2 className="font-display text-base font-bold">
        {t(["Job offers", "Ofa za kazi"] as const)}
      </h2>
      {error && (
        <p className="rounded-xl border border-danger bg-danger-soft p-3 font-sans text-[13px] font-semibold text-danger">
          {error}
        </p>
      )}
      {offers.map((o) => (
        <Card key={o.id} active className="p-4">
          <div className="flex items-baseline justify-between gap-3">
            <p className="font-sans text-[15px] font-bold text-ink">
              {tsh(o.quoted_price)}
            </p>
            <span className="rounded-full bg-accent-soft px-[10px] py-1 font-sans text-[11.5px] font-bold text-accent-ink tabular-nums">
              {o.seconds_remaining}s
            </span>
          </div>
          <p className="mt-1 font-sans text-[12.5px] font-semibold text-ink2">
            {o.distance_km} km · {o.eta_minutes}{" "}
            {t(["min away", "dk mbali"] as const)}
          </p>
          <div className="mt-3 flex gap-2">
            <button
              onClick={() => act(o.job_id, false)}
              disabled={busy === o.job_id}
              className="min-h-[44px] flex-1 rounded-xl border border-line bg-surface2 font-sans text-[13.5px] font-bold text-ink2"
            >
              {t(["Pass", "Pitisha"] as const)}
            </button>
            <button
              onClick={() => act(o.job_id, true)}
              disabled={busy === o.job_id}
              className="min-h-[44px] flex-[2] rounded-xl bg-brand font-sans text-[13.5px] font-bold text-brand-ink"
            >
              {t(["Accept job", "Kubali kazi"] as const)}
            </button>
          </div>
        </Card>
      ))}
    </section>
  );
}
