"use client";

import { useState } from "react";
import { api, ApiError } from "@/lib/api";
import { useT } from "@/lib/session";
import type { TP } from "@/lib/i18n";

const CATEGORIES: { key: string; label: TP }[] = [
  { key: "no_show", label: ["They did not turn up", "Hakufika"] },
  { key: "quality", label: ["The work was not done properly", "Kazi haikufanyika vizuri"] },
  { key: "behaviour", label: ["Rude or unsafe behaviour", "Tabia mbaya au hatari"] },
  { key: "payment", label: ["Asked for money off the platform", "Aliomba pesa nje ya jukwaa"] },
  { key: "identity", label: ["Not the person on the profile", "Si mtu wa kwenye wasifu"] },
  { key: "other", label: ["Something else", "Jambo lingine"] },
];

/**
 * Reports a person to the trust and safety team.
 *
 * A report is a message to an agent, not an automatic penalty — nothing here
 * suspends anyone, and the copy says so, because a customer who thinks they are
 * pressing a ban button reports differently.
 */
export function ReportDialog({
  subjectId,
  subjectName,
  jobId,
  onClose,
}: {
  subjectId: string;
  subjectName: string;
  jobId?: string;
  onClose: () => void;
}) {
  const t = useT();
  const [category, setCategory] = useState<string | null>(null);
  const [body, setBody] = useState("");
  const [busy, setBusy] = useState(false);
  const [done, setDone] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function submit() {
    if (!category) return;
    setBusy(true);
    setError(null);
    try {
      await api.report({ subject_id: subjectId, job_id: jobId, category, body });
      setDone(true);
    } catch (err) {
      setError(err instanceof ApiError ? err.message : "Could not send the report");
    } finally {
      setBusy(false);
    }
  }

  return (
    <div
      role="dialog"
      aria-modal="true"
      className="fixed inset-0 z-[100] flex items-end justify-center bg-[rgba(8,20,17,.55)] p-0 sm:items-center sm:p-6"
      onClick={(e) => e.target === e.currentTarget && onClose()}
    >
      <div className="kz-up max-h-[90vh] w-full max-w-lg overflow-y-auto rounded-t-3xl bg-surface p-6 sm:rounded-3xl">
        {done ? (
          <>
            <h2 className="font-display text-[22px] font-bold tracking-[-0.02em]">
              {t(["Report sent", "Ripoti imetumwa"] as const)}
            </h2>
            <p className="mt-3 font-sans text-[14px] font-medium leading-[1.6] text-ink2">
              {t([
                "An agent will review it and get in touch if they need more from you. Your name is not shown to the worker.",
                "Afisa atakagua na atakutafuta akihitaji zaidi. Jina lako halionyeshwi kwa mfanyakazi.",
              ] as const)}
            </p>
            <button
              onClick={onClose}
              className="mt-6 min-h-[50px] w-full rounded-full bg-brand font-sans text-[15px] font-bold text-brand-ink"
            >
              {t(["Done", "Sawa"] as const)}
            </button>
          </>
        ) : (
          <>
            <h2 className="font-display text-[22px] font-bold tracking-[-0.02em]">
              {t([`Report ${subjectName}`, `Ripoti ${subjectName}`] as const)}
            </h2>
            <p className="mt-2 font-sans text-[13.5px] font-medium leading-[1.6] text-ink2">
              {t([
                "This goes to a person on the trust and safety team. Nothing happens to the worker automatically.",
                "Hii huenda kwa mtu wa timu ya usalama. Hakuna kinachomtokea mfanyakazi kiotomatiki.",
              ] as const)}
            </p>

            <fieldset className="mt-5">
              <legend className="mb-3 font-sans text-[12px] font-extrabold uppercase tracking-[0.07em] text-ink3">
                {t(["What happened?", "Nini kilitokea?"] as const)}
              </legend>
              <div className="flex flex-col gap-2">
                {CATEGORIES.map((c) => (
                  <button
                    key={c.key}
                    onClick={() => setCategory(c.key)}
                    aria-pressed={category === c.key}
                    className={`flex min-h-[50px] items-center rounded-2xl border px-4 text-left font-sans text-[14px] font-semibold transition-colors ${
                      category === c.key
                        ? "border-brand bg-brand-soft text-brand"
                        : "border-line bg-surface text-ink hover:border-ink3"
                    }`}
                  >
                    {t(c.label)}
                  </button>
                ))}
              </div>
            </fieldset>

            <label className="mt-5 block">
              <span className="mb-2 block font-sans text-[13px] font-bold">
                {t(["Tell us more", "Tueleze zaidi"] as const)}
              </span>
              <textarea
                rows={4}
                value={body}
                onChange={(e) => setBody(e.target.value)}
                placeholder={t([
                  "What happened, and when?",
                  "Nini kilitokea, na lini?",
                ] as const)}
                className="w-full resize-none rounded-2xl border border-line bg-surface2 p-4 font-sans text-[14px] font-medium leading-[1.6] outline-none focus:border-brand focus:bg-surface"
              />
            </label>

            {error && (
              <p
                role="alert"
                className="mt-3 rounded-xl border border-danger bg-danger-soft p-3 font-sans text-[13px] font-semibold text-danger"
              >
                {error}
              </p>
            )}

            <div className="mt-5 flex gap-3">
              <button
                onClick={onClose}
                className="min-h-[50px] flex-1 rounded-full border border-line font-sans text-[14px] font-bold text-ink2"
              >
                {t(["Cancel", "Ghairi"] as const)}
              </button>
              <button
                onClick={submit}
                disabled={busy || !category || body.trim().length < 5}
                className="min-h-[50px] flex-[2] rounded-full bg-danger font-sans text-[14px] font-bold text-on-danger disabled:bg-surface3 disabled:text-ink3"
              >
                {t(["Send report", "Tuma ripoti"] as const)}
              </button>
            </div>
          </>
        )}
      </div>
    </div>
  );
}
