"use client";

import { useCallback, useEffect, useState } from "react";
import { Card } from "@/components/ui";
import { api, type AnalyticsShape } from "@/lib/api";
import { tsh } from "@/lib/domain";
import { STATUS_LABEL } from "@/lib/labels";
import { useSession, useT } from "@/lib/session";
import type { AuditEntry, JobStatus, Service, User } from "@/lib/types";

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

  const reloadUsers = useCallback(() => {
    void api.adminUsers(query || undefined).then(setUsers).catch(() => {});
  }, [query]);

  useEffect(() => {
    if (!isAdmin) return;
    // Debounced: the search box calls this on every keystroke.
    const timer = setTimeout(reloadUsers, 250);
    return () => clearTimeout(timer);
  }, [isAdmin, reloadUsers]);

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
            <UserRow
              key={u.id}
              user={u}
              last={i === Math.min(users.length, 25) - 1}
              onChanged={reloadUsers}
            />
          ))}
          {users.length === 0 && (
            <p className="p-4 font-sans text-sm text-ink3">
              {t(["No users match.", "Hakuna anayelingana."] as const)}
            </p>
          )}
        </Card>
      </section>

      <FeatureSwitches />
      <ServiceCatalogue />
      <ActivityLog />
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

const ALL_ROLES = ["customer", "worker", "agent", "admin"] as const;

/**
 * One account, with the things an administrator actually needs to do to it.
 *
 * Roles and suspension were endpoints with no interface, so an admin could see
 * a list of people and change nothing about any of them.
 */
function UserRow({
  user,
  last,
  onChanged,
}: {
  user: User;
  last: boolean;
  onChanged: () => void;
}) {
  const t = useT();
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const suspended = user.status === "suspended";

  async function run(action: () => Promise<unknown>) {
    setBusy(true);
    setError(null);
    try {
      await action();
      onChanged();
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(false);
    }
  }

  function toggleRole(role: string) {
    const next = user.roles.includes(role)
      ? user.roles.filter((r) => r !== role)
      : [...user.roles, role];
    // Everyone keeps at least one role; an account with none can sign in and
    // do nothing, which looks like a bug rather than a decision.
    if (next.length === 0) return;
    void run(() => api.setRoles(user.id, next));
  }

  return (
    <div className={last ? "" : "border-b border-line"}>
      <button
        onClick={() => setOpen((v) => !v)}
        aria-expanded={open}
        className="flex w-full items-center gap-3 px-4 py-3 text-left"
      >
        <span className="grid h-9 w-9 flex-none place-items-center rounded-xl bg-surface2 font-display text-[13px] font-extrabold text-ink2">
          {user.initials}
        </span>
        <span className="min-w-0 flex-1">
          <span className="flex items-center gap-2">
            <span className="truncate font-sans text-[13.5px] font-bold text-ink">
              {user.full_name}
            </span>
            {suspended && (
              <span className="flex-none rounded-full bg-danger-soft px-2 py-[2px] font-sans text-[10.5px] font-extrabold uppercase tracking-[0.06em] text-danger">
                {t(["Suspended", "Amesimamishwa"] as const)}
              </span>
            )}
          </span>
          <span className="block font-sans text-[12px] font-medium text-ink2">
            {user.phone ?? user.email ?? "—"}
          </span>
        </span>
        <span className="font-sans text-[11px] font-semibold text-ink3">
          {user.roles.join(", ")}
        </span>
      </button>

      {open && (
        <div className="flex flex-col gap-3 border-t border-line bg-surface2 px-4 py-4">
          <div>
            <p className="mb-2 font-sans text-[11.5px] font-bold uppercase tracking-[0.07em] text-ink3">
              {t(["Roles", "Majukumu"] as const)}
            </p>
            <div className="flex flex-wrap gap-2">
              {ALL_ROLES.map((role) => {
                const on = user.roles.includes(role);
                return (
                  <button
                    key={role}
                    onClick={() => toggleRole(role)}
                    disabled={busy}
                    aria-pressed={on}
                    className={`min-h-[34px] rounded-full border px-[13px] font-sans text-[12.5px] font-bold transition-colors ${
                      on
                        ? "border-ink bg-ink text-bg"
                        : "border-line bg-surface text-ink2 hover:border-ink3"
                    }`}
                  >
                    {role}
                  </button>
                );
              })}
            </div>
          </div>

          <div className="flex flex-wrap items-center gap-2">
            {suspended ? (
              <button
                onClick={() => run(() => api.reinstateUser(user.id))}
                disabled={busy}
                className="min-h-[38px] rounded-full bg-brand px-4 font-sans text-[13px] font-bold text-brand-ink"
              >
                {t(["Reinstate", "Rudisha"] as const)}
              </button>
            ) : (
              <button
                onClick={() => {
                  const reason = window.prompt(
                    t([
                      "Why is this account being suspended?",
                      "Kwa nini akaunti hii inasimamishwa?",
                    ] as const),
                  );
                  // A suspension without a reason is unreviewable later.
                  if (reason && reason.trim()) {
                    void run(() => api.suspendUser(user.id, reason.trim()));
                  }
                }}
                disabled={busy}
                className="min-h-[38px] rounded-full border-[1.5px] border-danger px-4 font-sans text-[13px] font-bold text-danger"
              >
                {t(["Suspend", "Simamisha"] as const)}
              </button>
            )}
            {user.suspended_reason && (
              <span className="font-sans text-[12px] font-medium text-ink2">
                {user.suspended_reason}
              </span>
            )}
          </div>

          {error && (
            <p className="font-sans text-[12.5px] font-semibold text-danger">{error}</p>
          )}
        </div>
      )}
    </div>
  );
}

/** The service catalogue: what KAZI offers and what it costs to start. */
function ServiceCatalogue() {
  const t = useT();
  const [services, setServices] = useState<Service[]>([]);
  const [busy, setBusy] = useState<string | null>(null);

  const load = useCallback(() => {
    void api.adminServices().then(setServices).catch(() => {});
  }, []);
  useEffect(load, [load]);

  async function change(id: string, changes: { active?: boolean; base_price?: number }) {
    setBusy(id);
    try {
      await api.updateService(id, changes);
      load();
    } finally {
      setBusy(null);
    }
  }

  if (services.length === 0) return null;

  return (
    <section>
      <h2 className="mb-1 font-display text-[15px] font-bold">
        {t(["Services and prices", "Huduma na bei"] as const)}
      </h2>
      <p className="mb-3 font-sans text-[13px] text-ink2">
        {t([
          "The starting price a customer sees before a worker quotes. Turning a service off hides it from new jobs; work already booked is untouched.",
          "Bei ya kuanzia anayoona mteja kabla mfanyakazi hajatoa bei yake. Kuzima huduma huificha kwa kazi mpya; kazi zilizopo hazibadiliki.",
        ] as const)}
      </p>
      <Card className="overflow-hidden">
        {services.map((s, i) => (
          <div
            key={s.id}
            className={`flex items-center gap-3 px-4 py-3 ${
              i < services.length - 1 ? "border-b border-line" : ""
            }`}
          >
            <span className="min-w-0 flex-1 truncate font-sans text-[13.5px] font-bold text-ink">
              {s.name_en}
            </span>
            <label className="flex items-center gap-2">
              <span className="font-sans text-[12px] font-semibold text-ink3">TSh</span>
              <input
                type="number"
                defaultValue={s.base_price}
                disabled={busy === s.id}
                onBlur={(e) => {
                  const value = Number(e.target.value);
                  if (value > 0 && value !== s.base_price) {
                    void change(s.id, { base_price: value });
                  }
                }}
                className="w-28 rounded-lg border border-line bg-surface px-2 py-1 text-right font-sans text-[13px] font-bold tabular-nums text-ink outline-none focus:border-brand"
              />
            </label>
            <button
              onClick={() => void change(s.id, { active: !s.active })}
              disabled={busy === s.id}
              aria-pressed={s.active}
              className={`min-h-[32px] rounded-full px-3 font-sans text-[11.5px] font-bold ${
                s.active
                  ? "bg-success-soft text-success"
                  : "bg-surface2 text-ink3"
              }`}
            >
              {s.active ? t(["On", "Ipo"] as const) : t(["Off", "Imezimwa"] as const)}
            </button>
          </div>
        ))}
      </Card>
    </section>
  );
}

/** Who did what. Append-only, and the reason suspensions are reviewable. */
function ActivityLog() {
  const t = useT();
  const [entries, setEntries] = useState<AuditEntry[]>([]);

  useEffect(() => {
    void api.auditLogs(40).then(setEntries).catch(() => {});
  }, []);

  if (entries.length === 0) return null;

  return (
    <section>
      <h2 className="mb-3 font-display text-[15px] font-bold">
        {t(["Recent activity", "Shughuli za hivi karibuni"] as const)}
      </h2>
      <Card className="overflow-hidden">
        {entries.map((e, i) => (
          <div
            key={e.id}
            className={`flex items-baseline gap-3 px-4 py-[10px] ${
              i < entries.length - 1 ? "border-b border-line" : ""
            }`}
          >
            <span className="font-mono flex-1 truncate font-sans text-[12.5px] font-semibold text-ink">
              {e.action}
            </span>
            <span className="flex-none font-sans text-[11.5px] text-ink3">
              {e.entity_type ?? "—"}
            </span>
            <span className="flex-none font-sans text-[11.5px] tabular-nums text-ink3">
              {new Date(e.created_at).toLocaleString("en-GB", {
                day: "2-digit",
                month: "short",
                hour: "2-digit",
                minute: "2-digit",
              })}
            </span>
          </div>
        ))}
      </Card>
    </section>
  );
}

/** Human labels for the switches, grouped by what they take down. */
const SWITCH_GROUPS: { title: readonly [string, string]; keys: [string, readonly [string, string]][] }[] = [
  {
    title: ["Whole surfaces", "Majukwaa yote"],
    keys: [
      ["web.enabled", ["The website", "Tovuti"]],
      ["mobile.enabled", ["The phone app", "Programu ya simu"]],
    ],
  },
  {
    title: ["Pages", "Kurasa"],
    keys: [
      ["web.workers", ["Web · browse workers", "Tovuti · angalia wafanyakazi"]],
      ["web.jobs", ["Web · jobs", "Tovuti · kazi"]],
      ["web.post_job", ["Web · post a job", "Tovuti · tuma kazi"]],
      ["mobile.workers", ["App · browse workers", "Programu · angalia wafanyakazi"]],
      ["mobile.jobs", ["App · jobs", "Programu · kazi"]],
      ["mobile.post_job", ["App · post a job", "Programu · tuma kazi"]],
    ],
  },
  {
    title: ["Ways in", "Njia za kuingia"],
    keys: [
      ["auth.social", ["Apple and Google sign-in", "Kuingia kwa Apple na Google"]],
      ["auth.password", ["Staff password sign-in", "Kuingia kwa nenosiri"]],
    ],
  },
];

/**
 * Turning parts of KAZI off without a deploy.
 *
 * The reason this is safe to hand an administrator: staff always pass the
 * gate, so switching the website off never strands the person who has to
 * switch it back on.
 */
function FeatureSwitches() {
  const t = useT();
  const [features, setFeatures] = useState<Record<string, boolean> | null>(null);
  const [busy, setBusy] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    void api.features().then((r) => setFeatures(r.features)).catch(() => {});
  }, []);

  async function toggle(key: string, next: boolean) {
    setBusy(key);
    setError(null);
    try {
      const res = await api.setFeatures({ [key]: next });
      setFeatures(res.features);
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(null);
    }
  }

  if (!features) return null;
  const anythingOff = Object.values(features).some((v) => v === false);

  return (
    <section>
      <h2 className="mb-1 font-display text-[15px] font-bold">
        {t(["What is switched on", "Kilichowashwa"] as const)}
      </h2>
      <p className="mb-3 font-sans text-[13px] text-ink2">
        {t([
          "Takes effect for everyone on their next page load. Agents and administrators always keep access, so turning the website off cannot lock you out of this screen.",
          "Hufanya kazi kwa kila mtu atakapopakia upya. Mawakala na wasimamizi hubaki na ufikiaji, hivyo kuzima tovuti hakuwezi kukufungia nje ya ukurasa huu.",
        ] as const)}
      </p>

      {anythingOff && (
        <p className="mb-3 rounded-xl border border-accent bg-accent-soft px-4 py-3 font-sans text-[13px] font-semibold text-accent-ink">
          {t([
            "Something is switched off right now.",
            "Kuna kitu kimezimwa kwa sasa.",
          ] as const)}
        </p>
      )}

      <div className="flex flex-col gap-3">
        {SWITCH_GROUPS.map((group) => (
          <Card key={group.title[0]} className="overflow-hidden">
            <p className="border-b border-line bg-surface2 px-4 py-2 font-sans text-[11px] font-bold uppercase tracking-[0.07em] text-ink3">
              {t(group.title)}
            </p>
            {group.keys.map(([key, label], i) => {
              const on = features[key] !== false;
              return (
                <div
                  key={key}
                  className={`flex items-center gap-3 px-4 py-3 ${
                    i < group.keys.length - 1 ? "border-b border-line" : ""
                  }`}
                >
                  <span className="min-w-0 flex-1 font-sans text-[13.5px] font-semibold text-ink">
                    {t(label)}
                  </span>
                  <button
                    onClick={() => void toggle(key, !on)}
                    disabled={busy === key}
                    aria-pressed={on}
                    aria-label={t(label)}
                    className={`min-h-[32px] rounded-full px-3 font-sans text-[11.5px] font-bold ${
                      on ? "bg-success-soft text-success" : "bg-danger-soft text-danger"
                    }`}
                  >
                    {on ? t(["On", "Imewashwa"] as const) : t(["Off", "Imezimwa"] as const)}
                  </button>
                </div>
              );
            })}
          </Card>
        ))}
      </div>

      {error && (
        <p className="mt-2 font-sans text-[13px] font-semibold text-danger">{error}</p>
      )}
    </section>
  );
}
