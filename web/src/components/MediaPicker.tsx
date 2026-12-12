"use client";

import { useRef, useState } from "react";
import { ApiError, api, mediaSrc } from "@/lib/api";
import { useT } from "@/lib/session";
import type { Media } from "@/lib/types";
import { C } from "@/lib/copy";

/**
 * Pick files, upload them, show what was taken.
 *
 * Uploading happens here, on selection, rather than at submit: a slow upload
 * should not sit between the customer pressing Post and the job existing, and
 * a file the server has already refused should say so while there is still a
 * screen to fix it on. The parent is handed ids, which is all a job or a
 * verification request ever stores.
 */
export function MediaPicker({
  kind,
  value,
  onChange,
  max = 6,
  label,
  hint,
  accept,
}: {
  kind: Media["kind"];
  value: Media[];
  onChange: (next: Media[]) => void;
  max?: number;
  label: string;
  hint?: string;
  accept?: string;
}) {
  const t = useT();
  const input = useRef<HTMLInputElement>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const full = value.length >= max;

  async function take(files: FileList | null) {
    if (!files?.length) return;
    setError(null);
    setBusy(true);
    const room = max - value.length;
    const added: Media[] = [];
    try {
      for (const file of Array.from(files).slice(0, room)) {
        added.push(await api.upload(file, kind));
      }
      // One update at the end: a picker that re-renders per file makes the
      // order jump around while the uploads are still in flight.
      onChange([...value, ...added.filter((a) => !value.some((v) => v.id === a.id))]);
    } catch (e) {
      setError(
        e instanceof ApiError
          ? e.message
          : t(["That file could not be uploaded.", "Faili hilo halikuweza kupakiwa."] as const),
      );
      if (added.length) onChange([...value, ...added]);
    } finally {
      setBusy(false);
      if (input.current) input.current.value = "";
    }
  }

  async function drop(item: Media) {
    onChange(value.filter((v) => v.id !== item.id));
    // Best effort: an asset nothing references is litter, but failing to bin it
    // must not fail the screen the person is still filling in.
    await api.deleteMedia(item.id).catch(() => undefined);
  }

  return (
    <div className="flex flex-col gap-2">
      <input
        ref={input}
        type="file"
        multiple={max > 1}
        accept={accept ?? "image/*"}
        onChange={(e) => void take(e.target.files)}
        className="hidden"
        data-testid={`media-input-${kind}`}
      />

      <div className="flex flex-wrap gap-2">
        {value.map((item) => (
          <figure
            key={item.id}
            className="group relative h-[86px] w-[86px] overflow-hidden rounded-2xl border border-line bg-surface2"
          >
            {item.content_type === "application/pdf" ? (
              <span className="grid h-full w-full place-items-center px-1 text-center font-sans text-[11px] font-bold text-ink2">
                PDF
              </span>
            ) : (
              /* eslint-disable-next-line @next/next/no-img-element -- the URL
                 is signed and expires; the optimiser would cache it past that. */
              <img
                src={mediaSrc(item.url)}
                alt=""
                className="h-full w-full object-cover"
              />
            )}
            <button
              type="button"
              onClick={() => void drop(item)}
              aria-label={t(C.removePhoto)}
              className="absolute right-1 top-1 grid h-[26px] w-[26px] place-items-center rounded-full bg-ink/75 font-sans text-[15px] font-bold leading-none text-bg"
            >
              ×
            </button>
          </figure>
        ))}

        {!full && (
          <button
            type="button"
            disabled={busy}
            onClick={() => input.current?.click()}
            data-testid={`media-add-${kind}`}
            className="grid h-[86px] w-[86px] place-items-center rounded-2xl border border-dashed border-line bg-surface2 font-sans text-[12px] font-bold text-ink2 disabled:opacity-60"
          >
            {busy ? t(C.uploading) : `+ ${label}`}
          </button>
        )}
      </div>

      {hint && !error && (
        <p className="font-sans text-[11.5px] font-medium text-ink3">{hint}</p>
      )}
      {error && (
        <p
          role="alert"
          className="font-sans text-[11.5px] font-semibold text-danger"
        >
          {error}
        </p>
      )}
    </div>
  );
}
