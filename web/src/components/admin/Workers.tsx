"use client";

import { useState } from "react";
import { admin, type AdminWorker } from "./adminApi";
import { PersonDrawer } from "./People";
import {
  Badge,
  ClearFilters,
  Empty,
  ErrorBox,
  Loading,
  Pager,
  Panel,
  Pick,
  Search,
  SectionHead,
  StatusBadge,
  Table,
  TD,
  useAction,
  useAsk,
  useLoad,
  Who,
  FilterBar,
} from "./kit";

const LIMIT = 25;
const LEVELS: [string, string][] = [
  ["none", "No badge"],
  ["account_verified", "Account verified"],
  ["identity_verified", "Identity verified"],
  ["skill_verified", "Skill verified"],
  ["trusted_worker", "Trusted worker"],
];

export function Workers() {
  const [q, setQ] = useState("");
  const [availability, setAvailability] = useState("");
  const [verification, setVerification] = useState("");
  const [service, setService] = useState("");
  const [offset, setOffset] = useState(0);
  const [person, setPerson] = useState<string | null>(null);
  const services = useLoad(() => admin.catalog(), []);
  const list = useLoad(
    () => admin.workers({ q, availability, verification, service, limit: LIMIT, offset }),
    [q, availability, verification, service, offset],
  );
  const { busy, run } = useAction();
  const { ask, dialog } = useAsk();

  const reset = <T,>(fn: (v: T) => void) => (v: T) => {
    setOffset(0);
    fn(v);
  };

  async function setLevel(w: AdminWorker, level: string) {
    const ok = await ask({
      title: `Set ${w.name}'s badge to "${LEVELS.find((l) => l[0] === level)?.[1]}"?`,
      body: "Customers see this badge on the worker's profile and it affects matching. The worker is told.",
      confirm: "Change badge",
    });
    if (ok) await run(w.id, () => admin.editWorker(w.id, { verification: level }), "Badge updated", list.reload);
  }

  async function offline(w: AdminWorker) {
    const ok = await ask({ title: `Take ${w.name} offline?`, body: "They stop receiving requests until they go available again.", confirm: "Set offline" });
    if (ok) await run(w.id, () => admin.editWorker(w.id, { availability: "offline" }), "Worker set offline", list.reload);
  }

  async function editHeadline(w: AdminWorker) {
    const text = await ask({ title: "Edit headline", body: `Current: "${w.headline}"`, confirm: "Save", reason: "New headline" });
    if (text) await run(w.id, () => admin.editWorker(w.id, { headline: text }), "Headline updated", list.reload);
  }

  return (
    <div>
      {dialog}
      <SectionHead
        title="Workers"
        subtitle="Everyone who takes jobs: badges, availability and performance."
        actions={<button className="kz-btn kz-btn-secondary kz-btn-sm" onClick={() => void admin.export("workers")}>Export CSV</button>}
      />
      <FilterBar>
        <Search value={q} onChange={reset(setQ)} placeholder="Search name, phone or headline" />
        <Pick label="Availability" value={availability} onChange={reset(setAvailability)} options={[["", "Any availability"], ["available", "Available"], ["busy", "On a job"], ["offline", "Offline"]]} />
        <Pick label="Badge" value={verification} onChange={reset(setVerification)} options={[["", "Any badge"], ...LEVELS]} />
        <Pick
          label="Service"
          value={service}
          onChange={reset(setService)}
          options={[["", "Any service"], ...((services.data ?? []).map((s) => [s.slug, s.name_en]) as [string, string][])]}
        />
        <ClearFilters
          active={[q, availability, verification, service].filter(Boolean).length}
          onClear={() => { setOffset(0); setQ(""); setAvailability(""); setVerification(""); setService(""); }}
        />
      </FilterBar>
      <Panel pad={false}>
        {list.error ? (
          <div className="p-5"><ErrorBox>{list.error}</ErrorBox></div>
        ) : !list.data ? (
          <Loading />
        ) : list.data.items.length === 0 ? (
          <Empty>No workers match.</Empty>
        ) : (
          <>
            <Table head={["Worker", "Services", "Rating", "Jobs", "Status", "Badge", "Actions"]}>
              {list.data.items.map((w) => (
                <tr key={w.id}>
                  <td className={TD}>
                    <button className="text-left" onClick={() => setPerson(w.user_id)}>
                      <Who name={w.name} sub={`${w.phone ?? ""} · ${w.headline}`} />
                    </button>
                  </td>
                  <td className={TD}>{w.skills.map((s) => s.name_en).join(", ") || "—"}</td>
                  <td className={`${TD} tabular-nums`}>{w.rating_count ? `★ ${w.rating.toFixed(1)} (${w.rating_count})` : "New"}</td>
                  <td className={`${TD} tabular-nums`}>{w.completed_jobs}</td>
                  <td className={TD}>
                    <div className="flex flex-col items-start gap-1">
                      <StatusBadge status={w.availability} />
                      {w.account_status !== "active" && <StatusBadge status={w.account_status} />}
                    </div>
                  </td>
                  <td className={TD}>
                    <select
                      aria-label={`Badge for ${w.name}`}
                      className="kz-input !h-9 !w-auto !py-0 text-[13px]"
                      value={w.verification ?? "none"}
                      disabled={busy === w.id}
                      onChange={(e) => void setLevel(w, e.target.value)}
                    >
                      {LEVELS.map(([v, t]) => <option key={v} value={v}>{t}</option>)}
                    </select>
                  </td>
                  <td className={TD}>
                    <div className="flex gap-1">
                      {w.availability === "available" && (
                        <button className="kz-btn kz-btn-secondary kz-btn-sm" disabled={busy === w.id} onClick={() => void offline(w)}>Set offline</button>
                      )}
                      <button className="kz-btn kz-btn-quiet kz-btn-sm" onClick={() => void editHeadline(w)}>Edit</button>
                    </div>
                  </td>
                </tr>
              ))}
            </Table>
            <Pager total={list.data.total} limit={LIMIT} offset={offset} onChange={setOffset} />
          </>
        )}
      </Panel>
      <p className="mt-3 font-sans text-[12.5px] text-ink3">
        Joined dates, prices and reviews are on each worker&apos;s account page — click a name. {list.data && <Badge>{list.data.total} workers</Badge>}
      </p>
      <PersonDrawer id={person} onClose={() => setPerson(null)} onChanged={() => void list.reload()} />
    </div>
  );
}
