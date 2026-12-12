"use client";

import { useEffect, useState } from "react";
import { Card } from "@/components/ui";
import { api } from "@/lib/api";
import { useT } from "@/lib/session";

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
export function FeatureSwitches() {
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
      <h2 className="mb-1 font-display text-[18px] font-bold tracking-[-0.02em]">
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
