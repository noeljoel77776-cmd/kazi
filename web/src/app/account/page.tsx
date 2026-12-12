"use client";

import { useRouter } from "next/navigation";
import { useCallback, useEffect, useState } from "react";
import { BELL, CHECK, CHEVRON_RIGHT, Icon, LOGOUT, PIN } from "@/components/Icon";
import Link from "next/link";
import { PlanPanel } from "@/components/PlanPanel";
import { SpendingPanel, useSpending } from "@/components/SpendingPanel";
import { MediaPicker } from "@/components/MediaPicker";
import { Avatar, Card, PrimaryButton } from "@/components/ui";
import { api, ApiError, mediaSrc } from "@/lib/api";
import { C } from "@/lib/copy";
import { useSession, useT } from "@/lib/session";
import type {
  Address,
  Media,
  Notification,
  PaymentMethod,
  VerificationRequest,
} from "@/lib/types";
import { useSynced } from "@/lib/live";

export default function AccountPage() {
  const router = useRouter();
  const { user, signOut, isWorker, refreshUser } = useSession();
  const t = useT();

  const [addresses, setAddresses] = useState<Address[]>([]);
  const [methods, setMethods] = useState<PaymentMethod[]>([]);
  const [notes, setNotes] = useState<Notification[]>([]);
  const [error, setError] = useState<string | null>(null);
  const spending = useSpending(!isWorker);

  async function load() {
    const [a, m, n] = await Promise.all([
      api.addresses().catch(() => []),
      api.paymentMethods().catch(() => []),
      api.notifications().catch(() => []),
    ]);
    setAddresses(a);
    setMethods(m);
    setNotes(n);
  }

  useEffect(() => {
    void load();
  }, []);
  // Added a number or an address on a phone: it shows here at once.
  useSynced(["addresses", "payment_methods", "notifications"], () => void load());

  if (!user) return null;

  return (
    <div className="mx-auto flex max-w-2xl flex-col gap-7">
      <h1 className="font-display text-[28px] font-bold leading-[1.1] tracking-[-0.03em] sm:text-[34px]">{t(C.account)}</h1>

      <Card className="relative overflow-hidden">
        <div aria-hidden className="h-24 bg-brand-panel">
          <div className="kz-dots h-full w-full opacity-30 invert" />
        </div>
        <div className="flex flex-col gap-4 px-5 pb-5 sm:flex-row sm:items-end sm:px-6">
        <div className="-mt-10 w-fit rounded-[18px] bg-surface p-1 shadow-[var(--shadow)]">
        <AvatarPicker
          initials={user.initials}
          current={user.avatar_url}
          onChange={refreshUser}
          onError={setError}
        />
        </div>
        <div className="min-w-0 flex-1">
          <p className="font-display text-[22px] font-bold tracking-[-0.02em]">{user.full_name}</p>
          <p className="mt-[2px] font-sans text-[13.5px] font-semibold text-ink2">{user.phone}</p>
          <div className="mt-3 flex flex-wrap gap-[6px]">
            {user.phone_verified && (
              <span className="inline-flex items-center gap-[5px] rounded-full bg-brand-soft px-[10px] py-1 font-sans text-[11.5px] font-bold text-brand">
                <Icon d={CHECK} size={11} width={3} />
                {t(C.phoneVerified)}
              </span>
            )}
            {user.roles.map((r) => (
              <span
                key={r}
                className="rounded-full bg-surface2 px-[10px] py-1 font-sans text-[11.5px] font-bold capitalize text-ink2"
              >
                {r}
              </span>
            ))}
          </div>
        </div>
        </div>
      </Card>

      {error && (
        <p role="alert" className="rounded-xl border border-danger bg-danger-soft p-3 font-sans text-[13px] font-semibold text-danger">
          {error}
        </p>
      )}

      <Preferences />

      {!user.roles.some((r) => r === "admin" || r === "agent") && <PlanPanel methods={methods} />}

      {!isWorker && <SpendingPanel spending={spending} />}

      <AddressSection addresses={addresses} onChange={load} onError={setError} />
      <PaymentSection methods={methods} onChange={load} onError={setError} />
      {isWorker && <VerificationSection onError={setError} />}

      {/* One row to the full list — the list itself lives on its own page. */}
      <Link
        href="/notifications"
        className="flex items-center gap-3 rounded-[22px] border border-line bg-surface px-5 py-4 no-underline shadow-[var(--shadowSm)] transition-colors hover:border-brand hover:no-underline"
      >
        <span className="grid h-9 w-9 flex-none place-items-center rounded-full bg-brand-soft text-brand">
          <Icon d={BELL} size={16} width={2.2} />
        </span>
        <span className="min-w-0 flex-1">
          <span className="block font-sans text-[15px] font-bold text-ink">{t(["Notifications", "Taarifa"] as const)}</span>
          <span className="block font-sans text-[13px] font-medium text-ink2">
            {notes.some((n) => !n.read_at)
              ? t([`${notes.filter((n) => !n.read_at).length} new`, `${notes.filter((n) => !n.read_at).length} mpya`] as const)
              : t(["All caught up", "Hakuna jipya"] as const)}
          </span>
        </span>
        <Icon d={CHEVRON_RIGHT} size={16} width={2.2} className="text-ink3" />
      </Link>

      {!isWorker && (
        <Card className="p-4">
          <h2 className="font-display text-[18px] font-bold tracking-[-0.02em]">
            {t(["Work on KAZI", "Fanya kazi KAZI"] as const)}
          </h2>
          <p className="mt-1 font-sans text-[13px] font-medium leading-[1.5] text-ink2">
            {t([
              "Offer your skills, set your prices and receive jobs near you.",
              "Toa ujuzi wako, weka bei zako na upokee kazi karibu nawe.",
            ] as const)}
          </p>
        </Card>
      )}

      <button
        onClick={async () => {
          await signOut();
          router.replace("/signin");
        }}
        className="flex min-h-[50px] w-full items-center justify-center gap-2 rounded-[14px] border border-line font-sans text-sm font-bold text-ink2"
      >
        <Icon d={LOGOUT} size={17} width={2.2} />
        {t(C.logOut)}
      </button>
    </div>
  );
}

function AddressSection({
  addresses,
  onChange,
  onError,
}: {
  addresses: Address[];
  onChange: () => void;
  onError: (m: string) => void;
}) {
  const t = useT();
  const [adding, setAdding] = useState(false);
  const [label, setLabel] = useState("Home");
  const [line1, setLine1] = useState("");
  const [busy, setBusy] = useState(false);

  async function add() {
    setBusy(true);
    try {
      // Without a browser geolocation grant we fall back to the city centre;
      // the customer can drag the pin when picking a job location.
      const coords = await new Promise<{ lat: number; lng: number }>((resolve) => {
        if (!navigator.geolocation) return resolve({ lat: -6.7719, lng: 39.2652 });
        navigator.geolocation.getCurrentPosition(
          (p) => resolve({ lat: p.coords.latitude, lng: p.coords.longitude }),
          () => resolve({ lat: -6.7719, lng: 39.2652 }),
          { timeout: 5000 },
        );
      });
      await api.createAddress({
        label,
        line1,
        ward: null,
        city: "Dar es Salaam",
        lat: coords.lat,
        lng: coords.lng,
        is_default: addresses.length === 0,
      });
      setAdding(false);
      setLine1("");
      onChange();
    } catch (err) {
      onError(err instanceof ApiError ? err.message : "Could not save the address");
    } finally {
      setBusy(false);
    }
  }

  return (
    <section>
      <div className="mb-2 flex items-baseline justify-between">
        <h2 className="font-display text-[18px] font-bold tracking-[-0.02em]">
          {t(["Saved locations", "Maeneo yaliyohifadhiwa"] as const)}
        </h2>
        <button onClick={() => setAdding((v) => !v)} className="font-sans text-[13px] font-bold text-brand">
          {adding ? t(C.back) : t(["Add", "Ongeza"] as const)}
        </button>
      </div>

      {adding && (
        <Card className="mb-3 flex flex-col gap-3 p-4">
          <input
            value={label}
            onChange={(e) => setLabel(e.target.value)}
            placeholder="Home"
            className="min-h-[48px] rounded-xl border-[1.5px] border-line bg-surface px-4 font-sans text-[15px] outline-none focus:border-brand"
          />
          <input
            value={line1}
            onChange={(e) => setLine1(e.target.value)}
            placeholder="Mikocheni B, Plot 412"
            className="min-h-[48px] rounded-xl border-[1.5px] border-line bg-surface px-4 font-sans text-[15px] outline-none focus:border-brand"
          />
          <PrimaryButton onClick={add} disabled={busy || !line1.trim()}>
            {t(["Save location", "Hifadhi eneo"] as const)}
          </PrimaryButton>
        </Card>
      )}

      <Card className="overflow-hidden">
        {addresses.length === 0 ? (
          <p className="p-4 font-sans text-sm text-ink3">
            {t(["No saved locations yet.", "Bado hakuna maeneo."] as const)}
          </p>
        ) : (
          addresses.map((a, i) => (
            <div
              key={a.id}
              className={`flex items-center gap-3 px-4 py-3 ${i < addresses.length - 1 ? "border-b border-line" : ""}`}
            >
              <Icon d={PIN} size={18} color="var(--brand)" />
              <div className="min-w-0 flex-1">
                <p className="font-sans text-[13.5px] font-bold text-ink">{a.label}</p>
                <p className="font-sans text-[12.5px] font-medium text-ink2">{a.line1}</p>
              </div>
              {a.is_default && (
                <span className="rounded-full bg-brand-soft px-2 py-1 font-sans text-[10px] font-bold text-brand">
                  {t(["Default", "Kawaida"] as const)}
                </span>
              )}
            </div>
          ))
        )}
      </Card>
    </section>
  );
}

function PaymentSection({
  methods,
  onChange,
  onError,
}: {
  methods: PaymentMethod[];
  onChange: () => void;
  onError: (m: string) => void;
}) {
  const t = useT();
  const [adding, setAdding] = useState(false);
  const [msisdn, setMsisdn] = useState("");
  const [busy, setBusy] = useState(false);

  async function add() {
    setBusy(true);
    try {
      // Only a masked handle is sent — the full number never reaches the API.
      const digits = msisdn.replace(/\D/g, "");
      await api.addPaymentMethod({
        type: "mobile_money",
        label: "Mobile money",
        masked_ref: `•••${digits.slice(-3)}`,
        is_default: methods.length === 0,
      });
      setAdding(false);
      setMsisdn("");
      onChange();
    } catch (err) {
      onError(err instanceof ApiError ? err.message : "Could not add the payment method");
    } finally {
      setBusy(false);
    }
  }

  return (
    <section>
      <div className="mb-2 flex items-baseline justify-between">
        <h2 className="font-display text-[18px] font-bold tracking-[-0.02em]">{t(C.paymentMethod)}</h2>
        <button onClick={() => setAdding((v) => !v)} className="font-sans text-[13px] font-bold text-brand">
          {adding ? t(C.back) : t(["Add", "Ongeza"] as const)}
        </button>
      </div>

      {adding && (
        <Card className="mb-3 flex flex-col gap-3 p-4">
          <input
            value={msisdn}
            onChange={(e) => setMsisdn(e.target.value)}
            inputMode="numeric"
            placeholder="0712 345 678"
            className="min-h-[48px] rounded-xl border-[1.5px] border-line bg-surface px-4 font-sans text-[15px] outline-none focus:border-brand"
          />
          <p className="font-sans text-[11.5px] font-medium text-ink3">
            {t([
              "Only the last three digits are stored. Confirm each payment on your phone.",
              "Tarakimu tatu za mwisho pekee huhifadhiwa. Thibitisha kila malipo kwenye simu yako.",
            ] as const)}
          </p>
          <PrimaryButton onClick={add} disabled={busy || msisdn.replace(/\D/g, "").length < 9}>
            {t(["Add payment method", "Ongeza njia ya malipo"] as const)}
          </PrimaryButton>
        </Card>
      )}

      <Card className="overflow-hidden">
        {methods.length === 0 ? (
          <p className="p-4 font-sans text-sm text-ink3">
            {t(["No payment methods yet.", "Bado hakuna njia za malipo."] as const)}
          </p>
        ) : (
          methods.map((m, i) => (
            <div
              key={m.id}
              className={`flex items-center justify-between px-4 py-3 ${i < methods.length - 1 ? "border-b border-line" : ""}`}
            >
              <div>
                <p className="font-sans text-[13.5px] font-bold text-ink">{m.label}</p>
                <p className="font-sans text-[12.5px] font-medium text-ink2">{m.masked_ref}</p>
              </div>
              {m.is_default && (
                <span className="rounded-full bg-brand-soft px-2 py-1 font-sans text-[10px] font-bold text-brand">
                  {t(["Default", "Kawaida"] as const)}
                </span>
              )}
            </div>
          ))
        )}
      </Card>
    </section>
  );
}

/**
 * The account's picture, changed in place.
 *
 * Tapping the avatar is the whole control — a separate "Change photo" button
 * beside it would be a second thing to explain for the same action. The upload
 * commits immediately, because there is nothing else on this card to save.
 */
function AvatarPicker({
  initials,
  current,
  onChange,
  onError,
}: {
  initials: string;
  current: string | null;
  onChange: () => Promise<void> | void;
  onError: (message: string | null) => void;
}) {
  const t = useT();
  const [busy, setBusy] = useState(false);

  async function pick(file: File | undefined) {
    if (!file) return;
    onError(null);
    setBusy(true);
    try {
      const asset = await api.upload(file, "avatar");
      await api.updateMe({ avatar_media_id: asset.id });
      await onChange();
    } catch (e) {
      onError(
        e instanceof ApiError
          ? e.message
          : t(["That picture could not be saved.", "Picha hiyo haikuhifadhiwa."] as const),
      );
    } finally {
      setBusy(false);
    }
  }

  return (
    <label
      className={`relative cursor-pointer ${busy ? "opacity-60" : ""}`}
      aria-label={t(["Change your picture", "Badilisha picha yako"] as const)}
    >
      <input
        type="file"
        accept="image/*"
        className="hidden"
        data-testid="avatar-input"
        onChange={(e) => void pick(e.target.files?.[0])}
      />
      <Avatar
        initials={initials}
        src={current ? mediaSrc(current) : null}
        size={58}
        radius={19}
        font={20}
      />
      <span className="absolute -bottom-1 -right-1 grid h-[22px] w-[22px] place-items-center rounded-full border-2 border-surface bg-ink font-sans text-[12px] font-bold leading-none text-bg">
        +
      </span>
    </label>
  );
}

/**
 * Asking to be verified, and seeing what came of it.
 *
 * Only one request may be open at a time, so the form gives way to the state of
 * the request as soon as there is one — a second Submit while the first is
 * still pending would only be refused by the server.
 */
function VerificationSection({
  onError,
}: {
  onError: (message: string | null) => void;
}) {
  const t = useT();
  const [requests, setRequests] = useState<VerificationRequest[]>([]);
  const [documents, setDocuments] = useState<Media[]>([]);
  const [busy, setBusy] = useState(false);

  const load = useCallback(async () => {
    setRequests(await api.myVerifications().catch(() => []));
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  const pending = requests.find((r) => r.status === "pending");

  async function submit() {
    if (documents.length === 0) return;
    onError(null);
    setBusy(true);
    try {
      await api.submitVerification("identity_verified", documents.map((d) => d.id));
      setDocuments([]);
      await load();
    } catch (e) {
      onError(
        e instanceof ApiError
          ? e.message
          : t(["Could not submit.", "Haikuweza kuwasilishwa."] as const),
      );
    } finally {
      setBusy(false);
    }
  }

  return (
    <section>
      <h2 className="mb-2 font-display text-[18px] font-bold tracking-[-0.02em]">
        {t(["Get verified", "Thibitishwa"] as const)}
      </h2>
      <Card className="p-4">
        <p className="font-sans text-[13px] font-medium leading-[1.5] text-ink2">
          {t([
            "Send a photo of your ID. An agent checks it — nothing is decided automatically.",
            "Tuma picha ya kitambulisho chako. Afisa atakagua — hakuna kinachoamuliwa kiotomatiki.",
          ] as const)}
        </p>

        {pending ? (
          <div className="mt-3">
            <p className="font-sans text-[13px] font-bold text-ink">
              {t(["Under review", "Inakaguliwa"] as const)}
            </p>
            <p className="mt-[2px] font-sans text-[12.5px] font-medium text-ink2">
              {t(["Submitted", "Imewasilishwa"] as const)}{" "}
              {new Date(pending.submitted_at).toLocaleDateString()} ·{" "}
              {pending.documents.length}{" "}
              {t(["document(s)", "nyaraka"] as const)}
            </p>
          </div>
        ) : (
          <div className="mt-3 flex flex-col gap-3">
            <MediaPicker
              kind="verification_document"
              value={documents}
              onChange={setDocuments}
              max={4}
              accept="image/*,application/pdf"
              label={t(["Document", "Nyaraka"] as const)}
              hint={t([
                "Only you and a KAZI agent can open these.",
                "Wewe na afisa wa KAZI pekee ndio mnaweza kuzifungua.",
              ] as const)}
            />
            <PrimaryButton
              onClick={() => void submit()}
              disabled={busy || documents.length === 0}
            >
              {t(["Submit for review", "Wasilisha kwa ukaguzi"] as const)}
            </PrimaryButton>
          </div>
        )}

        {requests
          .filter((r) => r.status !== "pending")
          .slice(0, 3)
          .map((r) => (
            <p
              key={r.id}
              className="mt-2 font-sans text-[12px] font-semibold text-ink3"
            >
              {r.level.replace(/_/g, " ")} — {r.status.replace(/_/g, " ")}
              {r.review_notes ? `: ${r.review_notes}` : ""}
            </p>
          ))}
      </Card>
    </section>
  );
}


/** Language and theme — also in the header on wide screens, only here on a phone. */
function Preferences() {
  const t = useT();
  const { lang, setLang, theme, toggleTheme } = useSession();
  const seg = (on: boolean) =>
    `min-h-[38px] flex-1 rounded-full px-4 font-sans text-[13.5px] font-bold transition-colors ${
      on ? "bg-surface text-ink shadow-[var(--shadowSm)]" : "text-ink2 hover:text-ink"
    }`;
  return (
    <section>
      <h2 className="mb-2 font-display text-[18px] font-bold tracking-[-0.02em]">{t(["Preferences", "Mapendeleo"] as const)}</h2>
      <Card className="divide-y divide-line">
        <div className="flex items-center justify-between gap-4 px-4 py-3">
          <span className="font-sans text-[14.5px] font-semibold text-ink">{t(["Language", "Lugha"] as const)}</span>
          <div className="flex w-[200px] rounded-full border border-line bg-surface2 p-[3px]">
            <button onClick={() => setLang("en")} className={seg(lang === "en")}>English</button>
            <button onClick={() => setLang("sw")} className={seg(lang === "sw")}>Kiswahili</button>
          </div>
        </div>
        <div className="flex items-center justify-between gap-4 px-4 py-3">
          <span className="font-sans text-[14.5px] font-semibold text-ink">{t(["Appearance", "Mwonekano"] as const)}</span>
          <div className="flex w-[200px] rounded-full border border-line bg-surface2 p-[3px]">
            <button onClick={() => theme === "dark" && toggleTheme()} className={seg(theme === "light")}>{t(["Light", "Mwanga"] as const)}</button>
            <button onClick={() => theme === "light" && toggleTheme()} className={seg(theme === "dark")}>{t(["Dark", "Giza"] as const)}</button>
          </div>
        </div>
      </Card>
    </section>
  );
}
