"use client";

import dynamic from "next/dynamic";
import { useCallback, useEffect, useState } from "react";
import { CHECK, Icon, PIN, SHIELD, WARNING } from "./Icon";
import { api, ApiError, mediaSrc } from "@/lib/api";
import { useT } from "@/lib/session";
import type { CitizenshipDocument, IdentityStatus, Registration } from "@/lib/types";

const LiveMap = dynamic(() => import("./landing/LandingMaps").then((m) => m.LiveMap), {
  ssr: false,
  loading: () => <div className="kz-shimmer h-full w-full" />,
});

const DOC_LABEL: Record<CitizenshipDocument, readonly [string, string]> = {
  national_id: ["National ID (NIDA)", "Kitambulisho cha Taifa"],
  passport: ["Passport", "Pasipoti"],
  voter_id: ["Voter's ID", "Kitambulisho cha Mpiga Kura"],
  birth_certificate: ["Birth certificate", "Cheti cha Kuzaliwa"],
};

/** Metres between two points — how far the pin sits from the phone's own fix. */
function metres(a: [number, number], b: [number, number]) {
  const r = 6_371_000;
  const toRad = (d: number) => (d * Math.PI) / 180;
  const dLat = toRad(b[0] - a[0]);
  const dLng = toRad(b[1] - a[1]);
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(toRad(a[0])) * Math.cos(toRad(b[0])) * Math.sin(dLng / 2) ** 2;
  return 2 * r * Math.asin(Math.sqrt(h));
}

/**
 * Registrations waiting for an administrator.
 *
 * Nobody can hire or work until one of these is approved, so it sits at the
 * top of the admin panel. The reviewer sees the document, the pinned home and
 * how far that pin is from where the phone actually was when it was placed.
 */
export function RegistrationQueue({
  status = "pending",
  query = "",
  bare = false,
  pageSize = 10,
}: {
  status?: IdentityStatus;
  query?: string;
  /** Inside the admin console, which supplies its own heading and filters. */
  bare?: boolean;
  pageSize?: number;
} = {}) {
  const t = useT();
  const [rows, setRows] = useState<Registration[] | null>(null);
  const [shown, setShown] = useState(pageSize);

  const load = useCallback(() => {
    setRows(null);
    void api
      .registrations(status)
      .then(setRows)
      .catch(() => setRows([]));
  }, [status]);

  useEffect(load, [load]);
  useEffect(() => setShown(pageSize), [status, query, pageSize]);

  const q = query.trim().toLowerCase();
  const filtered = (rows ?? []).filter(
    (r) => !q || `${r.user_name} ${r.user_phone} ${r.place_label ?? ""} ${r.document_number ?? ""}`.toLowerCase().includes(q),
  );

  return (
    <section>
      <div className={`mb-3 flex items-baseline justify-between ${bare ? "hidden" : ""}`}>
        <h2 className="font-display text-[18px] font-bold tracking-[-0.02em]">
          {t(["Registrations to review", "Usajili wa kukagua"] as const)}
          {rows && rows.length > 0 && (
            <span className="ml-2 rounded-full bg-accent px-[9px] py-[2px] align-middle font-sans text-[12px] font-extrabold text-[#2b1d00]">
              {rows.length}
            </span>
          )}
        </h2>
      </div>
      {rows === null ? (
        <div className="kz-shimmer h-40 rounded-2xl" />
      ) : filtered.length === 0 ? (
        <p className="flex items-center gap-2 rounded-2xl border border-line bg-surface px-5 py-4 font-sans text-[14px] font-semibold text-ink2">
          <Icon d={CHECK} size={16} width={2.6} className="text-success" />
          {q
            ? t(["No registrations match your search.", "Hakuna usajili unaolingana."] as const)
            : status === "pending"
              ? t(["Nobody is waiting. All registrations are decided.", "Hakuna anayesubiri. Usajili wote umeamuliwa."] as const)
              : t(["Nothing here yet.", "Hakuna kitu bado."] as const)}
        </p>
      ) : (
        <div className="flex flex-col gap-4">
          {filtered.slice(0, shown).map((r) => (
            <Item key={r.id} row={r} onDone={load} />
          ))}
          {filtered.length > shown && (
            <button onClick={() => setShown((n) => n + pageSize)} className="kz-btn kz-btn-secondary self-center">
              {t([`Show more (${filtered.length - shown} left)`, `Onyesha zaidi (${filtered.length - shown})`] as const)}
            </button>
          )}
        </div>
      )}
    </section>
  );
}

function Item({ row, onDone }: { row: Registration; onDone: () => void }) {
  const t = useT();
  const [rejecting, setRejecting] = useState(false);
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const gap = row.gps_lat !== null && row.gps_lng !== null ? metres([row.lat, row.lng], [row.gps_lat, row.gps_lng]) : null;
  const far = gap !== null && gap > 1500;
  const isImage = row.document_content_type?.startsWith("image/");

  async function act(kind: "approve" | "reject") {
    setBusy(true);
    setError(null);
    try {
      if (kind === "approve") await api.approveRegistration(row.id);
      else await api.rejectRegistration(row.id, reason.trim());
      onDone();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : "Could not save the decision");
      setBusy(false);
    }
  }

  return (
    <article className="overflow-hidden rounded-2xl border border-line bg-surface shadow-[var(--shadowSm)]">
      <header className="flex flex-wrap items-center justify-between gap-3 border-b border-line px-5 py-4">
        <div>
          <p className="font-sans text-[16px] font-bold text-ink">{row.user_name}</p>
          <p className="font-sans text-[13px] font-medium text-ink2">
            {row.user_phone} · {t(["submitted", "imetumwa"] as const)}{" "}
            {new Date(row.submitted_at).toLocaleString("en-GB", { day: "2-digit", month: "short", hour: "2-digit", minute: "2-digit" })}
          </p>
        </div>
        <span className="inline-flex items-center gap-[6px] rounded-full bg-brand-soft px-3 py-1 font-sans text-[12.5px] font-bold text-brand">
          <Icon d={SHIELD} size={13} width={2.2} />
          {t(DOC_LABEL[row.document_type])}
          {row.document_number && <span className="font-semibold text-ink2">· {row.document_number}</span>}
        </span>
      </header>

      <div className="grid gap-px bg-line md:grid-cols-2">
        <div className="bg-surface p-4">
          <p className="mb-2 font-sans text-[12px] font-bold uppercase tracking-[0.06em] text-ink3">{t(["Document", "Hati"] as const)}</p>
          {row.document_url && isImage ? (
            <a href={mediaSrc(row.document_url)} target="_blank" rel="noreferrer" className="block">
              {/* eslint-disable-next-line @next/next/no-img-element -- signed, short-lived URL */}
              <img src={mediaSrc(row.document_url)} alt={t(["Citizenship document", "Hati ya uraia"] as const)} className="h-56 w-full rounded-xl border border-line bg-surface2 object-contain" />
            </a>
          ) : row.document_url ? (
            <a href={mediaSrc(row.document_url)} target="_blank" rel="noreferrer" className="kz-btn kz-btn-secondary">
              {t(["Open PDF document", "Fungua hati ya PDF"] as const)}
            </a>
          ) : null}
        </div>
        <div className="bg-surface p-4">
          <p className="mb-2 font-sans text-[12px] font-bold uppercase tracking-[0.06em] text-ink3">{t(["Home location", "Mahali anapoishi"] as const)}</p>
          <div className="h-44 overflow-hidden rounded-xl border border-line">
            <LiveMap points={[{ id: row.id, lat: row.lat, lng: row.lng, label: row.place_label ?? "" }]} center={[row.lat, row.lng]} zoom={16} />
          </div>
          <p className="mt-2 flex items-start gap-2 font-sans text-[13.5px] font-semibold text-ink">
            <Icon d={PIN} size={15} width={2.2} className="mt-[2px] flex-none text-brand" />
            {row.place_label ?? `${row.lat.toFixed(5)}, ${row.lng.toFixed(5)}`}
          </p>
          {gap !== null && (
            <p className={`mt-1 flex items-center gap-2 font-sans text-[12.5px] font-semibold ${far ? "text-danger" : "text-ink3"}`}>
              {far && <Icon d={WARNING} size={13} width={2.4} />}
              {t([
                `Pin is ${gap < 1000 ? `${Math.round(gap)} m` : `${(gap / 1000).toFixed(1)} km`} from the phone's location`,
                `Alama iko ${gap < 1000 ? `mita ${Math.round(gap)}` : `km ${(gap / 1000).toFixed(1)}`} kutoka mahali simu ilipo`,
              ] as const)}
              {row.accuracy_m !== null && ` (±${Math.round(row.accuracy_m)} m)`}
            </p>
          )}
        </div>
      </div>

      <footer className="border-t border-line px-5 py-4">
        {row.status !== "pending" ? (
          <p className="flex flex-wrap items-center gap-2 font-sans text-[13.5px] font-semibold text-ink2">
            <span className={`rounded-full px-[10px] py-[3px] text-[12px] font-bold ${row.status === "approved" ? "bg-success-soft text-success" : "bg-danger-soft text-danger"}`}>
              {row.status === "approved" ? t(["Approved", "Imeidhinishwa"] as const) : t(["Rejected", "Imekataliwa"] as const)}
            </span>
            {row.decided_at && new Date(row.decided_at).toLocaleString("en-GB", { day: "2-digit", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit" })}
            {row.review_note && <span className="text-ink">· “{row.review_note}”</span>}
          </p>
        ) : rejecting ? (
          <div className="flex flex-col gap-3">
            <textarea
              value={reason}
              onChange={(e) => setReason(e.target.value)}
              rows={2}
              placeholder={t(["Tell them what to fix, e.g. the photo is blurry", "Mweleze arekebishe nini"] as const)}
              className="kz-input min-h-[72px] py-3"
            />
            <div className="flex flex-wrap gap-2">
              <button disabled={busy || reason.trim().length < 3} onClick={() => void act("reject")} className="kz-btn bg-danger text-on-danger hover:text-on-danger disabled:opacity-50">
                {t(["Send rejection", "Tuma kukataa"] as const)}
              </button>
              <button onClick={() => setRejecting(false)} className="kz-btn kz-btn-secondary">
                {t(["Cancel", "Ghairi"] as const)}
              </button>
            </div>
          </div>
        ) : (
          <div className="flex flex-wrap gap-2">
            <button disabled={busy} onClick={() => void act("approve")} className="kz-btn kz-btn-primary">
              <Icon d={CHECK} size={16} width={2.6} />
              {t(["Approve", "Idhinisha"] as const)}
            </button>
            <button disabled={busy} onClick={() => setRejecting(true)} className="kz-btn kz-btn-secondary">
              {t(["Reject…", "Kataa…"] as const)}
            </button>
          </div>
        )}
        {error && <p className="mt-2 font-sans text-[13px] font-semibold text-danger">{error}</p>}
      </footer>
    </article>
  );
}
