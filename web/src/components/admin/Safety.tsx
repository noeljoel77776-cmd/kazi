"use client";

import Link from "next/link";
import { useEffect, useMemo, useState } from "react";
import { DirectionsMenu } from "@/components/Directions";
import { KaziMap } from "@/components/KaziMap";
import { useLiveEvent } from "@/lib/live";
import { useSession } from "@/lib/session";
import { safety, type ActiveJob, type SafetyAlert, type SafetyPerson } from "./adminApi";
import { ago, Badge, Empty, ErrorBox, label, Loading, Pick, SectionHead, StatusBadge, useAction, useAsk, useLoad } from "./kit";

const DAR = { lat: -6.7924, lng: 39.2083 };

/** The middle of what is on the map, so it opens on the workers, not on the city. */
function centre(points: { lat: number; lng: number }[]) {
  if (!points.length) return DAR;
  return {
    lat: points.reduce((n, p) => n + p.lat, 0) / points.length,
    lng: points.reduce((n, p) => n + p.lng, 0) / points.length,
  };
}

/**
 * The safety desk: live SOS alerts first, then every job under way, then the
 * reports that are about someone's safety. Refreshes the moment an alert is
 * raised, taken on or closed, and every 20 seconds besides.
 */
export function Safety({ onPerson }: { onPerson?: (id: string) => void }) {
  const [view, setView] = useState<"open" | "closed">("open");
  const desk = useLoad(() => safety.desk(view), [view]);
  const { busy, run } = useAction();
  const { ask, dialog } = useAsk();

  useLiveEvent(["safety"], () => void desk.reload());
  useEffect(() => {
    const id = setInterval(() => void desk.reload(), 20_000);
    return () => clearInterval(id);
  }, [desk]);

  const d = desk.data;
  const open = d?.alerts.filter((a) => a.status === "open") ?? [];
  const handling = d?.alerts.filter((a) => a.status === "under_review") ?? [];

  async function resolve(a: SafetyAlert) {
    const note = await ask({
      title: "Resolve this alert?",
      body: "Write what happened and what was done. It stays on the record.",
      confirm: "Resolve",
      reason: "What happened, and what you did",
    });
    if (note) await run(a.id, () => safety.resolve(a.id, note), "Alert resolved", desk.reload);
  }

  return (
    <div>
      {dialog}
      <SectionHead
        title="Safety"
        subtitle="SOS alerts from people on a job, every job under way right now, and reports about someone's safety. Take an alert on, call both people, and write down what happened."
        actions={<Pick label="Alerts" value={view} onChange={setView} options={[["open", "Open alerts"], ["closed", "Closed alerts"]]} />}
      />

      {desk.error && <ErrorBox>{desk.error}</ErrorBox>}
      {!d && !desk.error && <Loading />}

      {d && (
        <>
          <div className="mb-6 grid grid-cols-2 gap-3 md:grid-cols-4">
            <Count n={open.length} label="SOS waiting" tone={open.length ? "danger" : "ok"} />
            <Count n={handling.length} label="Being handled" tone={handling.length ? "warn" : "ok"} />
            <Count n={d.counts.active_jobs} label="Jobs under way" />
            <Count n={d.counts.late_jobs} label="Workers running late" tone={d.counts.late_jobs ? "warn" : "ok"} />
          </div>

          <h2 className="mb-3 font-display text-[18px] font-bold tracking-[-0.02em] text-ink">
            {view === "open" ? "SOS alerts" : "Closed alerts"}
          </h2>
          {d.alerts.length === 0 ? (
            <Empty>{view === "open" ? "No one has asked for help. Alerts appear here the moment they are raised." : "No closed alerts."}</Empty>
          ) : (
            <div className="grid gap-4 xl:grid-cols-2">
              {[...open, ...handling, ...d.alerts.filter((a) => !["open", "under_review"].includes(a.status))].map((a) => (
                <AlertCard
                  key={a.id}
                  alert={a}
                  busy={busy === a.id}
                  onTake={() => run(a.id, () => safety.acknowledge(a.id), "You are handling this alert", desk.reload)}
                  onResolve={() => resolve(a)}
                  onPerson={onPerson}
                />
              ))}
            </div>
          )}

          <ActiveJobs jobs={d.active_jobs} onPerson={onPerson} />

          <h2 className="mb-3 mt-10 font-display text-[18px] font-bold tracking-[-0.02em] text-ink">Safety reports</h2>
          {d.reports.length === 0 ? (
            <Empty>No open reports about anyone&apos;s safety.</Empty>
          ) : (
            <div className="grid gap-3">
              {d.reports.map((r) => (
                <article key={r.id} className="rounded-2xl border border-line bg-surface p-5 shadow-[var(--shadowSm)]">
                  <div className="flex flex-wrap items-center gap-2">
                    <StatusBadge status={r.status} />
                    <Badge tone="danger">{label(r.category)}</Badge>
                    <span className="ml-auto font-sans text-[12.5px] text-ink3">{ago(r.created_at)}</span>
                  </div>
                  <p className="mt-3 font-sans text-[14.5px] text-ink">&ldquo;{r.body}&rdquo;</p>
                  <div className="mt-3 flex flex-wrap gap-6">
                    <PersonLine title="Reported by" p={r.raised_by} onPerson={onPerson} />
                    <PersonLine title="About" p={r.other} onPerson={onPerson} />
                  </div>
                  <p className="mt-3 font-sans text-[12.5px] text-ink3">Decide it under Trust &amp; safety → Reports.</p>
                </article>
              ))}
            </div>
          )}
        </>
      )}
    </div>
  );
}

function Count({ n, label: l, tone = "plain" }: { n: number; label: string; tone?: "danger" | "warn" | "ok" | "plain" }) {
  const cls =
    tone === "danger"
      ? "border-danger bg-danger-soft text-danger"
      : tone === "warn"
        ? "border-line bg-accent-soft text-accent-ink"
        : "border-line bg-surface text-ink";
  return (
    <div className={`rounded-2xl border p-4 ${cls}`}>
      <p className="font-display text-[28px] font-extrabold leading-none tabular-nums">{n}</p>
      <p className="mt-1 font-sans text-[13px] font-bold opacity-80">{l}</p>
    </div>
  );
}

function PersonLine({ title, p, onPerson }: { title: string; p: SafetyPerson | null; onPerson?: (id: string) => void }) {
  if (!p) return null;
  return (
    <div className="min-w-0">
      <p className="font-sans text-[11.5px] font-bold uppercase tracking-[0.06em] text-ink3">
        {title}
        {p.role ? ` · ${p.role}` : ""}
      </p>
      <div className="mt-1 flex items-center gap-3">
        <div className="min-w-0 flex-1">
          <button disabled={!onPerson} onClick={() => onPerson?.(p.id)} className="block max-w-full truncate text-left font-sans text-[14.5px] font-bold text-ink hover:underline">
            {p.name}
          </button>
          {p.phone && <p className="font-sans text-[12.5px] tabular-nums text-ink3">{p.phone}</p>}
        </div>
        {p.phone && (
          <a
            href={`tel:${p.phone}`}
            aria-label={`Call ${p.name} on ${p.phone}`}
            className="inline-flex flex-none items-center gap-1.5 rounded-full bg-brand px-4 py-[7px] font-sans text-[13px] font-bold text-brand-ink no-underline hover:no-underline"
          >
            <svg viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden>
              <path d="M6.6 10.8a15.1 15.1 0 0 0 6.6 6.6l2.2-2.2c.3-.3.7-.4 1-.2 1.1.4 2.3.6 3.6.6.6 0 1 .4 1 1V20c0 .6-.4 1-1 1A17 17 0 0 1 3 4c0-.6.4-1 1-1h3.5c.6 0 1 .4 1 1 0 1.3.2 2.5.6 3.6.1.3 0 .7-.2 1l-2.3 2.2z" />
            </svg>
            Call
          </a>
        )}
      </div>
    </div>
  );
}

function AlertCard({
  alert: a,
  busy,
  onTake,
  onResolve,
  onPerson,
}: {
  alert: SafetyAlert;
  busy: boolean;
  onTake: () => void;
  onResolve: () => void;
  onPerson?: (id: string) => void;
}) {
  const { theme } = useSession();
  const open = a.status === "open";
  const handling = a.status === "under_review";
  const where = a.lat != null && a.lng != null ? { lat: a.lat, lng: a.lng } : null;
  const points = [
    ...(where ? [{ id: `${a.id}-sos`, lat: where.lat, lng: where.lng, label: "SOS", initial: "!", focused: true }] : []),
    ...(a.job?.lat != null && a.job?.lng != null ? [{ id: `${a.id}-job`, lat: a.job.lat, lng: a.job.lng, label: "Job", initial: "J" }] : []),
  ];
  // What they wrote, without the location line the server added for reading.
  const note = a.body.split(" Where: ")[1]?.split(" Note: ")[1] ?? null;

  return (
    <article
      className={`overflow-hidden rounded-2xl border bg-surface shadow-[var(--shadowSm)] ${open ? "border-danger ring-2 ring-danger/25" : "border-line"}`}
    >
      <div className={`flex items-center gap-3 px-5 py-3 ${open ? "bg-danger text-on-danger" : handling ? "bg-accent-soft text-accent-ink" : "bg-surface2 text-ink2"}`}>
        {open && <span className="h-2.5 w-2.5 animate-pulse rounded-full bg-white" aria-hidden />}
        <p className="font-sans text-[13px] font-extrabold uppercase tracking-[0.06em]">
          {open ? "SOS — needs someone now" : handling ? `Being handled${a.handler ? ` by ${a.handler.name}` : ""}` : label(a.status)}
        </p>
        <span className="ml-auto font-sans text-[12.5px] font-semibold opacity-90">{ago(a.created_at)}</span>
      </div>

      <div className="grid gap-4 p-5 md:grid-cols-[minmax(0,1fr)_220px]">
        <div className="min-w-0 space-y-4">
          <PersonLine title="Raised by" p={a.raised_by} onPerson={onPerson} />
          <PersonLine title="Other person on the job" p={a.other} onPerson={onPerson} />
          {a.job && (
            <div>
              <p className="font-sans text-[11.5px] font-bold uppercase tracking-[0.06em] text-ink3">Job</p>
              <p className="mt-1 font-sans text-[14px] text-ink">
                <span className="font-bold">{a.job.task}</span> · {a.job.reference} · {label(a.job.status)}
              </p>
              {a.job.address && <p className="font-sans text-[13px] text-ink2">{a.job.address}</p>}
            </div>
          )}
          {note && (
            <p className="rounded-xl bg-surface2 px-3 py-2 font-sans text-[14px] text-ink">&ldquo;{note}&rdquo;</p>
          )}
          {!where && <p className="font-sans text-[13px] font-semibold text-accent-ink">Their phone did not share a location — use the job address.</p>}
        </div>
        {points.length > 0 && (
          <div className="self-start overflow-hidden rounded-xl border border-line">
            <KaziMap theme={theme === "dark" ? "dark" : "light"} home={where ?? { lat: a.job!.lat!, lng: a.job!.lng! }} points={points} height={220} fitPoints hideHome />
          </div>
        )}
      </div>

      {(open || handling) && (
        <div className="flex flex-wrap items-center gap-2 border-t border-line px-5 py-3">
          {open && (
            <button disabled={busy} onClick={onTake} className="kz-btn kz-btn-primary !bg-danger !text-on-danger">
              I&apos;m handling this
            </button>
          )}
          {handling && (
            <button disabled={busy} onClick={onResolve} className="kz-btn kz-btn-primary">
              Resolve with a note
            </button>
          )}
          {where ? (
            <DirectionsMenu lat={where.lat} lng={where.lng} tone="quiet" label="Directions to them" />
          ) : a.job?.lat != null && a.job?.lng != null ? (
            <DirectionsMenu lat={a.job.lat} lng={a.job.lng} tone="quiet" label="Directions to the job" />
          ) : null}
          <span className="ml-auto font-sans text-[12.5px] text-ink3">Emergency services: 112</span>
        </div>
      )}
    </article>
  );
}

function ActiveJobs({ jobs, onPerson }: { jobs: ActiveJob[]; onPerson?: (id: string) => void }) {
  const { theme } = useSession();
  const [focus, setFocus] = useState<string | null>(null);
  const [onlyLate, setOnlyLate] = useState(false);
  const shown = onlyLate ? jobs.filter((j) => j.late) : jobs;
  const points = useMemo(
    () =>
      shown
        .filter((j) => (j.worker_lat ?? j.lat) != null)
        .map((j) => ({
          id: j.id,
          lat: (j.worker_lat ?? j.lat)!,
          lng: (j.worker_lng ?? j.lng)!,
          label: j.worker?.name.split(" ")[0] ?? j.reference,
          initial: j.worker?.initials?.[0] ?? "J",
          focused: j.id === focus,
        })),
    [shown, focus],
  );

  return (
    <section className="mt-10">
      <div className="mb-3 flex flex-wrap items-center gap-3">
        <h2 className="font-display text-[18px] font-bold tracking-[-0.02em] text-ink">Jobs under way</h2>
        <label className="ml-auto flex items-center gap-2 font-sans text-[13px] font-semibold text-ink2">
          <input type="checkbox" checked={onlyLate} onChange={(e) => setOnlyLate(e.target.checked)} />
          Only workers running late
        </label>
      </div>
      {shown.length === 0 ? (
        <Empty>{onlyLate ? "Nobody is running late." : "No jobs are under way right now."}</Empty>
      ) : (
        <div className="grid gap-4 xl:grid-cols-[minmax(0,1fr)_420px]">
          <div className="overflow-hidden rounded-2xl border border-line bg-surface">
            <ul className="divide-y divide-line">
              {shown.map((j) => (
                <li key={j.id}>
                  <button onClick={() => setFocus(j.id)} className={`block w-full px-4 py-3 text-left hover:bg-surface2 ${focus === j.id ? "bg-surface2" : ""}`}>
                    <div className="flex flex-wrap items-center gap-2">
                      <span className="font-sans text-[14px] font-bold text-ink">{j.task}</span>
                      <span className="font-sans text-[12.5px] text-ink3">{j.reference}</span>
                      <StatusBadge status={j.status} />
                      {j.late && <Badge tone="danger">Late</Badge>}
                      <span className="ml-auto font-sans text-[12px] text-ink3">
                        {j.worker_seen_minutes == null
                          ? "No live location"
                          : j.worker_seen_minutes <= 1
                            ? "Location live"
                            : `Location ${j.worker_seen_minutes} min old`}
                      </span>
                    </div>
                    <div className="mt-2 flex flex-wrap gap-x-6 gap-y-1 font-sans text-[13px] text-ink2">
                      <span>
                        Worker:{" "}
                        <PersonLink p={j.worker} onPerson={onPerson} />
                      </span>
                      <span>
                        Customer:{" "}
                        <PersonLink p={j.customer} onPerson={onPerson} />
                      </span>
                      {j.address && <span className="text-ink3">{j.address}</span>}
                    </div>
                  </button>
                </li>
              ))}
            </ul>
          </div>
          <div className="overflow-hidden rounded-2xl border border-line xl:sticky xl:top-[100px] xl:self-start">
            <KaziMap theme={theme === "dark" ? "dark" : "light"} home={centre(points)} points={points} onPick={setFocus} height={420} fitPoints hideHome />
          </div>
        </div>
      )}
    </section>
  );
}

function PersonLink({ p, onPerson }: { p: SafetyPerson | null; onPerson?: (id: string) => void }) {
  if (!p) return <span className="text-ink3">—</span>;
  return (
    <>
      <span
        role="link"
        tabIndex={0}
        onClick={(e) => {
          e.stopPropagation();
          onPerson?.(p.id);
        }}
        className="font-semibold text-ink hover:underline"
      >
        {p.name}
      </span>
      {p.phone && (
        <Link
          href={`tel:${p.phone}`}
          onClick={(e) => e.stopPropagation()}
          className="ml-2 font-semibold text-brand"
        >
          {p.phone}
        </Link>
      )}
    </>
  );
}
