"use client";

import { useEffect, useState } from "react";
import { api, ApiError } from "@/lib/api";
import { useSession, useT } from "@/lib/session";
import type { CancelReason } from "@/lib/types";

/**
 * Asks why, then cancels — the way ride-hailing apps do it.
 *
 * The reasons come from the API for this person's side of the job, in both
 * languages; "Something else" needs a few words. The other person is shown
 * the reason, and it is kept so cancellations can be counted by cause.
 */
export function CancelDialog({
  jobId,
  onClose,
  onCancelled,
}: {
  jobId: string;
  onClose: () => void;
  onCancelled: () => void;
}) {
  const t = useT();
  const { lang } = useSession();
  const [reasons, setReasons] = useState<CancelReason[] | null>(null);
  const [picked, setPicked] = useState<CancelReason | null>(null);
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    api
      .cancelReasons(jobId)
      .then(setReasons)
      .catch((e: Error) => setError(e.message));
  }, [jobId]);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => e.key === "Escape" && !busy && onClose();
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [busy, onClose]);

  const ready = !!picked && (!picked.needs_note || note.trim().length >= 3) && !busy;

  async function submit() {
    if (!picked) return;
    setBusy(true);
    setError(null);
    try {
      await api.cancelJob(jobId, picked.code, note.trim() || undefined);
      onCancelled();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : "Could not cancel the job");
      setBusy(false);
    }
  }

  return (
    <div
      role="dialog"
      aria-modal="true"
      aria-labelledby="cancel-title"
      className="fixed inset-0 z-[100] flex items-end justify-center bg-[rgba(8,20,17,.55)] p-0 sm:items-center sm:p-6"
      onClick={(e) => e.target === e.currentTarget && !busy && onClose()}
    >
      <div className="kz-up max-h-[90vh] w-full max-w-lg overflow-y-auto rounded-t-3xl bg-surface p-6 sm:rounded-3xl">
        <h2 id="cancel-title" className="font-display text-[22px] font-bold tracking-[-0.02em]">
          {t(["Why are you cancelling?", "Kwa nini unasitisha?"] as const)}
        </h2>
        <p className="mt-1 font-sans text-[13.5px] font-medium text-ink2">
          {t(["The other person sees your reason.", "Mwenzako ataona sababu yako."] as const)}
        </p>

        {reasons === null && !error ? (
          <div className="mt-5 flex flex-col gap-2">
            {[0, 1, 2, 3, 4].map((i) => (
              <div key={i} className="kz-shimmer h-[50px] rounded-2xl" />
            ))}
          </div>
        ) : (
          <fieldset className="mt-5">
            <legend className="sr-only">{t(["Reason", "Sababu"] as const)}</legend>
            <div className="flex flex-col gap-2">
              {(reasons ?? []).map((r) => {
                const on = picked?.code === r.code;
                return (
                  <button
                    key={r.code}
                    onClick={() => setPicked(r)}
                    disabled={busy}
                    aria-pressed={on}
                    className={`flex min-h-[50px] items-center justify-between gap-3 rounded-2xl border px-4 text-left font-sans text-[14px] font-semibold transition-colors ${
                      on ? "border-danger bg-danger-soft text-danger" : "border-line bg-surface text-ink hover:border-ink3"
                    }`}
                  >
                    {lang === "sw" ? r.label_sw : r.label_en}
                    <span
                      aria-hidden
                      className={`grid h-5 w-5 flex-none place-items-center rounded-full border-2 ${
                        on ? "border-danger bg-danger" : "border-line"
                      }`}
                    >
                      {on && <span className="h-1.5 w-1.5 rounded-full bg-white" />}
                    </span>
                  </button>
                );
              })}
            </div>
          </fieldset>
        )}

        {picked?.needs_note && (
          <label className="mt-4 block">
            <span className="mb-2 block font-sans text-[13px] font-bold">
              {t(["What happened?", "Nini kilitokea?"] as const)}
            </span>
            <textarea
              autoFocus
              rows={3}
              maxLength={300}
              value={note}
              onChange={(e) => setNote(e.target.value)}
              placeholder={t(["Tell them what happened", "Waeleze kilichotokea"] as const)}
              className="w-full resize-none rounded-2xl border border-line bg-surface2 p-4 font-sans text-[14px] font-medium leading-[1.6] outline-none focus:border-brand focus:bg-surface"
            />
          </label>
        )}

        {error && (
          <p role="alert" className="mt-3 rounded-xl border border-danger bg-danger-soft p-3 font-sans text-[13px] font-semibold text-danger">
            {error}
          </p>
        )}

        <div className="mt-6 flex flex-col-reverse gap-2 sm:flex-row">
          <button
            onClick={onClose}
            disabled={busy}
            className="min-h-[50px] flex-1 rounded-full border border-line font-sans text-[15px] font-bold text-ink hover:border-ink3"
          >
            {t(["Keep the job", "Endelea na kazi"] as const)}
          </button>
          <button
            onClick={() => void submit()}
            disabled={!ready}
            className="min-h-[50px] flex-1 rounded-full bg-danger font-sans text-[15px] font-bold text-white disabled:opacity-40"
          >
            {busy ? t(["Cancelling…", "Inasitisha…"] as const) : t(["Cancel job", "Sitisha kazi"] as const)}
          </button>
        </div>
      </div>
    </div>
  );
}
