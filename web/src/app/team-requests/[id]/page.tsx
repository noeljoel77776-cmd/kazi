"use client";

import Link from "next/link";
import { useParams } from "next/navigation";
import { useCallback, useEffect, useState } from "react";
import { api, ApiError } from "@/lib/api";
import { tsh } from "@/lib/domain";
import { useLiveEvent, useSynced } from "@/lib/live";
import { useSession, useT } from "@/lib/session";
import type { TeamRequest } from "@/lib/types";

/**
 * A customer's team request: places filling up, offers to hire per kind of
 * work, and each person hired linked to their own job.
 */
export default function TeamRequestPage() {
  const { id } = useParams<{ id: string }>();
  const t = useT();
  const { lang } = useSession();
  const sw = lang === "sw";
  const [team, setTeam] = useState<TeamRequest | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState<string | null>(null);

  const load = useCallback(async () => {
    try {
      setTeam(await api.teamRequest(id));
    } catch (e) {
      setError(e instanceof ApiError ? e.message : "Could not load the request");
    }
  }, [id]);
  useEffect(() => {
    void load();
  }, [load]);
  useLiveEvent(["bids", "job"], () => void load());
  useSynced(["jobs"], () => void load());

  async function act(key: string, fn: () => Promise<unknown>) {
    setBusy(key);
    setError(null);
    try {
      await fn();
      await load();
    } catch (e) {
      setError(e instanceof ApiError ? e.message : "Something went wrong");
    } finally {
      setBusy(null);
    }
  }

  if (!team) return error ? <p className="font-sans text-danger">{error}</p> : <div className="kz-shimmer h-60 rounded-3xl" />;

  return (
    <div className="mx-auto flex max-w-3xl flex-col gap-6">
      <div className="rounded-[26px] bg-brand-panel p-6 text-white">
        <p className="font-sans text-[13px] font-bold text-white/75">{t(["Team request", "Ombi la timu"] as const)} · {team.reference}</p>
        <h1 className="mt-1 font-display text-[28px] font-extrabold tracking-[-0.03em]">{team.title}</h1>
        <p className="mt-3 font-sans text-[16px] font-extrabold">
          {t([`${team.filled} of ${team.places} people hired`, `Watu ${team.filled} kati ya ${team.places} wameajiriwa`] as const)}
        </p>
        <div className="mt-2 h-2 overflow-hidden rounded-full bg-white/20">
          <div className="h-full rounded-full bg-white" style={{ width: `${(100 * team.filled) / Math.max(1, team.places)}%` }} />
        </div>
        <p className="mt-2 font-sans text-[13px] font-semibold text-white/80">
          {[team.open > 0 && t([`${team.open} places open`, `Nafasi ${team.open} wazi`] as const), team.address].filter(Boolean).join(" · ")}
        </p>
      </div>

      {error && <p role="alert" className="rounded-xl border border-danger bg-danger-soft p-3 font-sans text-[13px] font-semibold text-danger">{error}</p>}

      {team.roles.map((role) => (
        <section key={role.role} className="rounded-[22px] border border-line bg-surface p-5">
          <div className="flex items-baseline gap-3">
            <h2 className="flex-1 font-display text-[18px] font-bold text-ink">{role.task}</h2>
            <span className="font-sans text-[15px] font-extrabold text-ink2">{role.filled}/{role.places}</span>
          </div>
          <p className="font-sans text-[13px] text-ink3">
            {sw ? role.service_sw : role.service_en} · {tsh(role.budget_min)} – {tsh(role.budget_max)} {t(["each", "kila mmoja"] as const)}
          </p>

          {role.offers.length > 0 ? (
            <ul className="mt-4 flex flex-col gap-2">
              {role.offers.map((o) => (
                <li key={o.id} className="flex items-center gap-3 rounded-xl bg-surface2 px-4 py-3">
                  <span className="grid h-10 w-10 flex-none place-items-center rounded-full bg-brand-soft font-display text-[14px] font-extrabold text-brand">
                    {o.worker_initials}
                  </span>
                  <span className="min-w-0 flex-1">
                    <span className="block font-sans text-[14.5px] font-bold text-ink">{o.worker_name}</span>
                    <span className="block font-sans text-[12.5px] text-ink3">
                      ★ {o.worker_rating.toFixed(1)} · {o.worker_completed_jobs} {t(["jobs", "kazi"] as const)}
                    </span>
                  </span>
                  <button
                    disabled={busy !== null || role.filled >= role.places}
                    onClick={() => act(o.id, () => api.acceptBid(o.job_id, o.id))}
                    className="kz-btn kz-btn-primary kz-btn-sm"
                  >
                    {t([`Hire · ${tsh(o.current_amount ?? o.amount)}`, `Ajiri · ${tsh(o.current_amount ?? o.amount)}`] as const)}
                  </button>
                </li>
              ))}
            </ul>
          ) : (
            role.filled < role.places && (
              <p className="mt-4 font-sans text-[13.5px] text-ink3">
                {t(["Waiting for offers — nearby workers have been told.", "Tunasubiri bei — mafundi wa karibu wamearifiwa."] as const)}
              </p>
            )
          )}

          {role.slots.some((s) => s.worker) && (
            <ul className="mt-4 divide-y divide-line rounded-xl border border-line">
              {role.slots
                .filter((s) => s.worker)
                .map((s) => (
                  <li key={s.job_id}>
                    <Link href={`/jobs/${s.job_id}`} className="flex items-center gap-3 px-4 py-3 no-underline hover:bg-surface2 hover:no-underline">
                      <span className="min-w-0 flex-1 font-sans text-[14px] font-bold text-ink">{s.worker!.name}</span>
                      <span className="font-sans text-[12.5px] font-semibold capitalize text-brand">{s.status.replace(/_/g, " ")}</span>
                      {s.agreed_price != null && <span className="font-sans text-[13.5px] font-extrabold text-ink">{tsh(s.agreed_price)}</span>}
                    </Link>
                  </li>
                ))}
            </ul>
          )}
        </section>
      ))}

      {team.open > 0 && (
        <div className="text-center">
          <p className="font-sans text-[13px] font-bold text-ink3">{t(["Have enough people?", "Una watu wa kutosha?"] as const)}</p>
          <button
            disabled={busy !== null}
            onClick={() => {
              if (window.confirm(t(["Close the open places? People already hired keep their jobs.", "Funga nafasi zilizo wazi? Walioajiriwa wanabaki na kazi zao."] as const)))
                void act("close", () => api.closeTeamRequest(team.id));
            }}
            className="kz-btn kz-btn-secondary mt-2"
          >
            {t([`Close the ${team.open} open places`, `Funga nafasi ${team.open} zilizo wazi`] as const)}
          </button>
        </div>
      )}
    </div>
  );
}
