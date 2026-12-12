"use client";

import { useState } from "react";
import { mediaSrc } from "@/lib/api";
import { tsh } from "@/lib/domain";
import { useSession } from "@/lib/session";
import { admin, type AdminUser } from "./adminApi";
import {
  ago,
  Badge,
  ClearFilters,
  PERIODS,
  Drawer,
  Empty,
  ErrorBox,
  Field,
  label,
  Loading,
  Pager,
  Panel,
  Pick,
  Search,
  SectionHead,
  Stat,
  StatusBadge,
  Table,
  TD,
  useAction,
  useAsk,
  useLoad,
  when,
  Who,
  FilterBar,
} from "./kit";

const LIMIT = 25;
const ROLES = ["customer", "worker", "agent", "admin"] as const;

export function People({ initialQuery = "", open }: { initialQuery?: string; open?: string }) {
  const [q, setQ] = useState(initialQuery);
  const [role, setRole] = useState("");
  const [account, setAccount] = useState("");
  const [identity, setIdentity] = useState("");
  const [days, setDays] = useState("");
  const [offset, setOffset] = useState(0);
  const [selected, setSelected] = useState<string | null>(open ?? null);
  const list = useLoad(() => admin.people({ q, role, account, identity, days, limit: LIMIT, offset }), [q, role, account, identity, days, offset]);

  const reset = <T,>(fn: (v: T) => void) => (v: T) => {
    setOffset(0);
    fn(v);
  };

  return (
    <div>
      <SectionHead
        title="Users"
        subtitle="Find anyone by name, phone or email. Open an account to see everything about it and act on it."
        actions={
          <button className="kz-btn kz-btn-secondary kz-btn-sm" onClick={() => void admin.export("users")}>
            Export CSV
          </button>
        }
      />
      <FilterBar>
        <Search value={q} onChange={reset(setQ)} placeholder="Search name, phone or email" />
        <Pick label="Role" value={role} onChange={reset(setRole)} options={[["", "Any role"], ["customer", "Customers"], ["worker", "Workers"], ["agent", "Agents"], ["admin", "Admins"]]} />
        <Pick label="Account" value={account} onChange={reset(setAccount)} options={[["", "Open accounts"], ["active", "Active"], ["suspended", "Suspended"], ["deleted", "Closed"]]} />
        <Pick
          label="Verification"
          value={identity}
          onChange={reset(setIdentity)}
          options={[["", "Any verification"], ["approved", "Verified"], ["pending", "Waiting for review"], ["rejected", "Rejected"], ["unsubmitted", "Not submitted"]]}
        />
        <Pick label="Joined" value={days} onChange={reset(setDays)} options={PERIODS.map(([v, t]) => [v, v ? `Joined ${t.toLowerCase()}` : "Joined any time"] as [string, string])} />
        <ClearFilters
          active={[q, role, account, identity, days].filter(Boolean).length}
          onClear={() => { setOffset(0); setQ(""); setRole(""); setAccount(""); setIdentity(""); setDays(""); }}
        />
      </FilterBar>

      <Panel pad={false}>
        {list.error ? (
          <div className="p-5"><ErrorBox>{list.error}</ErrorBox></div>
        ) : !list.data ? (
          <Loading />
        ) : list.data.items.length === 0 ? (
          <Empty>No accounts match.</Empty>
        ) : (
          <>
            <Table head={["Person", "Roles", "Account", "Verification", "Jobs", "Joined", ""]}>
              {list.data.items.map((u) => (
                <tr key={u.id} className="cursor-pointer hover:bg-surface2/60" onClick={() => setSelected(u.id)}>
                  <td className={TD}>
                    <Who name={u.full_name} sub={u.phone ?? u.email} />
                  </td>
                  <td className={TD}>
                    <div className="flex flex-wrap gap-1">
                      {u.roles.map((r) => (
                        <Badge key={r} tone={r === "admin" ? "danger" : r === "agent" ? "info" : r === "worker" ? "brand" : "neutral"}>
                          {r}
                        </Badge>
                      ))}
                    </div>
                  </td>
                  <td className={TD}><StatusBadge status={u.status} /></td>
                  <td className={TD}><StatusBadge status={u.identity_status} /></td>
                  <td className={`${TD} tabular-nums`}>{u.jobs_posted + u.jobs_worked}</td>
                  <td className={TD}>{ago(u.created_at)}</td>
                  <td className={TD}>
                    <button className="kz-btn kz-btn-secondary kz-btn-sm" onClick={(e) => { e.stopPropagation(); setSelected(u.id); }}>
                      Open
                    </button>
                  </td>
                </tr>
              ))}
            </Table>
            <Pager total={list.data.total} limit={LIMIT} offset={offset} onChange={setOffset} />
          </>
        )}
      </Panel>

      <PersonDrawer id={selected} onClose={() => setSelected(null)} onChanged={() => void list.reload()} />
    </div>
  );
}

export function PersonDrawer({ id, onClose, onChanged }: { id: string | null; onClose: () => void; onChanged?: () => void }) {
  const { user: me } = useSession();
  const detail = useLoad(() => (id ? admin.person(id) : Promise.resolve(null)), [id]);
  const { busy, run } = useAction();
  const { ask, dialog } = useAsk();
  const [editing, setEditing] = useState(false);
  const [name, setName] = useState("");
  const [email, setEmail] = useState("");
  const [msg, setMsg] = useState({ title: "", body: "", sms: false });

  const d = detail.data;
  const u = d?.user;
  const refresh = async () => {
    await detail.reload();
    onChanged?.();
  };

  async function suspend(target: AdminUser) {
    const reason = await ask({
      title: `Suspend ${target.full_name}?`,
      body: "They are signed out everywhere, taken offline if they work, and told why by SMS and in the app.",
      confirm: "Suspend account",
      danger: true,
      reason: true,
    });
    if (reason) await run("suspend", () => admin.suspend(target.id, reason), "Account suspended", refresh);
  }

  async function revoke(target: AdminUser) {
    const reason = await ask({
      title: "Send back to registration?",
      body: "They lose verified status and must submit a document and home location again before they can hire or work.",
      confirm: "Revoke verification",
      danger: true,
      reason: "What needs fixing (they will see this)",
    });
    if (reason) await run("revoke", () => admin.revokeVerification(target.id, reason), "Verification revoked", refresh);
  }

  async function close(target: AdminUser) {
    const ok = await ask({
      title: `Close ${target.full_name}'s account?`,
      body: "Their name, phone and email are erased and they are signed out. Jobs and payments keep their history. This cannot be undone.",
      confirm: "Close account",
      danger: true,
    });
    if (ok) await run("close", () => admin.closeAccount(target.id), "Account closed", refresh);
  }

  async function toggleRole(target: AdminUser, role: string) {
    const has = target.roles.includes(role);
    const staffRole = role === "admin" || role === "agent";
    const isStaffNow = target.roles.some((r) => r === "admin" || r === "agent");
    if (target.id === me?.id && role === "admin" && has) return;

    let next: string[];
    if (has) {
      next = target.roles.filter((r) => r !== role);
      // Losing the last staff role makes them an ordinary customer again.
      if (staffRole && !next.some((r) => r === "admin" || r === "agent")) next = ["customer"];
    } else if (staffRole) {
      // Staff run KAZI and never hire or work: a staff role replaces customer and worker.
      next = [...target.roles.filter((r) => r === "admin" || r === "agent"), role];
    } else {
      if (isStaffNow) {
        await ask({
          title: "Staff can't hire or work",
          body: "Administrators and agents run KAZI, so they cannot also be customers or workers. Remove their staff roles first.",
          confirm: "OK",
        });
        return;
      }
      next = [...target.roles, role];
    }
    if (next.length === 0) return;

    if (staffRole || (has && !staffRole)) {
      const ok = await ask({
        title: has
          ? `Remove ${role} ${staffRole ? "rights" : "role"}?`
          : `Make ${target.full_name} ${role === "admin" ? "an administrator" : "an agent"}?`,
        body:
          !has && staffRole
            ? `They stop being a customer${target.roles.includes("worker") ? " and a worker (taken offline)" : ""} — staff cannot hire or work on KAZI.${role === "admin" ? " Administrators can do everything in this console, including money and staff." : ""}`
            : undefined,
        confirm: has ? "Remove" : "Grant",
        danger: has,
      });
      if (!ok) return;
    }
    await run("roles", () => admin.setRoles(target.id, [...new Set(next)]), "Roles updated", refresh);
  }

  return (
    <Drawer open={!!id} onClose={onClose} title={u ? u.full_name : "Account"} wide>
      {dialog}
      {detail.error && <ErrorBox>{detail.error}</ErrorBox>}
      {!d || !u ? (
        <Loading />
      ) : (
        <div className="flex flex-col gap-5">
          {/* Summary */}
          <div className="flex flex-wrap items-center gap-3">
            <span className="grid h-14 w-14 place-items-center rounded-2xl bg-brand-soft font-display text-[18px] font-extrabold text-brand">{u.initials}</span>
            <div className="min-w-0 flex-1">
              <p className="font-sans text-[14px] font-semibold text-ink2">{u.phone ?? "No phone"} · {u.email ?? "No email"}</p>
              <div className="mt-1 flex flex-wrap gap-1">
                <StatusBadge status={u.status} />
                <StatusBadge status={u.identity_status} />
                {u.intent && <Badge tone="info">Registered to {u.intent}</Badge>}
                <Badge>Joined {ago(u.created_at)}</Badge>
              </div>
              {u.suspended_reason && <p className="mt-2 font-sans text-[13px] font-semibold text-danger">Suspended: {u.suspended_reason}</p>}
              {u.identity_note && u.identity_status === "rejected" && (
                <p className="mt-1 font-sans text-[13px] font-semibold text-accent-ink">Registration note: {u.identity_note}</p>
              )}
            </div>
          </div>

          <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
            <Stat label="Jobs posted" value={u.jobs_posted} />
            <Stat label="Spent" value={tsh(d.spent)} />
            <Stat label="Earned" value={tsh(d.earned)} />
            <Stat label="Reports against" value={d.complaints} tone={d.complaints ? "danger" : undefined} />
          </div>

          {/* Actions */}
          {u.status === "deleted" ? (
            // A closed account is a record, not a person to act on: no edits,
            // roles or messages for someone who is no longer there.
            <div className="rounded-2xl border border-line bg-surface2 px-4 py-3 font-sans text-[13.5px] text-ink2">
              This account was closed. Its name and contact details were removed; its jobs and history are kept below for the record.
            </div>
          ) : (
          <>
          <Panel title="Actions">
            <div className="flex flex-wrap gap-2">
              {u.status === "suspended" ? (
                <button className="kz-btn kz-btn-primary kz-btn-sm" disabled={busy !== null} onClick={() => void run("reinstate", () => admin.reinstate(u.id), "Account restored", refresh)}>
                  Reinstate
                </button>
              ) : (
                u.id !== me?.id && (
                  <button className="kz-btn kz-btn-secondary kz-btn-sm !text-danger" disabled={busy !== null} onClick={() => void suspend(u)}>
                    Suspend
                  </button>
                )
              )}
              {u.identity_status === "approved" && !u.roles.some((r) => r === "admin" || r === "agent") && (
                <button className="kz-btn kz-btn-secondary kz-btn-sm" disabled={busy !== null} onClick={() => void revoke(u)}>
                  Revoke verification
                </button>
              )}
              <button
                className="kz-btn kz-btn-secondary kz-btn-sm"
                disabled={busy !== null}
                onClick={() =>
                  void run("signout", async () => {
                    const r = await admin.signOut(u.id);
                    return r;
                  }, `Signed out of ${d.active_sessions} session${d.active_sessions === 1 ? "" : "s"}`, refresh)
                }
              >
                Sign out everywhere ({d.active_sessions})
              </button>
              <button
                className="kz-btn kz-btn-secondary kz-btn-sm"
                onClick={() => {
                  setName(u.full_name);
                  setEmail(u.email ?? "");
                  setEditing((v) => !v);
                }}
              >
                Edit details
              </button>
              {u.id !== me?.id && (
                <button className="kz-btn kz-btn-quiet kz-btn-sm !text-danger" disabled={busy !== null} onClick={() => void close(u)}>
                  Close account
                </button>
              )}
            </div>

            {editing && (
              <form
                className="mt-4 grid gap-3 sm:grid-cols-2"
                onSubmit={(e) => {
                  e.preventDefault();
                  void run("edit", () => admin.editPerson(u.id, { full_name: name, email }), "Details saved", async () => {
                    setEditing(false);
                    await refresh();
                  });
                }}
              >
                <Field label="Full name"><input className="kz-input" value={name} onChange={(e) => setName(e.target.value)} /></Field>
                <Field label="Email"><input className="kz-input" type="email" value={email} onChange={(e) => setEmail(e.target.value)} /></Field>
                <div className="sm:col-span-2">
                  <button className="kz-btn kz-btn-primary kz-btn-sm" disabled={busy !== null}>Save</button>
                </div>
              </form>
            )}

            <div className="mt-5">
              <p className="mb-1 font-sans text-[13px] font-bold text-ink">Roles</p>
              <p className="mb-2 font-sans text-[12px] text-ink3">Customer and worker are for using KAZI. Agent and admin are staff roles and can&apos;t be combined with them.</p>
              <div className="flex flex-wrap gap-2">
                {ROLES.map((r) => {
                  const on = u.roles.includes(r);
                  return (
                    <button
                      key={r}
                      aria-pressed={on}
                      disabled={busy !== null || (r === "admin" && on && u.id === me?.id)}
                      onClick={() => void toggleRole(u, r)}
                      className={`rounded-full border px-3 py-[6px] font-sans text-[13px] font-bold transition-colors ${on ? "border-brand bg-brand text-brand-ink" : "border-line bg-surface text-ink2 hover:text-ink"}`}
                    >
                      {on ? "✓ " : ""}{r}
                    </button>
                  );
                })}
              </div>
            </div>
          </Panel>

          {/* Message */}
          <Panel title="Send a message">
            <form
              className="flex flex-col gap-3"
              onSubmit={(e) => {
                e.preventDefault();
                void run("msg", () => admin.message(u.id, msg.title, msg.body, msg.sms), "Message sent", () => setMsg({ title: "", body: "", sms: false }));
              }}
            >
              <input className="kz-input" placeholder="Title" value={msg.title} onChange={(e) => setMsg({ ...msg, title: e.target.value })} />
              <textarea className="kz-input !h-auto py-3" rows={3} placeholder="Message" value={msg.body} onChange={(e) => setMsg({ ...msg, body: e.target.value })} />
              <label className="flex items-center gap-2 font-sans text-[13px] font-semibold text-ink2">
                <input type="checkbox" checked={msg.sms} onChange={(e) => setMsg({ ...msg, sms: e.target.checked })} /> Also send by SMS
              </label>
              <div>
                <button className="kz-btn kz-btn-primary kz-btn-sm" disabled={busy !== null || msg.title.length < 2 || msg.body.length < 2}>Send</button>
              </div>
            </form>
          </Panel>
          </>
          )}

          {/* Registration */}
          <Panel title="Registration">
            {!d.registration ? (
              <p className="font-sans text-[13.5px] text-ink3">Nothing submitted.</p>
            ) : (
              <div className="grid gap-4 sm:grid-cols-[180px_1fr]">
                {d.registration.document_url &&
                  (d.registration.document_content_type?.startsWith("image/") ? (
                    <a href={mediaSrc(d.registration.document_url)} target="_blank" rel="noreferrer">
                      {/* eslint-disable-next-line @next/next/no-img-element */}
                      <img src={mediaSrc(d.registration.document_url)} alt="Citizenship document" className="h-32 w-full rounded-xl border border-line object-cover" />
                    </a>
                  ) : (
                    <a className="kz-btn kz-btn-secondary kz-btn-sm" href={mediaSrc(d.registration.document_url)} target="_blank" rel="noreferrer">
                      Open document
                    </a>
                  ))}
                <dl className="grid grid-cols-2 gap-x-4 gap-y-2 font-sans text-[13px]">
                  <dt className="text-ink3">Document</dt><dd className="font-semibold text-ink">{label(d.registration.document_type)}</dd>
                  <dt className="text-ink3">Number</dt><dd className="font-semibold text-ink">{d.registration.document_number || "—"}</dd>
                  <dt className="text-ink3">Home</dt>
                  <dd className="font-semibold text-ink">
                    <a className="text-brand" target="_blank" rel="noreferrer" href={`https://www.openstreetmap.org/?mlat=${d.registration.lat}&mlon=${d.registration.lng}#map=17/${d.registration.lat}/${d.registration.lng}`}>
                      {d.registration.place_label || `${d.registration.lat.toFixed(4)}, ${d.registration.lng.toFixed(4)}`}
                    </a>
                  </dd>
                  <dt className="text-ink3">Submitted</dt><dd className="font-semibold text-ink">{when(d.registration.submitted_at)}</dd>
                  <dt className="text-ink3">Status</dt><dd><StatusBadge status={d.registration.status} /></dd>
                </dl>
              </div>
            )}
          </Panel>

          {d.worker && (
            <Panel title="Worker profile">
              <p className="font-sans text-[14px] font-bold text-ink">{d.worker.headline}</p>
              <p className="mt-1 font-sans text-[13px] text-ink2">
                {d.worker.skills.map((s) => s.name_en).join(", ")} · ★ {d.worker.rating_count ? d.worker.rating.toFixed(1) : "new"} · {d.worker.completed_jobs} jobs ·{" "}
                <StatusBadge status={d.worker.availability} />
              </p>
            </Panel>
          )}

          <Panel title={`Jobs · ${d.jobs.length}`} pad={false}>
            {d.jobs.length === 0 ? (
              <Empty>No jobs.</Empty>
            ) : (
              <Table head={["Job", "Status", "Price", "When"]}>
                {d.jobs.map((j) => (
                  <tr key={j.id}>
                    <td className={TD}><Who name={j.task} sub={`${j.reference} · ${j.customer?.id === u.id ? "posted" : "worked"}`} /></td>
                    <td className={TD}><StatusBadge status={j.status} /></td>
                    <td className={`${TD} tabular-nums`}>{tsh(j.price)}</td>
                    <td className={TD}>{ago(j.created_at)}</td>
                  </tr>
                ))}
              </Table>
            )}
          </Panel>

          {d.reviews.length > 0 && (
            <Panel title="Reviews about them">
              <ul className="flex flex-col gap-3">
                {d.reviews.map((r) => (
                  <li key={r.id} className="font-sans text-[13.5px]">
                    <span className="font-bold text-ink">{"★".repeat(r.rating)}</span> <span className="text-ink3">by {r.author_name} · {ago(r.created_at)}</span>
                    {r.comment && <p className="text-ink2">{r.comment}</p>}
                  </li>
                ))}
              </ul>
            </Panel>
          )}

          <Panel title="History" pad={false}>
            {d.history.length === 0 ? (
              <Empty>No recorded activity.</Empty>
            ) : (
              <ul className="divide-y divide-line">
                {d.history.map((h) => (
                  <li key={h.id} className="flex items-center justify-between gap-3 px-5 py-3 font-sans text-[13px]">
                    <span><span className="font-bold text-ink">{h.actor_name}</span> <span className="text-ink2">{label(h.action.replace(".", " · "))}</span></span>
                    <span className="flex-none text-ink3">{ago(h.created_at)}</span>
                  </li>
                ))}
              </ul>
            )}
          </Panel>
        </div>
      )}
    </Drawer>
  );
}
