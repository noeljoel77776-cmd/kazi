"use client";

import { useEffect, useState } from "react";
import { CHECK, Icon, PIN } from "./Icon";
import { api, ApiError } from "@/lib/api";
import { serviceName } from "@/lib/labels";
import { useSession, useT } from "@/lib/session";
import type { Service, Worker } from "@/lib/types";

const MAX_SKILLS = 6;

/**
 * What customers read on a worker's profile — headline, about, how far they
 * travel, the trades they offer — and the way to change each.
 *
 * A new skill starts "being checked": it brings matching jobs straight away,
 * but the tick customers trust appears only once KAZI has confirmed it.
 */
export function WorkProfileEditor({ worker, onChange }: { worker: Worker; onChange: (w: Worker) => void }) {
  const t = useT();
  const { lang } = useSession();
  const [editing, setEditing] = useState<"profile" | "skills" | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const [headline, setHeadline] = useState(worker.headline);
  const [bio, setBio] = useState(worker.bio ?? "");
  const [radius, setRadius] = useState(Math.round(worker.service_radius_km ?? 10));
  const [services, setServices] = useState<Service[]>([]);
  const [picked, setPicked] = useState<string[]>(worker.skills.map((s) => s.slug));

  useEffect(() => {
    if (editing === "skills" && services.length === 0) void api.services().then(setServices).catch(() => {});
  }, [editing, services.length]);

  function start(which: "profile" | "skills") {
    setError(null);
    setHeadline(worker.headline);
    setBio(worker.bio ?? "");
    setRadius(Math.round(worker.service_radius_km ?? 10));
    setPicked(worker.skills.map((s) => s.slug));
    setEditing(which);
  }

  async function save(action: () => Promise<Worker>) {
    setBusy(true);
    setError(null);
    try {
      onChange(await action());
      setEditing(null);
    } catch (err) {
      setError(err instanceof ApiError ? err.message : t(["Could not save", "Imeshindwa kuhifadhi"] as const));
    } finally {
      setBusy(false);
    }
  }

  const input =
    "w-full rounded-2xl border border-line bg-surface2 px-4 py-3 font-sans text-[15px] font-medium text-ink outline-none focus:border-brand focus:bg-surface";
  const unchecked = worker.skills.some((s) => !s.verified);

  return (
    <section className="grid gap-4 lg:grid-cols-2">
      {/* Profile */}
      <div className="rounded-3xl border border-line bg-surface p-6">
        <div className="mb-3 flex items-center justify-between">
          <h2 className="font-display text-[19px] font-bold tracking-[-0.02em]">{t(["Your profile", "Wasifu wako"] as const)}</h2>
          {editing !== "profile" && (
            <button onClick={() => start("profile")} className="font-sans text-[14px] font-bold text-brand hover:underline">
              {t(["Edit", "Hariri"] as const)}
            </button>
          )}
        </div>
        {editing === "profile" ? (
          <div className="flex flex-col gap-3">
            <label>
              <span className="mb-1 block font-sans text-[13px] font-bold">{t(["Headline", "Kichwa"] as const)}</span>
              <input value={headline} maxLength={160} onChange={(e) => setHeadline(e.target.value)} className={input} />
            </label>
            <label>
              <span className="mb-1 block font-sans text-[13px] font-bold">{t(["About your work", "Kuhusu kazi yako"] as const)}</span>
              <textarea
                value={bio}
                maxLength={1000}
                rows={4}
                onChange={(e) => setBio(e.target.value)}
                placeholder={t(["Years of experience, tools you bring, areas you know", "Miaka ya uzoefu, vifaa unavyoleta, maeneo unayoyajua"] as const)}
                className={input}
              />
            </label>
            <label>
              <span className="mb-1 flex justify-between font-sans text-[13px] font-bold">
                {t(["How far you travel", "Umbali unaosafiri"] as const)}
                <span className="text-brand">{radius} km</span>
              </span>
              <input type="range" min={1} max={50} value={radius} onChange={(e) => setRadius(Number(e.target.value))} className="w-full accent-[var(--brand)]" />
            </label>
            <div className="mt-1 flex gap-2">
              <button onClick={() => setEditing(null)} className="kz-btn kz-btn-secondary flex-1">{t(["Cancel", "Ghairi"] as const)}</button>
              <button
                disabled={busy || headline.trim().length < 3}
                onClick={() => void save(() => api.editWorkerProfile({ headline: headline.trim(), bio: bio.trim(), service_radius_km: radius }))}
                className="kz-btn kz-btn-primary flex-[2]"
              >
                {t(["Save", "Hifadhi"] as const)}
              </button>
            </div>
          </div>
        ) : (
          <>
            <p className="font-sans text-[15.5px] font-bold text-ink">{worker.headline}</p>
            <p className={`mt-1 font-sans text-[14px] leading-[1.55] ${worker.bio ? "text-ink2" : "text-ink3"}`}>
              {worker.bio ||
                t([
                  "Add a few words about your experience — customers pick workers they know something about.",
                  "Ongeza maneno machache kuhusu uzoefu wako — wateja huchagua wanaowafahamu.",
                ] as const)}
            </p>
            <p className="mt-3 flex items-center gap-2 font-sans text-[13.5px] font-semibold text-ink2">
              <Icon d={PIN} size={15} width={2.2} className="text-ink3" />
              {t([`Travels up to ${Math.round(worker.service_radius_km ?? 10)} km`, `Husafiri hadi km ${Math.round(worker.service_radius_km ?? 10)}`] as const)}
            </p>
          </>
        )}
        {error && editing === "profile" && <p className="mt-3 font-sans text-[13px] font-semibold text-danger">{error}</p>}
      </div>

      {/* Skills */}
      <div className="rounded-3xl border border-line bg-surface p-6">
        <div className="mb-3 flex items-center justify-between">
          <h2 className="font-display text-[19px] font-bold tracking-[-0.02em]">{t(["Your skills", "Ujuzi wako"] as const)}</h2>
          {editing !== "skills" && (
            <button onClick={() => start("skills")} className="font-sans text-[14px] font-bold text-brand hover:underline">
              {t(["Add or remove", "Ongeza au ondoa"] as const)}
            </button>
          )}
        </div>
        {editing === "skills" ? (
          <div>
            <p className="mb-3 font-sans text-[13px] font-medium text-ink2">
              {t([`Pick up to ${MAX_SKILLS}. ${picked.length} selected.`, `Chagua hadi ${MAX_SKILLS}. Umechagua ${picked.length}.`] as const)}
            </p>
            <div className="flex flex-wrap gap-2">
              {services.length === 0 && <div className="kz-shimmer h-10 w-full rounded-2xl" />}
              {services.map((s) => {
                const on = picked.includes(s.slug);
                return (
                  <button
                    key={s.slug}
                    aria-pressed={on}
                    onClick={() =>
                      setPicked((p) =>
                        on ? (p.length > 1 ? p.filter((x) => x !== s.slug) : p) : p.length < MAX_SKILLS ? [...p, s.slug] : p,
                      )
                    }
                    className={`rounded-full border px-4 py-2 font-sans text-[13.5px] font-bold transition-colors ${
                      on ? "border-brand bg-brand text-brand-ink" : "border-line bg-surface text-ink hover:border-brand"
                    }`}
                  >
                    {serviceName(s, lang)}
                  </button>
                );
              })}
            </div>
            <div className="mt-4 flex gap-2">
              <button onClick={() => setEditing(null)} className="kz-btn kz-btn-secondary flex-1">{t(["Cancel", "Ghairi"] as const)}</button>
              <button disabled={busy} onClick={() => void save(() => api.setSkills(picked))} className="kz-btn kz-btn-primary flex-[2]">
                {t(["Save skills", "Hifadhi ujuzi"] as const)}
              </button>
            </div>
          </div>
        ) : (
          <>
            <ul className="flex flex-wrap gap-2">
              {worker.skills.map((s) => (
                <li
                  key={s.slug}
                  className={`flex items-center gap-2 rounded-full border px-3 py-[7px] font-sans text-[13.5px] font-bold ${
                    s.verified ? "border-transparent bg-brand-soft text-ink" : "border-line bg-surface text-ink"
                  }`}
                >
                  {lang === "sw" ? s.name_sw : s.name_en}
                  {s.verified ? (
                    <span className="grid h-[18px] w-[18px] place-items-center rounded-full bg-brand text-brand-ink" title={t(["Checked by KAZI", "Imekaguliwa na KAZI"] as const)}>
                      <Icon d={CHECK} size={11} width={3} />
                    </span>
                  ) : (
                    <span className="font-sans text-[12px] font-bold text-accent-ink">{t(["Being checked", "Inakaguliwa"] as const)}</span>
                  )}
                </li>
              ))}
            </ul>
            {unchecked && (
              <p className="mt-3 font-sans text-[12.5px] font-medium leading-[1.5] text-ink3">
                {t([
                  "You get jobs in a new skill straight away. Customers see the tick once KAZI has checked it.",
                  "Unapata kazi za ujuzi mpya mara moja. Wateja wataona alama baada ya KAZI kuukagua.",
                ] as const)}
              </p>
            )}
          </>
        )}
        {error && editing === "skills" && <p className="mt-3 font-sans text-[13px] font-semibold text-danger">{error}</p>}
      </div>
    </section>
  );
}
