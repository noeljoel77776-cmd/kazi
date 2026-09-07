"use client";

import { useRouter } from "next/navigation";
import { useEffect, useState } from "react";
import { CHECK, Icon, LOGOUT, PIN } from "@/components/Icon";
import { Card, PrimaryButton } from "@/components/ui";
import { api, ApiError } from "@/lib/api";
import { C } from "@/lib/copy";
import { useSession, useT } from "@/lib/session";
import type { Address, Notification, PaymentMethod } from "@/lib/types";

export default function AccountPage() {
  const router = useRouter();
  const { user, signOut, isWorker } = useSession();
  const t = useT();

  const [addresses, setAddresses] = useState<Address[]>([]);
  const [methods, setMethods] = useState<PaymentMethod[]>([]);
  const [notes, setNotes] = useState<Notification[]>([]);
  const [error, setError] = useState<string | null>(null);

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

  if (!user) return null;

  return (
    <div className="mx-auto flex max-w-2xl flex-col gap-5">
      <h1 className="font-display text-2xl font-bold tracking-[-0.02em]">{t(C.account)}</h1>

      <Card className="flex items-center gap-4 p-4">
        <span className="grid h-[58px] w-[58px] flex-none place-items-center rounded-[19px] bg-accent-soft font-display text-xl font-extrabold text-accent-ink">
          {user.initials}
        </span>
        <div className="min-w-0 flex-1">
          <p className="font-sans text-[17px] font-bold">{user.full_name}</p>
          <p className="mt-[3px] font-sans text-[12.5px] font-semibold text-ink2">{user.phone}</p>
          {user.phone_verified && (
            <span className="mt-2 inline-flex items-center gap-[5px] rounded-full bg-brand-soft px-[9px] py-1 font-sans text-[10.5px] font-bold text-brand">
              <Icon d={CHECK} size={10} width={3} />
              {t(C.phoneVerified)}
            </span>
          )}
          <p className="mt-2 font-sans text-[11.5px] font-semibold text-ink3">
            {user.roles.join(" · ")}
          </p>
        </div>
      </Card>

      {error && (
        <p role="alert" className="rounded-xl border border-danger bg-danger-soft p-3 font-sans text-[13px] font-semibold text-danger">
          {error}
        </p>
      )}

      <AddressSection addresses={addresses} onChange={load} onError={setError} />
      <PaymentSection methods={methods} onChange={load} onError={setError} />

      {notes.length > 0 && (
        <section>
          <h2 className="mb-2 font-display text-[15px] font-bold">
            {t(["Notifications", "Taarifa"] as const)}
          </h2>
          <Card className="overflow-hidden">
            {notes.slice(0, 8).map((n, i) => (
              <div
                key={n.id}
                className={`px-4 py-3 ${i < Math.min(notes.length, 8) - 1 ? "border-b border-line" : ""}`}
              >
                <p className="font-sans text-[13.5px] font-bold text-ink">{n.title}</p>
                <p className="mt-[2px] font-sans text-[12.5px] font-medium text-ink2">{n.body}</p>
              </div>
            ))}
          </Card>
        </section>
      )}

      {!isWorker && (
        <Card className="p-4">
          <h2 className="font-display text-[15px] font-bold">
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
        <h2 className="font-display text-[15px] font-bold">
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
        <h2 className="font-display text-[15px] font-bold">{t(C.paymentMethod)}</h2>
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
