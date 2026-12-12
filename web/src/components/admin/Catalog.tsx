"use client";

import { useState } from "react";
import { tsh } from "@/lib/domain";
import { Icon } from "../Icon";
import { admin, type ServiceRow, type TaskRow } from "./adminApi";
import { Badge, Drawer, Empty, ErrorBox, Field, FilterBar, Loading, Panel, Pick, Search, SectionHead, useAction, useLoad, usePaged } from "./kit";

export function Catalog() {
  const list = useLoad(() => admin.catalog(), []);
  const [q, setQ] = useState("");
  const [shown, setShown] = useState("");
  const [editing, setEditing] = useState<ServiceRow | "new" | null>(null);
  const { busy, run } = useAction();

  const rows = (list.data ?? []).filter(
    (s) =>
      (!q || `${s.name_en} ${s.name_sw} ${s.slug}`.toLowerCase().includes(q.toLowerCase())) &&
      (!shown || (shown === "on" ? s.active : !s.active)),
  );
  const { page, pager } = usePaged(rows, 24);

  async function move(s: ServiceRow, dir: -1 | 1) {
    const all = list.data ?? [];
    const i = all.findIndex((x) => x.id === s.id);
    const other = all[i + dir];
    if (!other) return;
    await run(s.id, async () => {
      await admin.editService(s.id, { sort_order: other.sort_order });
      await admin.editService(other.id, { sort_order: s.sort_order });
    }, "Order updated", list.reload);
  }

  return (
    <div>
      <SectionHead
        title="Services & prices"
        subtitle="Add new services, change names and prices, turn services on or off, and edit the common tasks customers pick from."
        actions={<button className="kz-btn kz-btn-primary kz-btn-sm" onClick={() => setEditing("new")}>+ Add a service</button>}
      />
      <FilterBar>
        <Search value={q} onChange={setQ} placeholder="Search services" />
        <Pick label="Shown" value={shown} onChange={setShown} options={[["", "All services"], ["on", "Offered to customers"], ["off", "Hidden"]]} />
      </FilterBar>
      {list.error && <ErrorBox>{list.error}</ErrorBox>}
      {!list.data ? (
        <Loading />
      ) : rows.length === 0 ? (
        <Panel><Empty>No services match.</Empty></Panel>
      ) : (
        <>
          <div className="grid gap-3 md:grid-cols-2">
            {page.map((s) => (
              <article key={s.id} className={`rounded-2xl border bg-surface p-5 shadow-[var(--shadowSm)] ${s.active ? "border-line" : "border-dashed border-line opacity-75"}`}>
                <div className="flex items-start gap-3">
                  <span className="grid h-11 w-11 flex-none place-items-center rounded-xl bg-brand-soft text-brand">
                    <Icon d={s.icon_path} size={20} />
                  </span>
                  <div className="min-w-0 flex-1">
                    <p className="font-sans text-[15.5px] font-bold text-ink">{s.name_en} <span className="font-medium text-ink3">· {s.name_sw}</span></p>
                    <p className="font-sans text-[13px] text-ink2">From {tsh(s.base_price)} · {s.tasks.length} tasks · {s.workers} workers · {s.jobs} jobs</p>
                  </div>
                  <Badge tone={s.active ? "success" : "neutral"}>{s.active ? "Offered" : "Hidden"}</Badge>
                </div>
                <div className="mt-4 flex flex-wrap gap-2">
                  <button className="kz-btn kz-btn-secondary kz-btn-sm" onClick={() => setEditing(s)}>Edit service & tasks</button>
                  <button
                    className="kz-btn kz-btn-quiet kz-btn-sm"
                    disabled={busy === s.id}
                    onClick={() => void run(s.id, () => admin.editService(s.id, { active: !s.active }), s.active ? "Service hidden from customers" : "Service is offered again", list.reload)}
                  >
                    {s.active ? "Hide" : "Offer again"}
                  </button>
                  <button className="kz-btn kz-btn-quiet kz-btn-sm" aria-label="Move up" disabled={busy !== null} onClick={() => void move(s, -1)}>↑</button>
                  <button className="kz-btn kz-btn-quiet kz-btn-sm" aria-label="Move down" disabled={busy !== null} onClick={() => void move(s, 1)}>↓</button>
                </div>
              </article>
            ))}
          </div>
          <div className="mt-3 overflow-hidden rounded-2xl border border-line bg-surface empty:hidden">{pager}</div>
        </>
      )}
      <ServiceEditor
        service={editing}
        onClose={() => setEditing(null)}
        onSaved={async (s) => {
          await list.reload();
          if (s) setEditing(s);
        }}
      />
    </div>
  );
}

const ICONS: [string, string][] = [
  ["Toolbox", "M4 7.5h16v13H4zM8 7.5V4h8v3.5M4 12h16"],
  ["Home", "M3 10.5 12 3l9 7.5M5 9.5V21h14V9.5"],
  ["Spark", "M13 2.5 4.5 13.5H11l-.8 8L19 10.5h-6.5l.5-8z"],
  ["Drop", "M12 3s6 6.5 6 11a6 6 0 0 1-12 0c0-4.5 6-11 6-11z"],
  ["Leaf", "M4 20c2-6 5-9 8-9M12 11c3 0 6 3 8 9M12 11V4"],
  ["Car", "M5 16h14M6 16l1.5-5h9L18 16M7 19.5v-3.5M17 19.5v-3.5"],
  ["Brush", "M14 4l6 6-8 8H6v-6z"],
  ["Box", "M3.5 7.5 12 3l8.5 4.5v9L12 21l-8.5-4.5z"],
];

function ServiceEditor({ service, onClose, onSaved }: { service: ServiceRow | "new" | null; onClose: () => void; onSaved: (s?: ServiceRow) => void }) {
  const isNew = service === "new";
  const s = isNew || !service ? null : service;
  const [form, setForm] = useState({ name_en: "", name_sw: "", base_price: "", icon_path: ICONS[0][1] });
  const [loadedFor, setLoadedFor] = useState<string | null>(null);
  const { busy, run } = useAction();

  const key = isNew ? "new" : s?.id ?? null;
  if (key !== loadedFor) {
    setLoadedFor(key);
    setForm(
      s
        ? { name_en: s.name_en, name_sw: s.name_sw, base_price: String(s.base_price), icon_path: s.icon_path }
        : { name_en: "", name_sw: "", base_price: "", icon_path: ICONS[0][1] },
    );
  }

  const valid = form.name_en.trim().length >= 2 && form.name_sw.trim().length >= 2 && Number(form.base_price) >= 0 && form.base_price !== "";

  async function save() {
    const body = { name_en: form.name_en.trim(), name_sw: form.name_sw.trim(), base_price: Number(form.base_price), icon_path: form.icon_path };
    await run("save", async () => {
      const saved = isNew ? await admin.addService(body) : await admin.editService(s!.id, body);
      onSaved(saved);
    }, isNew ? "Service added — now add its common tasks" : "Service saved");
  }

  return (
    <Drawer open={service !== null} onClose={onClose} title={isNew ? "Add a service" : `Edit ${s?.name_en}`} wide>
      <div className="flex flex-col gap-5">
        <Panel title="Service">
          <div className="grid gap-4 sm:grid-cols-2">
            <Field label="Name in English"><input className="kz-input" value={form.name_en} onChange={(e) => setForm({ ...form, name_en: e.target.value })} placeholder="e.g. Painting" /></Field>
            <Field label="Name in Swahili"><input className="kz-input" value={form.name_sw} onChange={(e) => setForm({ ...form, name_sw: e.target.value })} placeholder="e.g. Kupaka rangi" /></Field>
            <Field label="Starting price (TSh)" hint="Used when a worker has not set their own price.">
              <input className="kz-input" inputMode="numeric" value={form.base_price} onChange={(e) => setForm({ ...form, base_price: e.target.value.replace(/\D/g, "") })} placeholder="15000" />
            </Field>
            <Field label="Icon">
              <div className="flex flex-wrap gap-2">
                {ICONS.map(([name, d]) => (
                  <button
                    key={name}
                    type="button"
                    title={name}
                    aria-pressed={form.icon_path === d}
                    onClick={() => setForm({ ...form, icon_path: d })}
                    className={`grid h-10 w-10 place-items-center rounded-xl border ${form.icon_path === d ? "border-brand bg-brand-soft text-brand" : "border-line text-ink2"}`}
                  >
                    <Icon d={d} size={18} />
                  </button>
                ))}
              </div>
            </Field>
          </div>
          <button className="kz-btn kz-btn-primary mt-5" disabled={!valid || busy !== null} onClick={() => void save()}>
            {isNew ? "Add service" : "Save changes"}
          </button>
        </Panel>

        {s && <Tasks service={s} onSaved={onSaved} />}
        {isNew && <p className="font-sans text-[13px] text-ink3">After adding the service you can add its common tasks with typical times and prices.</p>}
      </div>
    </Drawer>
  );
}

const blankTask = { name_en: "", name_sw: "", typical_duration: "", price_min: "", price_max: "" };

function Tasks({ service, onSaved }: { service: ServiceRow; onSaved: (s?: ServiceRow) => void }) {
  const { busy, run } = useAction();
  const [draft, setDraft] = useState(blankTask);
  const [edit, setEdit] = useState<string | null>(null);
  const [row, setRow] = useState(blankTask);

  const ok = (t: typeof blankTask) =>
    t.name_en.trim().length >= 2 && t.name_sw.trim().length >= 2 && t.typical_duration.trim() && t.price_min !== "" && t.price_max !== "" && Number(t.price_max) >= Number(t.price_min);
  const body = (t: typeof blankTask) => ({
    name_en: t.name_en.trim(), name_sw: t.name_sw.trim(), typical_duration: t.typical_duration.trim(),
    price_min: Number(t.price_min), price_max: Number(t.price_max),
  });
  const inputs = (t: typeof blankTask, set: (v: typeof blankTask) => void) => (
    <>
      <input className="kz-input" placeholder="Task (English)" value={t.name_en} onChange={(e) => set({ ...t, name_en: e.target.value })} />
      <input className="kz-input" placeholder="Task (Swahili)" value={t.name_sw} onChange={(e) => set({ ...t, name_sw: e.target.value })} />
      <input className="kz-input" placeholder="Typical time, e.g. 2 hours" value={t.typical_duration} onChange={(e) => set({ ...t, typical_duration: e.target.value })} />
      <div className="flex gap-2">
        <input className="kz-input" inputMode="numeric" placeholder="Min TSh" value={t.price_min} onChange={(e) => set({ ...t, price_min: e.target.value.replace(/\D/g, "") })} />
        <input className="kz-input" inputMode="numeric" placeholder="Max TSh" value={t.price_max} onChange={(e) => set({ ...t, price_max: e.target.value.replace(/\D/g, "") })} />
      </div>
    </>
  );
  const toRow = (t: TaskRow) => ({ name_en: t.name_en, name_sw: t.name_sw, typical_duration: t.typical_duration, price_min: String(t.price_min), price_max: String(t.price_max) });

  return (
    <Panel title={`Common tasks · ${service.tasks.length}`}>
      <ul className="flex flex-col divide-y divide-line">
        {service.tasks.map((t) =>
          edit === t.id ? (
            <li key={t.id} className="grid gap-2 py-3 sm:grid-cols-2">
              {inputs(row, setRow)}
              <div className="flex gap-2 sm:col-span-2">
                <button className="kz-btn kz-btn-primary kz-btn-sm" disabled={!ok(row) || busy !== null} onClick={() => void run(t.id, async () => { onSaved(await admin.editTask(t.id, body(row))); setEdit(null); }, "Task saved")}>Save</button>
                <button className="kz-btn kz-btn-quiet kz-btn-sm" onClick={() => setEdit(null)}>Cancel</button>
              </div>
            </li>
          ) : (
            <li key={t.id} className={`flex flex-wrap items-center gap-3 py-3 ${t.active ? "" : "opacity-60"}`}>
              <div className="min-w-0 flex-1">
                <p className="font-sans text-[14px] font-bold text-ink">{t.name_en} <span className="font-medium text-ink3">· {t.name_sw}</span></p>
                <p className="font-sans text-[12.5px] text-ink2">{t.typical_duration} · {tsh(t.price_min)}–{tsh(t.price_max)}</p>
              </div>
              {!t.active && <Badge>Hidden</Badge>}
              <button className="kz-btn kz-btn-quiet kz-btn-sm" onClick={() => { setRow(toRow(t)); setEdit(t.id); }}>Edit</button>
              <button className="kz-btn kz-btn-quiet kz-btn-sm" disabled={busy === t.id} onClick={() => void run(t.id, async () => onSaved(await admin.editTask(t.id, { active: !t.active })), t.active ? "Task hidden" : "Task shown")}>
                {t.active ? "Hide" : "Show"}
              </button>
            </li>
          ),
        )}
        {service.tasks.length === 0 && <li className="py-3 font-sans text-[13.5px] text-ink3">No tasks yet.</li>}
      </ul>
      <div className="mt-4 rounded-xl border border-dashed border-line p-4">
        <p className="mb-3 font-sans text-[13px] font-bold text-ink">Add a task</p>
        <div className="grid gap-2 sm:grid-cols-2">{inputs(draft, setDraft)}</div>
        <button
          className="kz-btn kz-btn-primary kz-btn-sm mt-3"
          disabled={!ok(draft) || busy !== null}
          onClick={() => void run("add", async () => { onSaved(await admin.addTask(service.id, { ...body(draft), active: true })); setDraft(blankTask); }, "Task added")}
        >
          Add task
        </button>
        {draft.price_min && draft.price_max && Number(draft.price_max) < Number(draft.price_min) && (
          <p className="mt-2 font-sans text-[12.5px] text-danger">The highest price must not be below the lowest.</p>
        )}
      </div>
    </Panel>
  );
}
