"use client";

import Link from "next/link";
import { useParams, useRouter } from "next/navigation";
import { useEffect, useState } from "react";
import {
  BADGE_CHECK,
  BRIEFCASE,
  CASH,
  CHECK,
  Icon,
  PIN,
  Star,
  VerifiedBadge,
} from "@/components/Icon";
import { KaziMap } from "@/components/KaziMap";
import { ReportDialog } from "@/components/ReportDialog";
import { api } from "@/lib/api";
import { tsh } from "@/lib/domain";
import { useCustomerLocation } from "@/lib/location";
import { serviceName, VERIFICATION_LABEL } from "@/lib/labels";
import { useSession, useT } from "@/lib/session";
import type { Review, Worker, WorkerRecord } from "@/lib/types";

export default function WorkerPage() {
  const { id } = useParams<{ id: string }>();
  const router = useRouter();
  const { lang, theme, isWorker } = useSession();
  const { coords, ready } = useCustomerLocation();
  const t = useT();

  const [worker, setWorker] = useState<Worker | null>(null);
  const [reviews, setReviews] = useState<Review[]>([]);
  const [missing, setMissing] = useState(false);
  const [reporting, setReporting] = useState(false);

  useEffect(() => {
    void (async () => {
      try {
        const [w, r] = await Promise.all([
          api.worker(id),
          api.workerReviews(id).catch(() => []),
        ]);
        setWorker(w);
        setReviews(r);
      } catch {
        setMissing(true);
      }
    })();
  }, [id]);

  if (missing) {
    return (
      <div className="mx-auto max-w-lg rounded-3xl border border-dashed border-line p-12 text-center">
        <p className="font-sans text-[15px] font-semibold text-ink2">
          {t([
            "That worker is no longer available.",
            "Mfanyakazi huyo hayupo tena.",
          ] as const)}
        </p>
        <Link href="/workers" className="no-underline">
          <span className="mt-5 inline-flex min-h-[46px] items-center rounded-full bg-brand px-6 font-sans text-[14px] font-bold text-brand-ink">
            {t(["Browse workers", "Angalia wafanyakazi"] as const)}
          </span>
        </Link>
      </div>
    );
  }

  if (!worker) return <div className="kz-shimmer h-96 rounded-3xl" />;

  const available = worker.availability === "available";
  const topSkill = worker.skills[0];
  const price =
    worker.quoted_price ?? worker.price_items[0]?.amount ?? null;

  return (
    <div className="mx-auto flex max-w-3xl flex-col gap-5 pb-4">
      <button
        onClick={() => router.back()}
        className="flex w-fit items-center gap-1 font-sans text-[13.5px] font-bold text-ink2 hover:text-ink"
      >
        ← {t(["Back", "Rudi"] as const)}
      </button>

      {/* Hero: who they are, how good they are, and the one action — together,
          rather than a headline and a slab of button further down the page. */}
      <section className="overflow-hidden rounded-3xl border border-line bg-surface">
        <div className="flex flex-col gap-5 p-6 sm:flex-row sm:items-center">
          <div className="flex items-center gap-4">
            <span className="grid h-20 w-20 flex-none place-items-center rounded-full bg-brand-soft font-display text-[26px] font-extrabold text-brand">
              {worker.initials}
            </span>
            <div className="min-w-0 sm:hidden">
              <NameBlock worker={worker} lang={lang} />
            </div>
          </div>

          <div className="hidden min-w-0 flex-1 sm:block">
            <NameBlock worker={worker} lang={lang} />
          </div>

          <div className="flex-none sm:text-right">
            {price !== null && (
              <p className="font-display text-[26px] font-extrabold leading-none tracking-[-0.03em] text-ink">
                {tsh(price)}
              </p>
            )}
            <p className="mt-1 font-sans text-[12px] font-semibold text-ink3">
              {topSkill
                ? t([
                    `${serviceName(topSkill, "en")} · typical job`,
                    `${serviceName(topSkill, "sw")} · kazi ya kawaida`,
                  ] as const)
                : ""}
            </p>
          </div>
        </div>

        <dl className="grid grid-cols-3 border-t border-line">
          <Stat
            icon={<Star size={15} />}
            value={worker.rating.toFixed(2)}
            label={t([`${worker.rating_count} reviews`, `maoni ${worker.rating_count}`] as const)}
          />
          <Stat
            icon={<Icon d={BRIEFCASE} size={15} width={2} className="text-ink3" />}
            value={worker.completed_jobs.toLocaleString("en-US")}
            label={t(["jobs done", "kazi zilizofanyika"] as const)}
            bordered
          />
          <Stat
            icon={<Icon d={PIN} size={15} width={2} className="text-ink3" />}
            value={
              worker.distance_km !== null ? `${worker.distance_km} km` : "—"
            }
            label={
              worker.eta_minutes !== null
                ? t([`${worker.eta_minutes} min away`, `dk ${worker.eta_minutes} mbali`] as const)
                : t(["distance", "umbali"] as const)
            }
          />
        </dl>

        <div className="border-t border-line p-5">
          <div className="mb-4 flex items-center gap-2">
            {/* The same four states as the app: "Active now" only when the
                worker has been heard from lately; "Available" is the switch
                left on, not proof they are at their phone this minute. */}
            <span
              className={`h-2 w-2 rounded-full ${
                available ? "bg-success" : worker.presence === "on_a_job" ? "bg-accent" : "bg-ink3"
              }`}
            />
            <span className="font-sans text-[13px] font-semibold text-ink2">
              {worker.presence === "active"
                ? t(["Active now", "Yupo mtandaoni"] as const)
                : worker.presence === "available"
                  ? t(["Available", "Anapatikana"] as const)
                  : worker.presence === "on_a_job"
                    ? t(["On another job", "Ana kazi nyingine"] as const)
                    : t(["Offline", "Hayupo"] as const)}
            </span>
          </div>
          {topSkill && !isWorker && (
            <Link
              href={`/jobs/new?service=${topSkill.slug}&worker=${worker.id}`}
              className="no-underline"
            >
              <span className="flex min-h-[52px] w-full items-center justify-center rounded-full bg-brand font-sans text-[15px] font-bold text-brand-ink hover:bg-brand-deep">
                {t([
                  `Request ${worker.name.split(" ")[0]}`,
                  `Mwombe ${worker.name.split(" ")[0]}`,
                ] as const)}
              </span>
            </Link>
          )}
        </div>
      </section>

      {worker.record && <TrackRecord record={worker.record} />}

      <div className="grid gap-5 md:grid-cols-2">
        <Card title={t(["Reliability", "Uaminifu"] as const)}>
          <Meter
            label={t(["Completion rate", "Kukamilisha"] as const)}
            value={worker.completion_rate}
          />
          <Meter
            label={t(["On time", "Kwa wakati"] as const)}
            value={worker.on_time_rate}
          />
          <Meter
            label={t(["Repeat customers", "Wateja wanaorudi"] as const)}
            value={worker.repeat_customer_rate}
            accent
          />
        </Card>

        <Card title={t(["Skills", "Ujuzi"] as const)}>
          <div className="flex flex-wrap gap-2">
            {worker.skills.map((s) => (
              <span
                key={s.service_id}
                className="inline-flex items-center gap-[6px] rounded-full border border-line bg-surface2 px-[13px] py-2 font-sans text-[12.5px] font-bold text-ink"
              >
                {serviceName(s, lang)}
                {s.verified && (
                  <Icon d={BADGE_CHECK} size={13} width={2} className="text-brand" />
                )}
              </span>
            ))}
          </div>
          {worker.verification && (
            <p className="mt-4 flex items-center gap-2 font-sans text-[12.5px] font-semibold text-brand">
              <VerifiedBadge size={14} />
              {t(VERIFICATION_LABEL[worker.verification])}
            </p>
          )}
        </Card>
      </div>

      {worker.price_items.length > 0 && (
        <Card title={t(["Prices", "Bei"] as const)}>
          <ul>
            {worker.price_items.map((p, i) => (
              <li
                key={p.id}
                className={`flex items-center justify-between gap-4 py-3 ${
                  i < worker.price_items.length - 1 ? "border-b border-line" : ""
                }`}
              >
                <span className="flex items-center gap-3">
                  <Icon d={CASH} size={16} width={2} className="flex-none text-ink3" />
                  <span className="font-sans text-[13.5px] font-semibold text-ink">
                    {p.label}
                  </span>
                </span>
                <span className="font-sans text-[14px] font-extrabold text-ink">
                  {tsh(p.amount)}
                </span>
              </li>
            ))}
          </ul>
        </Card>
      )}

      <Card title={t(["Where they work", "Wanapofanya kazi"] as const)} inset>
        <div className="overflow-hidden rounded-2xl">
          <KaziMap
            theme={theme}
            home={ready ? coords : { lat: worker.lat, lng: worker.lng }}
            points={[
              {
                id: worker.id,
                lat: worker.lat,
                lng: worker.lng,
                initial: worker.initials[0],
                label: price !== null ? tsh(price) : worker.name.split(" ")[0],
                focused: true,
              },
            ]}
            height={220}
          />
        </div>
      </Card>

      <div className="text-center">
        <button
          onClick={() => setReporting(true)}
          className="min-h-[44px] font-sans text-[13px] font-bold text-ink3 underline underline-offset-4 hover:text-danger"
        >
          {t([
            `Report ${worker.name.split(" ")[0]}`,
            `Ripoti ${worker.name.split(" ")[0]}`,
          ] as const)}
        </button>
      </div>

      {reporting && (
        <ReportDialog
          subjectId={worker.user_id}
          subjectName={worker.name.split(" ")[0]}
          onClose={() => setReporting(false)}
        />
      )}

      <Card title={t(["Reviews", "Maoni ya wateja"] as const)}>
        {reviews.length === 0 ? (
          <p className="font-sans text-[13.5px] font-medium text-ink3">
            {t([
              "No reviews yet — they'll appear here after their first job.",
              "Bado hakuna maoni — yataonekana baada ya kazi ya kwanza.",
            ] as const)}
          </p>
        ) : (
          <ul className="flex flex-col gap-4">
            {reviews.map((r) => (
              <li key={r.id} className="border-b border-line pb-4 last:border-0 last:pb-0">
                <div className="flex items-center justify-between">
                  <span className="font-sans text-[13.5px] font-bold text-ink">
                    {r.author_name}
                  </span>
                  <span className="flex gap-[2px]">
                    {Array.from({ length: r.rating }, (_, i) => (
                      <Star key={i} size={13} />
                    ))}
                  </span>
                </div>
                {r.comment && (
                  <p className="mt-2 font-sans text-[13.5px] font-medium leading-[1.6] text-ink2">
                    {r.comment}
                  </p>
                )}
              </li>
            ))}
          </ul>
        )}
      </Card>
    </div>
  );
}

function NameBlock({ worker, lang }: { worker: Worker; lang: string }) {
  return (
    <>
      <div className="flex items-center gap-2">
        <h1 className="truncate font-display text-[24px] font-bold leading-tight tracking-[-0.025em]">
          {worker.name}
        </h1>
        {worker.verification && <VerifiedBadge size={17} />}
      </div>
      <p className="mt-1 font-sans text-[13.5px] font-medium text-ink2">
        {worker.skills.map((s) => serviceName(s, lang)).join(" · ")}
      </p>
    </>
  );
}

function Stat({
  icon,
  value,
  label,
  bordered = false,
}: {
  icon: React.ReactNode;
  value: string;
  label: string;
  bordered?: boolean;
}) {
  return (
    <div
      className={`px-4 py-4 text-center ${
        bordered ? "border-x border-line" : ""
      }`}
    >
      <div className="mb-1 flex items-center justify-center gap-[5px]">
        {icon}
        <dd className="font-sans text-[17px] font-extrabold text-ink">{value}</dd>
      </div>
      <dt className="font-sans text-[11.5px] font-semibold text-ink3">{label}</dt>
    </div>
  );
}

function Card({
  title,
  children,
  inset = false,
}: {
  title: string;
  children: React.ReactNode;
  inset?: boolean;
}) {
  return (
    <section className="rounded-3xl border border-line bg-surface p-5">
      <h2 className="mb-4 font-display text-[15px] font-bold tracking-[-0.01em]">
        {title}
      </h2>
      <div className={inset ? "-mx-1" : ""}>{children}</div>
    </section>
  );
}

function Meter({
  label,
  value,
  accent = false,
}: {
  label: string;
  value: number;
  accent?: boolean;
}) {
  const pct = Math.round(Math.max(0, Math.min(1, value)) * 100);
  return (
    <div className="mb-4 last:mb-0">
      <div className="mb-[6px] flex items-baseline justify-between">
        <span className="font-sans text-[12.5px] font-semibold text-ink2">{label}</span>
        <span className="font-sans text-[12.5px] font-extrabold text-ink">{pct}%</span>
      </div>
      <div className="h-[6px] overflow-hidden rounded-full bg-surface2">
        <div
          className={`h-full rounded-full ${accent ? "bg-accent" : "bg-brand"}`}
          style={{ width: `${pct}%` }}
        />
      </div>
    </div>
  );
}


/**
 * Jobs taken, completed, not completed and reports — what a customer weighs
 * before hiring. Problems are coloured only when there are some.
 */
function TrackRecord({ record: r }: { record: WorkerRecord }) {
  const t = useT();
  const { lang } = useSession();
  const since = new Date(r.member_since).toLocaleDateString(lang === "sw" ? "sw-TZ" : "en-GB", {
    month: "short",
    year: "numeric",
  });
  const missed = [
    r.cancelled_by_worker > 0 &&
      t([`${r.cancelled_by_worker} cancelled`, `${r.cancelled_by_worker} alizositisha`] as const),
    r.no_shows > 0 && t([`${r.no_shows} no-show${r.no_shows === 1 ? "" : "s"}`, `${r.no_shows} hakufika`] as const),
  ]
    .filter(Boolean)
    .join(" · ");
  const tiles: { key: string; value: number; label: string; note?: string; tone: string; soft: string; d: string }[] = [
    {
      key: "taken",
      value: r.taken,
      label: t(["Jobs taken", "Kazi alizochukua"] as const),
      note: r.in_progress > 0 ? t([`${r.in_progress} in progress`, `${r.in_progress} zinaendelea`] as const) : undefined,
      tone: "text-ink",
      soft: "bg-surface2",
      d: BRIEFCASE,
    },
    {
      key: "completed",
      value: r.completed,
      label: t(["Completed", "Zilizokamilika"] as const),
      tone: "text-success",
      soft: "bg-success-soft",
      d: CHECK,
    },
    {
      key: "not-completed",
      value: r.not_completed,
      label: t(["Not completed", "Hazikukamilika"] as const),
      note: missed || undefined,
      tone: r.not_completed > 0 ? "text-accent-ink" : "text-ink3",
      soft: r.not_completed > 0 ? "bg-accent-soft" : "bg-surface2",
      d: "M5 12h14M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18z",
    },
    {
      key: "reports",
      value: r.reports,
      label: t(["Reports", "Ripoti"] as const),
      note: r.reports === 0 ? t(["None", "Hakuna"] as const) : t(["Reviewed by KAZI", "Zinakaguliwa na KAZI"] as const),
      tone: r.reports > 0 ? "text-danger" : "text-ink3",
      soft: r.reports > 0 ? "bg-danger-soft" : "bg-surface2",
      d: "M5 21V4h11l-1.5 4L16 12H5",
    },
  ];
  return (
    <section aria-labelledby="track-record">
      <div className="mb-3 flex items-baseline justify-between">
        <h2 id="track-record" className="font-display text-[18px] font-bold tracking-[-0.02em]">
          {t(["Track record", "Rekodi ya kazi"] as const)}
        </h2>
        <span className="font-sans text-[12.5px] font-semibold text-ink3">
          {t([`On KAZI since ${since}`, `Yupo KAZI tangu ${since}`] as const)}
        </span>
      </div>
      <dl className="grid grid-cols-2 gap-3 md:grid-cols-4">
        {tiles.map((x) => (
          <div key={x.key} data-testid={`record-${x.key}`} className="rounded-2xl border border-line bg-surface p-4">
            <span className={`grid h-8 w-8 place-items-center rounded-[10px] ${x.soft} ${x.tone}`}>
              <Icon d={x.d} size={16} width={2.2} />
            </span>
            <dd className="mt-4 font-display text-[26px] font-extrabold leading-none tabular-nums text-ink">{x.value}</dd>
            <dt className="mt-1 font-sans text-[13px] font-bold text-ink2">{x.label}</dt>
            {x.note && <p className={`mt-0.5 truncate font-sans text-[12px] font-semibold ${x.tone}`}>{x.note}</p>}
          </div>
        ))}
      </dl>
    </section>
  );
}
