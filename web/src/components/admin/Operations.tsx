"use client";

import { useEffect, useState } from "react";
import { useSession } from "@/lib/session";
import { admin, type AuditRow, type Rules, type Segment } from "./adminApi";
import { FeatureSwitches } from "./FeatureSwitches";
import { PersonDrawer } from "./People";
import {
  ago,
  Badge,
  ClearFilters,
  Empty,
  ErrorBox,
  Field,
  label,
  Loading,
  Pager,
  Panel,
  PERIODS,
  Pick,
  Search,
  SectionHead,
  StatusBadge,
  Table,
  TD,
  useAction,
  useAsk,
  useLoad,
  usePaged,
  when,
  Who,
  FilterBar,
  Toggle,
} from "./kit";

/* ================================================================= broadcast */

const SEGMENTS: [Segment, string][] = [
  ["all", "Everyone"],
  ["customers", "Customers (task providers)"],
  ["workers", "All workers"],
  ["workers_online", "Workers available now"],
  ["unverified", "Not yet verified"],
  ["pending", "Waiting for verification"],
  ["staff", "Staff only"],
];

export function Broadcast() {
  const [form, setForm] = useState({ segment: "all" as Segment, title: "", body: "", sms: false });
  const audience = useLoad(() => admin.audience(form.segment), [form.segment]);
  const history = useLoad(() => admin.broadcasts(), []);
  const [q, setQ] = useState("");
  const { busy, run } = useAction();
  const { ask, dialog } = useAsk();
  const rows = (history.data ?? []).filter((h) => !q || JSON.stringify(h.metadata ?? {}).toLowerCase().includes(q.toLowerCase()));
  const { page, pager } = usePaged(rows, 10);

  async function send() {
    const n = audience.data?.count ?? 0;
    const ok = await ask({
      title: `Send to ${n.toLocaleString()} ${n === 1 ? "person" : "people"}?`,
      body: `"${form.title}" goes to ${SEGMENTS.find((s) => s[0] === form.segment)?.[1].toLowerCase()} in the app${form.sms ? " and by SMS (SMS costs money per message)" : ""}. It cannot be recalled.`,
      confirm: "Send now",
    });
    if (ok)
      await run("send", () => admin.broadcast(form), `Sent to ${n.toLocaleString()} people`, async () => {
        setForm({ ...form, title: "", body: "", sms: false });
        await history.reload();
      });
  }

  return (
    <div>
      {dialog}
      <SectionHead title="Messages & announcements" subtitle="Tell a group of people something at once — a new service, a holiday schedule, a safety notice." />
      <div className="grid grid-cols-[minmax(0,1fr)] gap-5 lg:grid-cols-[minmax(0,1fr)_380px]">
        <Panel title="New announcement">
          <div className="flex flex-col gap-4">
            <Field label="Who receives it" hint={audience.data ? `${audience.data.count.toLocaleString()} people right now` : "Counting…"}>
              <Pick field label="Audience" value={form.segment} onChange={(v) => setForm({ ...form, segment: v })} options={SEGMENTS} />
            </Field>
            <Field label="Title"><input className="kz-input" maxLength={160} value={form.title} onChange={(e) => setForm({ ...form, title: e.target.value })} placeholder="e.g. New: house painting on KAZI" /></Field>
            <Field label="Message" hint={`${form.body.length}/2000`}>
              <textarea className="kz-input !h-auto py-3" rows={5} maxLength={2000} value={form.body} onChange={(e) => setForm({ ...form, body: e.target.value })} />
            </Field>
            <label className="flex items-center gap-2 font-sans text-[13.5px] font-semibold text-ink2">
              <input type="checkbox" checked={form.sms} onChange={(e) => setForm({ ...form, sms: e.target.checked })} /> Also send by SMS
            </label>
            <div>
              <button className="kz-btn kz-btn-primary" disabled={busy !== null || form.title.trim().length < 2 || form.body.trim().length < 2 || !audience.data?.count} onClick={() => void send()}>
                Send announcement
              </button>
            </div>
          </div>
        </Panel>
        <Panel title="Preview">
          <div className="rounded-2xl border border-line bg-surface2 p-4">
            <p className="font-sans text-[11px] font-bold uppercase tracking-[0.08em] text-ink3">KAZI · now</p>
            <p className="mt-1 font-sans text-[15px] font-bold text-ink">{form.title || "Your title"}</p>
            <p className="mt-1 whitespace-pre-line font-sans text-[13.5px] text-ink2">{form.body || "Your message appears here."}</p>
          </div>
        </Panel>
      </div>

      <div className="mt-6">
        <Panel title="Sent before" pad={false} actions={<div className="w-[240px]"><Search value={q} onChange={setQ} placeholder="Search announcements" /></div>}>
          {!history.data ? (
            <Loading />
          ) : rows.length === 0 ? (
            <Empty>No announcements yet.</Empty>
          ) : (
            <>
              <Table head={["Announcement", "Audience", "People", "Sent by", "When"]}>
                {page.map((h) => {
                  const m = (h.metadata ?? {}) as { title?: string; body?: string; recipients?: number; sms?: boolean };
                  return (
                    <tr key={h.id}>
                      <td className={TD}><Who name={m.title} sub={m.body?.slice(0, 80)} /></td>
                      <td className={TD}>{SEGMENTS.find((s) => s[0] === h.entity_id)?.[1] ?? h.entity_id}{m.sms ? " · SMS" : ""}</td>
                      <td className={`${TD} tabular-nums`}>{m.recipients?.toLocaleString()}</td>
                      <td className={TD}>{h.actor_name}</td>
                      <td className={TD}>{when(h.created_at)}</td>
                    </tr>
                  );
                })}
              </Table>
              {pager}
            </>
          )}
        </Panel>
      </div>
    </div>
  );
}

/* ================================================================= settings */

export function Settings() {
  const loaded = useLoad(() => admin.rules(), []);
  const [form, setForm] = useState<Rules | null>(null);
  const { busy, run } = useAction();

  useEffect(() => {
    if (loaded.data) setForm(loaded.data.rules);
  }, [loaded.data]);

  const changed = form && loaded.data && JSON.stringify(form) !== JSON.stringify(loaded.data.rules);
  const num = (k: keyof Rules, v: string) => setForm((f) => (f ? { ...f, [k]: v === "" ? ("" as unknown as number) : Number(v) } : f));

  return (
    <div className="flex flex-col gap-6">
      <SectionHead title="Settings" subtitle="The rules KAZI runs on. Changes apply straight away, without a new release, and are recorded in the activity log." />
      {loaded.error && <ErrorBox>{loaded.error}</ErrorBox>}
      {!form ? (
        <Loading />
      ) : (
        <>
          <Panel title="Business rules">
            <div className="grid gap-5 sm:grid-cols-2">
              <Field label="KAZI fee (%)" hint="Share of each job price KAZI keeps. 0–30%.">
                <input className="kz-input" type="number" step="0.5" min={0} max={30} value={Math.round(form.platform_fee_rate * 1000) / 10}
                  onChange={(e) => setForm({ ...form, platform_fee_rate: Number(e.target.value) / 100 })} />
              </Field>
              <Field label="Hire request window (minutes)" hint="How long a worker has to accept a request a customer sent them by name.">
                <input className="kz-input" type="number" min={1} max={120} value={form.hire_request_minutes} onChange={(e) => num("hire_request_minutes", e.target.value)} />
              </Field>
              <Field label="Instant job window (seconds)" hint="How long each nearby worker has before an instant job moves to the next one.">
                <input className="kz-input" type="number" min={15} max={600} value={form.offer_seconds} onChange={(e) => num("offer_seconds", e.target.value)} />
              </Field>
              <Field label="Furthest dispatch distance (km)" hint="Workers further than this are never sent a job.">
                <input className="kz-input" type="number" min={1} max={200} value={form.max_dispatch_km} onChange={(e) => num("max_dispatch_km", e.target.value)} />
              </Field>
              <Field label="Workers invited per bid job" hint="How many nearby workers are told about a job that collects bids.">
                <input className="kz-input" type="number" min={1} max={100} value={form.bid_invite_limit} onChange={(e) => num("bid_invite_limit", e.target.value)} />
              </Field>
            </div>
          </Panel>

          <Panel title="Notice for everyone">
            <p className="mb-3 font-sans text-[13.5px] text-ink2">A banner across the top of KAZI for every visitor — planned maintenance, a holiday, a payment problem. Leave empty for none.</p>
            <div className="grid gap-3 sm:grid-cols-[1fr_200px]">
              <input className="kz-input" maxLength={240} placeholder="e.g. M-Pesa payments are delayed today. Your money is safe." value={form.notice} onChange={(e) => setForm({ ...form, notice: e.target.value })} />
              <Pick field label="Tone" value={form.notice_tone} onChange={(v) => setForm({ ...form, notice_tone: v })} options={[["info", "Information"], ["warning", "Warning"], ["danger", "Urgent"]]} />
            </div>
          </Panel>

          <div className="sticky bottom-24 z-10 flex justify-end gap-2 md:bottom-4">
            {changed && <button className="kz-btn kz-btn-quiet bg-surface" onClick={() => setForm(loaded.data!.rules)}>Discard</button>}
            <button
              className="kz-btn kz-btn-primary shadow-[var(--shadowLg)]"
              disabled={!changed || busy !== null}
              onClick={() => void run("save", () => admin.saveRules(form), "Settings saved", loaded.reload)}
            >
              Save settings
            </button>
          </div>

          <FeatureSwitches />
        </>
      )}
    </div>
  );
}

/* ================================================================= staff */

export function Staff() {
  const { user: me } = useSession();
  const list = useLoad(() => admin.staff(), []);
  const [form, setForm] = useState({ full_name: "", email: "", password: "", role: "agent" as "agent" | "admin" });
  const [q, setQ] = useState("");
  const [role, setRole] = useState("");
  const { busy, run } = useAction();
  const { ask, dialog } = useAsk();

  const rows = (list.data ?? []).filter(
    (s) => (!q || `${s.full_name} ${s.email} ${s.phone}`.toLowerCase().includes(q.toLowerCase())) && (!role || s.roles.includes(role)),
  );
  const { page, pager } = usePaged(rows, 15);

  async function reset(id: string, name: string) {
    const pw = await ask({ title: `New password for ${name}`, body: "At least 10 characters. They are signed out and must use the new one.", confirm: "Set password", reason: "New password" });
    if (pw) {
      if (pw.length < 10) return void (await ask({ title: "Too short", body: "Passwords need at least 10 characters.", confirm: "OK" }));
      await run(id, () => admin.resetPassword(id, pw), "Password changed", list.reload);
    }
  }

  async function remove(id: string, name: string) {
    const ok = await ask({ title: `Remove ${name} from staff?`, body: "They lose agent and admin rights and their staff password. Their account stays as a normal user.", confirm: "Remove", danger: true });
    if (ok) await run(id, () => admin.removeStaff(id), "Staff rights removed", list.reload);
  }

  return (
    <div>
      {dialog}
      <SectionHead title="Staff" subtitle="Agents handle verification, reports and disputes. Administrators can do everything here, including money and staff." />
      <div className="grid grid-cols-[minmax(0,1fr)] gap-5 lg:grid-cols-[minmax(0,1fr)_360px]">
        <div className="min-w-0">
          <FilterBar>
            <Search value={q} onChange={setQ} placeholder="Search staff" />
            <Pick label="Role" value={role} onChange={setRole} options={[["", "Agents and admins"], ["admin", "Admins"], ["agent", "Agents"]]} />
          </FilterBar>
          <Panel pad={false}>
            {!list.data ? (
              <Loading />
            ) : rows.length === 0 ? (
              <Empty>No staff match.</Empty>
            ) : (
              <>
                <Table head={["Name", "Role", "Sign-in", "Status", ""]}>
                  {page.map((s) => (
                    <tr key={s.id}>
                      <td className={TD}><Who name={s.full_name} sub={s.email ?? s.phone} /></td>
                      <td className={TD}><Badge tone={s.roles.includes("admin") ? "danger" : "info"}>{s.roles.includes("admin") ? "Admin" : "Agent"}</Badge></td>
                      <td className={TD}>{s.has_password ? "Email & password" : "Phone code only"}{s.locked && <Badge tone="danger">Locked</Badge>}</td>
                      <td className={TD}><StatusBadge status={s.status} /></td>
                      <td className={TD}>
                        <div className="flex gap-1">
                          <button className="kz-btn kz-btn-quiet kz-btn-sm" disabled={busy === s.id} onClick={() => void reset(s.id, s.full_name)}>Password</button>
                          {s.id !== me?.id && <button className="kz-btn kz-btn-quiet kz-btn-sm !text-danger" disabled={busy === s.id} onClick={() => void remove(s.id, s.full_name)}>Remove</button>}
                        </div>
                      </td>
                    </tr>
                  ))}
                </Table>
                {pager}
              </>
            )}
          </Panel>
        </div>
        <Panel title="Add staff">
          <form
            className="flex flex-col gap-3"
            onSubmit={(e) => {
              e.preventDefault();
              void run("add", () => admin.addStaff(form), `${form.full_name} added`, async () => {
                setForm({ full_name: "", email: "", password: "", role: "agent" });
                await list.reload();
              });
            }}
          >
            <Field label="Full name"><input className="kz-input" value={form.full_name} onChange={(e) => setForm({ ...form, full_name: e.target.value })} /></Field>
            <Field label="Work email"><input className="kz-input" type="email" value={form.email} onChange={(e) => setForm({ ...form, email: e.target.value })} /></Field>
            <Field label="Password" hint="At least 10 characters. Share it privately."><input className="kz-input" type="password" autoComplete="new-password" value={form.password} onChange={(e) => setForm({ ...form, password: e.target.value })} /></Field>
            <Field label="Role">
              <Pick field label="Role" value={form.role} onChange={(v) => setForm({ ...form, role: v })} options={[["agent", "Agent"], ["admin", "Administrator"]]} />
            </Field>
            <button className="kz-btn kz-btn-primary" disabled={busy !== null || form.full_name.length < 2 || !form.email.includes("@") || form.password.length < 10}>Add staff member</button>
          </form>
        </Panel>
      </div>
    </div>
  );
}

/* ================================================================= activity */

const ENTITIES: [string, string][] = [
  ["", "Everything"],
  ["user", "Accounts"],
  ["job", "Jobs"],
  ["payment", "Payments"],
  ["settlement", "Payouts"],
  ["dispute", "Disputes"],
  ["complaint", "Reports"],
  ["review", "Reviews"],
  ["worker", "Workers"],
  ["verification_request", "Worker badges"],
  ["service", "Services"],
  ["service_task", "Tasks"],
  ["platform", "Settings & announcements"],
];

export function Activity() {
  const [q, setQ] = useState("");
  const [entity, setEntity] = useState("");
  const [staffOnly, setStaffOnly] = useState(false);
  const [actor, setActor] = useState("");
  const [days, setDays] = useState("");
  const [offset, setOffset] = useState(0);
  const [person, setPerson] = useState<string | null>(null);
  const staff = useLoad(() => admin.staff(), []);
  const list = useLoad(
    () => admin.activity({ q, entity_type: entity, staff_only: staffOnly, actor, days, limit: 50, offset }),
    [q, entity, staffOnly, actor, days, offset],
  );
  const set = <T,>(fn: (v: T) => void) => (v: T) => {
    setOffset(0);
    fn(v);
  };

  return (
    <div>
      <SectionHead
        title="Activity log"
        subtitle="Who did what, and when. Every staff action and every important change by users is recorded here."
        actions={<button className="kz-btn kz-btn-secondary kz-btn-sm" onClick={() => void admin.export("activity")}>Export CSV</button>}
      />
      <FilterBar>
        <Search value={q} onChange={set(setQ)} placeholder="Search action or ID" />
        <Pick label="Area" value={entity} onChange={set(setEntity)} options={ENTITIES} />
        <Pick
          label="Done by"
          value={actor}
          onChange={set(setActor)}
          options={[["", "Anyone"], ...((staff.data ?? []).map((s) => [s.id, s.full_name]) as [string, string][])]}
        />
        <Pick label="When" value={days} onChange={set(setDays)} options={PERIODS} />
        <Toggle on={staffOnly} onChange={set(setStaffOnly)}>Staff only</Toggle>
        <ClearFilters
          active={[q, entity, actor, days, staffOnly ? "1" : ""].filter(Boolean).length}
          onClear={() => { setOffset(0); setQ(""); setEntity(""); setActor(""); setDays(""); setStaffOnly(false); }}
        />
      </FilterBar>
      <Panel pad={false}>
        {list.error ? (
          <div className="p-5"><ErrorBox>{list.error}</ErrorBox></div>
        ) : !list.data ? (
          <Loading />
        ) : list.data.items.length === 0 ? (
          <Empty>Nothing recorded for these filters.</Empty>
        ) : (
          <>
            <Table head={["When", "Who", "What", "On", "Details"]}>
              {list.data.items.map((r: AuditRow) => (
                <tr key={r.id}>
                  <td className={`${TD} whitespace-nowrap`} title={when(r.created_at)}>{ago(r.created_at)}</td>
                  <td className={TD}>
                    {r.actor_id ? <button className="font-semibold text-ink hover:text-brand" onClick={() => setPerson(r.actor_id)}>{r.actor_name}</button> : r.actor_name}
                  </td>
                  <td className={TD}><Badge>{label(r.action.replace(/\./g, " · "))}</Badge></td>
                  <td className={TD}>
                    {r.entity_type === "user" ? (
                      <button className="text-brand" onClick={() => setPerson(r.entity_id)}>Account</button>
                    ) : (
                      <span>{label(r.entity_type)}</span>
                    )}
                  </td>
                  <td className={`${TD} max-w-[320px] truncate text-[12px] text-ink3`} title={r.metadata ? JSON.stringify(r.metadata) : ""}>
                    {r.metadata ? JSON.stringify(r.metadata) : "—"}
                  </td>
                </tr>
              ))}
            </Table>
            <Pager total={list.data.total} limit={50} offset={offset} onChange={setOffset} />
          </>
        )}
      </Panel>
      <PersonDrawer id={person} onClose={() => setPerson(null)} />
    </div>
  );
}
