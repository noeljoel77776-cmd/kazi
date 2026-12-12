"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { api } from "@/lib/api";
import type { Notification } from "@/lib/types";
import { useSession, useT } from "@/lib/session";
import { useLiveEvent, useSynced } from "@/lib/live";
import { DirectionsMenu } from "./Directions";
import { BELL, BOLT, CHAT_BUBBLE, CHECK, Icon, RECEIPT, SHIELD, WARNING } from "./Icon";

/* ------------------------------------------------------------------ kinds */

type Kind = "sos" | "job" | "price" | "money" | "message" | "problem" | "trust" | "progress" | "news" | "other";

/** What kind of news an alert is — the sender's label when set, else its words. */
export function kindOf(n: Notification): Kind {
  const k = n.data?.kind;
  if (k === "sos") return "sos";
  if (k === "hire_request" || k === "bid_invite") return "job";
  if (k === "announcement" || k === "admin_message") return "news";
  const t = `${n.title} ${n.body}`.toLowerCase();
  const has = (words: string[]) => words.some((w) => t.includes(w));
  if (has(["paid", "payment", "payout", "refund", "malipo", "imelipwa"])) return "money";
  if (has(["message", "ujumbe"])) return "message";
  if (has(["cancel", "did not arrive", "didn't arrive", "suspend", "dispute", "ghairi"])) return "problem";
  if (has(["verified", "approved", "imethibitishwa", "review", "rated"])) return "trust";
  if (has(["bid", "offer", "counter", "price", "bei"])) return "price";
  if (has(["on the way", "arrived", "started", "completed", "accepted", "njiani"])) return "progress";
  if (has(["job", "request", "kazi", "ombi"])) return "job";
  return "other";
}

const PRICE_TAG = "M3.5 12.2V4.5h7.7l9.3 9.3-7.7 7.7-9.3-9.3zM8 8.2v.1";
const WALK = "M13 4.5a1.5 1.5 0 1 1-3 0 1.5 1.5 0 0 1 3 0zM9 21l2.5-7.5L14 16v5M8 12l2.5-4 3 1.5 2.5 3";
const MEGAPHONE = "M4 10v4h3l7 4V6l-7 4H4zm14-1.5a4.5 4.5 0 0 1 0 7";

const LOOK: Record<Kind, { d: string; cls: string }> = {
  sos: { d: WARNING, cls: "bg-danger text-on-danger" },
  job: { d: BOLT, cls: "bg-brand-soft text-brand" },
  price: { d: PRICE_TAG, cls: "bg-accent-soft text-accent-ink" },
  money: { d: RECEIPT, cls: "bg-success-soft text-success" },
  message: { d: CHAT_BUBBLE, cls: "bg-brand-soft text-brand" },
  problem: { d: WARNING, cls: "bg-danger-soft text-danger" },
  trust: { d: SHIELD, cls: "bg-success-soft text-success" },
  progress: { d: WALK, cls: "bg-brand-soft text-brand" },
  news: { d: MEGAPHONE, cls: "bg-surface2 text-ink" },
  other: { d: BELL, cls: "bg-surface2 text-ink2" },
};

/* ------------------------------------------------------------------ time */

function ago(iso: string, sw: boolean): string {
  const at = new Date(iso);
  const mins = Math.floor((Date.now() - at.getTime()) / 60000);
  if (mins < 1) return sw ? "sasa" : "now";
  if (mins < 60) return `${mins}${sw ? "dk" : "m"}`;
  const hours = Math.floor(mins / 60);
  if (hours < 24) return `${hours}${sw ? "sa" : "h"}`;
  const days = Math.floor(hours / 24);
  if (days === 1) return sw ? "Jana" : "Yesterday";
  if (days < 7) return at.toLocaleDateString(sw ? "sw-TZ" : "en-GB", { weekday: "short" });
  return at.toLocaleDateString(sw ? "sw-TZ" : "en-GB", { day: "numeric", month: "short" });
}

function dayGroup(iso: string): 0 | 1 | 2 | 3 {
  const at = new Date(iso);
  const start = new Date();
  start.setHours(0, 0, 0, 0);
  const day = new Date(at);
  day.setHours(0, 0, 0, 0);
  const diff = Math.round((start.getTime() - day.getTime()) / 86400000);
  return diff <= 0 ? 0 : diff === 1 ? 1 : diff < 7 ? 2 : 3;
}

/* ------------------------------------------------------------------ unread count */

/**
 * The number on the bell, refreshed every 30 seconds while the tab is visible
 * and straight away when it comes back into view.
 */
export function useUnreadNotifications() {
  const { user } = useSession();
  const [unread, setUnread] = useState(0);
  const refresh = useCallback(async () => {
    if (!user || document.hidden) return;
    try {
      setUnread((await api.unreadNotifications()).unread);
    } catch {
      /* keep the last count */
    }
  }, [user]);
  // Pushed the moment something arrives; the interval is the safety net.
  useLiveEvent(["notification"], () => void refresh());
  // Read on a phone: the count here drops too.
  useSynced(["notifications"], () => void refresh());
  useEffect(() => {
    if (!user) return;
    refresh();
    const id = window.setInterval(refresh, 30000);
    document.addEventListener("visibilitychange", refresh);
    return () => {
      window.clearInterval(id);
      document.removeEventListener("visibilitychange", refresh);
    };
  }, [user, refresh]);
  return { unread, refresh, setUnread };
}

/* ------------------------------------------------------------------ list */

type Filter = "all" | "unread" | "jobs" | "offers" | "money" | "messages";

/**
 * The alerts themselves: filter chips, then day groups. Opening the list
 * counts as seeing it — the badge clears — while rows keep their "new" mark
 * for this visit, the way ride-hailing apps do it.
 */
/** Alerts per request on the full page. */
const PAGE = 30;

export function NotificationList({
  compact = false,
  onOpened,
  onSeen,
}: {
  compact?: boolean;
  onOpened?: () => void;
  onSeen?: () => void;
}) {
  const t = useT();
  const { lang, isAdmin } = useSession();
  const sw = lang === "sw";
  const router = useRouter();
  const [rows, setRows] = useState<Notification[] | null>(null);
  const [failed, setFailed] = useState(false);
  const [readHere, setReadHere] = useState<Set<string>>(new Set());
  const [filter, setFilter] = useState<Filter>("all");
  const [hasMore, setHasMore] = useState(false);
  const loadingMore = useRef(false);
  const sentinel = useRef<HTMLDivElement>(null);

  useEffect(() => {
    let live = true;
    (async () => {
      try {
        const list = await api.notifications(undefined, PAGE);
        if (!live) return;
        setRows(list);
        setHasMore(list.length === PAGE);
        // The list is in hand with its marks intact; now the badge can clear.
        if (list.some((n) => !n.read_at)) {
          await api.markAllNotificationsRead().catch(() => {});
          onSeen?.();
        }
      } catch {
        if (live) setFailed(true);
      }
    })();
    return () => {
      live = false;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // The full page loads older alerts as its foot scrolls into view; the
  // bell's dropdown shows the latest few and links here for the rest.
  useEffect(() => {
    const el = sentinel.current;
    if (compact || !el || !hasMore || !rows?.length) return;
    const watcher = new IntersectionObserver(
      ([entry]) => {
        if (!entry.isIntersecting || loadingMore.current) return;
        loadingMore.current = true;
        api
          .notifications(rows[rows.length - 1].id, PAGE)
          .then((older) => {
            setRows((now) => {
              const have = new Set((now ?? []).map((n) => n.id));
              return [...(now ?? []), ...older.filter((n) => !have.has(n.id))];
            });
            setHasMore(older.length === PAGE);
          })
          .catch(() => {})
          .finally(() => {
            loadingMore.current = false;
          });
      },
      { rootMargin: "400px" },
    );
    watcher.observe(el);
    return () => watcher.disconnect();
  }, [compact, hasMore, rows]);

  const isUnread = useCallback((n: Notification) => !n.read_at && !readHere.has(n.id), [readHere]);
  const matches = useCallback(
    (n: Notification, f: Filter) => {
      const k = kindOf(n);
      switch (f) {
        case "unread":
          return isUnread(n);
        case "jobs":
          return k === "job" || k === "progress";
        case "offers":
          return k === "price";
        case "money":
          return k === "money";
        case "messages":
          return k === "message";
        default:
          return true;
      }
    },
    [isUnread],
  );

  const all = rows ?? [];
  const shown = all.filter((n) => matches(n, filter)).slice(0, compact ? 12 : undefined);
  const groups = useMemo(() => {
    const labels = [
      t(["Today", "Leo"] as const),
      t(["Yesterday", "Jana"] as const),
      t(["This week", "Wiki hii"] as const),
      t(["Earlier", "Awali"] as const),
    ];
    const out: { label: string; items: Notification[] }[] = labels.map((label) => ({ label, items: [] }));
    for (const n of shown) out[dayGroup(n.created_at)].items.push(n);
    return out.filter((g) => g.items.length > 0);
  }, [shown, t]);

  const chips: { key: Filter; label: string }[] = [
    { key: "all", label: t(["All", "Zote"] as const) },
    { key: "unread", label: t(["Unread", "Hazijasomwa"] as const) },
    { key: "jobs", label: t(["Jobs", "Kazi"] as const) },
    { key: "offers", label: t(["Offers", "Bei"] as const) },
    { key: "money", label: t(["Money", "Pesa"] as const) },
    { key: "messages", label: t(["Messages", "Ujumbe"] as const) },
  ];
  const count = (f: Filter) => all.filter((n) => matches(n, f)).length;

  const open = (n: Notification) => {
    setReadHere((s) => new Set(s).add(n.id));
    if (!n.read_at) api.markNotificationRead(n.id).catch(() => {});
    const job = typeof n.data?.job_id === "string" ? n.data.job_id : null;
    onOpened?.();
    // An SOS belongs on the safety desk, where it can be taken on.
    if (kindOf(n) === "sos") router.push(`${isAdmin ? "/admin" : "/agent"}?s=safety`);
    else if (job) router.push(`/jobs/${job}`);
  };

  if (failed) {
    return (
      <p className="px-5 py-10 text-center font-sans text-[14px] font-medium text-ink2">
        {t(["Couldn't load notifications.", "Imeshindwa kupakia taarifa."] as const)}
      </p>
    );
  }
  if (rows === null) {
    return (
      <div className="flex flex-col gap-2 p-4" aria-busy="true">
        {[0, 1, 2].map((i) => (
          <div key={i} className="h-[68px] animate-pulse rounded-2xl bg-surface2" />
        ))}
      </div>
    );
  }
  if (all.length === 0) {
    return (
      <div className="flex flex-col items-center px-6 py-12 text-center">
        <span className="grid h-16 w-16 place-items-center rounded-full bg-brand-soft text-brand">
          <Icon d={BELL} size={28} width={2} />
        </span>
        <p className="mt-4 font-display text-[18px] font-bold text-ink">
          {t(["You're all caught up", "Hakuna jipya"] as const)}
        </p>
        <p className="mt-1 max-w-[280px] font-sans text-[13.5px] font-medium leading-[1.5] text-ink2">
          {t([
            "Job requests, offers, payments and messages show up here.",
            "Maombi ya kazi, bei, malipo na ujumbe vitaonekana hapa.",
          ] as const)}
        </p>
      </div>
    );
  }

  return (
    <div>
      <div className="kz-scroll flex gap-2 overflow-x-auto px-4 pb-3 pt-1">
        {chips
          .filter((c) => c.key === "all" || count(c.key) > 0)
          .map((c) => (
            <button
              key={c.key}
              onClick={() => setFilter(c.key)}
              aria-pressed={filter === c.key}
              className={`flex-none rounded-full border px-3 py-[6px] font-sans text-[12.5px] font-bold transition-colors ${
                filter === c.key
                  ? "border-brand bg-brand text-brand-ink"
                  : "border-line bg-surface text-ink hover:border-brand"
              }`}
            >
              {c.label}
              {c.key !== "all" && <span className="ml-1 opacity-70">{count(c.key)}</span>}
            </button>
          ))}
      </div>

      {shown.length === 0 ? (
        <p className="px-5 py-10 text-center font-sans text-[13.5px] font-medium text-ink3">
          {t(["Nothing here with this filter.", "Hakuna kitu kwa kichujio hiki."] as const)}
        </p>
      ) : (
        groups.map((g) => (
          <section key={g.label}>
            <h3 className="px-5 pb-1 pt-3 font-sans text-[11px] font-extrabold uppercase tracking-[0.08em] text-ink3">
              {g.label}
            </h3>
            <ul>
              {g.items.map((n) => {
                const look = LOOK[kindOf(n)];
                const unread = isUnread(n);
                const job = typeof n.data?.job_id === "string";
                if (kindOf(n) === "sos") {
                  return <SosRow key={n.id} note={n} unread={unread} sw={sw} onOpen={() => open(n)} />;
                }
                return (
                  <li key={n.id}>
                    <button
                      onClick={() => open(n)}
                      className="flex w-full gap-3 px-5 py-3 text-left transition-colors hover:bg-surface2 focus-visible:bg-surface2"
                    >
                      <span className={`mt-[2px] grid h-10 w-10 flex-none place-items-center rounded-full ${look.cls}`}>
                        <Icon d={look.d} size={17} width={2.2} />
                      </span>
                      <span className="min-w-0 flex-1">
                        <span className="flex items-start gap-2">
                          <span
                            className={`line-clamp-2 flex-1 font-sans text-[14px] leading-[1.35] text-ink ${
                              unread ? "font-extrabold" : "font-semibold"
                            }`}
                          >
                            {n.title}
                          </span>
                          <span
                            className={`flex-none font-sans text-[12px] ${unread ? "font-bold text-brand" : "font-medium text-ink3"}`}
                          >
                            {ago(n.created_at, sw)}
                          </span>
                        </span>
                        <span className="mt-[2px] line-clamp-2 block font-sans text-[13px] font-medium leading-[1.5] text-ink2">
                          {n.body}
                        </span>
                        {job && (
                          <span className="mt-1 block font-sans text-[12.5px] font-bold text-brand">
                            {t(["Open job", "Fungua kazi"] as const)}
                          </span>
                        )}
                      </span>
                      <span
                        aria-hidden
                        className={`mt-2 h-2 w-2 flex-none rounded-full bg-brand transition-opacity ${unread ? "opacity-100" : "opacity-0"}`}
                      />
                    </button>
                  </li>
                );
              })}
            </ul>
          </section>
        ))
      )}
      {!compact && hasMore && (
        <div ref={sentinel} className="grid place-items-center py-5">
          <span
            className="kz-spin block h-5 w-5 rounded-full border-2 border-brand/25 border-t-brand"
            aria-label={t(["Loading more", "Inapakia zaidi"] as const)}
          />
        </div>
      )}
    </div>
  );
}

/**
 * An SOS in the list: who needs help and where, with directions in the map
 * of the responder's choice and the way to the safety desk — side by side,
 * not hidden behind a tap.
 */
function SosRow({ note: n, unread, sw, onOpen }: { note: Notification; unread: boolean; sw: boolean; onOpen: () => void }) {
  const lat = typeof n.data?.lat === "number" ? n.data.lat : null;
  const lng = typeof n.data?.lng === "number" ? n.data.lng : null;
  return (
    <li className={`border-l-4 border-danger ${unread ? "bg-danger-soft/60" : ""}`}>
      <div className="flex gap-3 px-5 py-3">
        <span className="mt-[2px] grid h-10 w-10 flex-none place-items-center rounded-full bg-danger text-on-danger">
          <Icon d={WARNING} size={17} width={2.2} />
        </span>
        <div className="min-w-0 flex-1">
          <div className="flex items-start gap-2">
            <p className="flex-1 font-sans text-[14px] font-extrabold leading-[1.35] text-danger">{n.title}</p>
            <span className="flex-none font-sans text-[12px] font-bold text-danger">{ago(n.created_at, sw)}</span>
          </div>
          <p className="mt-[2px] font-sans text-[13px] font-medium leading-[1.5] text-ink2">{n.body}</p>
          <div className="mt-2 flex flex-wrap items-center gap-2">
            {lat !== null && lng !== null ? (
              <DirectionsMenu lat={lat} lng={lng} tone="danger" label={sw ? "Maelekezo" : "Directions"} />
            ) : (
              <span className="font-sans text-[12.5px] font-semibold text-accent-ink">
                {sw ? "Simu haikutuma eneo" : "No location shared"}
              </span>
            )}
            <button onClick={onOpen} className="inline-flex min-h-[36px] items-center rounded-full border border-line bg-surface px-4 font-sans text-[13px] font-bold text-ink hover:border-ink3">
              {sw ? "Fungua dawati la usalama" : "Open safety desk"}
            </button>
          </div>
        </div>
      </div>
    </li>
  );
}

/* ------------------------------------------------------------------ bell */

/**
 * The bell in the top bar. On a wide screen it opens a panel in place; on a
 * phone it goes to the full page, where there is room to read.
 */
export function NotificationBell() {
  const t = useT();
  const { unread, setUnread } = useUnreadNotifications();
  const [open, setOpen] = useState(false);
  const wrap = useRef<HTMLDivElement>(null);
  const router = useRouter();

  useEffect(() => {
    if (!open) return;
    const close = (e: MouseEvent) => {
      if (wrap.current && !wrap.current.contains(e.target as Node)) setOpen(false);
    };
    const esc = (e: KeyboardEvent) => e.key === "Escape" && setOpen(false);
    document.addEventListener("mousedown", close);
    document.addEventListener("keydown", esc);
    return () => {
      document.removeEventListener("mousedown", close);
      document.removeEventListener("keydown", esc);
    };
  }, [open]);

  const toggle = () => {
    if (window.matchMedia("(max-width: 767px)").matches) {
      router.push("/notifications");
      return;
    }
    setOpen((v) => !v);
  };

  return (
    <div ref={wrap} className="relative">
      <button
        onClick={toggle}
        aria-label={t(["Notifications", "Taarifa"] as const)}
        aria-expanded={open}
        className="relative grid h-[38px] w-[38px] place-items-center rounded-full border border-line bg-surface text-ink2 shadow-[var(--shadowSm)] transition-colors hover:text-ink"
      >
        <Icon d={BELL} size={17} width={2} />
        {unread > 0 && (
          <span className="absolute -right-[3px] -top-[3px] grid h-[18px] min-w-[18px] place-items-center rounded-full bg-danger px-[5px] font-sans text-[10.5px] font-extrabold text-on-danger ring-2 ring-bg">
            {unread > 9 ? "9+" : unread}
          </span>
        )}
      </button>
      {open && (
        <div
          role="dialog"
          aria-label={t(["Notifications", "Taarifa"] as const)}
          className="absolute right-0 top-[calc(100%+10px)] z-50 w-[400px] overflow-hidden rounded-3xl border border-line bg-surface shadow-[var(--shadowLg,0_24px_60px_rgba(0,0,0,.18))]"
        >
          <div className="flex items-center justify-between px-5 pb-2 pt-4">
            <p className="font-display text-[18px] font-bold text-ink">{t(["Notifications", "Taarifa"] as const)}</p>
            <span className="flex items-center gap-1 font-sans text-[12px] font-bold text-ink3">
              <Icon d={CHECK} size={13} width={2.4} />
              {t(["Seen", "Zimeonekana"] as const)}
            </span>
          </div>
          <div className="max-h-[min(70vh,560px)] overflow-y-auto pb-2">
            <NotificationList compact onOpened={() => setOpen(false)} onSeen={() => setUnread(0)} />
          </div>
          <Link
            href="/notifications"
            onClick={() => setOpen(false)}
            className="block border-t border-line py-3 text-center font-sans text-[13px] font-bold text-brand no-underline hover:bg-surface2 hover:no-underline"
          >
            {t(["See all notifications", "Ona taarifa zote"] as const)}
          </Link>
        </div>
      )}
    </div>
  );
}
