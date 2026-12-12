"use client";

import Link from "next/link";
import { LangToggle } from "@/components/LangToggle";
import { useRouter } from "next/navigation";
import { useCallback, useEffect, useRef, useState } from "react";
import { ARROW_LEFT, CHECK, Icon, PIN, SHIELD, WARNING } from "@/components/Icon";
import { PinMap } from "@/components/PinMap";
import { PrimaryButton } from "@/components/ui";
import { api, ApiError, mediaSrc } from "@/lib/api";
import { useSession, useT } from "@/lib/session";
import type { CitizenshipDocument, Media } from "@/lib/types";

/**
 * Registration: who you are, proof of citizenship, and where you live.
 *
 * Every customer and worker comes through here once, after their first
 * sign-in. Nobody can hire or work until an administrator approves it — the
 * API enforces that; this page is how the evidence gets to them.
 */

const DOCS: { value: CitizenshipDocument; label: readonly [string, string]; hint: readonly [string, string] }[] = [
  { value: "national_id", label: ["National ID (NIDA)", "Kitambulisho cha Taifa (NIDA)"], hint: ["The card or your NIDA number slip", "Kadi au karatasi ya namba ya NIDA"] },
  { value: "passport", label: ["Tanzanian passport", "Pasipoti ya Tanzania"], hint: ["The photo page", "Ukurasa wenye picha"] },
  { value: "voter_id", label: ["Voter's ID", "Kitambulisho cha Mpiga Kura"], hint: ["Front of the card", "Upande wa mbele wa kadi"] },
  { value: "birth_certificate", label: ["Birth certificate", "Cheti cha Kuzaliwa"], hint: ["The full certificate", "Cheti chote"] },
];

type Fix = { lat: number; lng: number; accuracy: number };
type LocState = "idle" | "asking" | "denied" | "unavailable" | "ok";

export default function RegisterPage() {
  const router = useRouter();
  const t = useT();
  const { user, loading, refreshUser, isAgent, isAdmin, signOut } = useSession();

  const [step, setStep] = useState<0 | 1 | 2 | 3>(0);
  const [intent, setIntent] = useState<"hire" | "work" | null>(null);
  const [name, setName] = useState("");
  const [docType, setDocType] = useState<CitizenshipDocument>("national_id");
  const [docNumber, setDocNumber] = useState("");
  const [doc, setDoc] = useState<Media | null>(null);
  const [uploading, setUploading] = useState(false);

  const [loc, setLoc] = useState<LocState>("idle");
  const [fix, setFix] = useState<Fix | null>(null);
  const [pin, setPin] = useState<[number, number] | null>(null);
  const [label, setLabel] = useState("");

  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    if (user && !name) setName(user.full_name === "KAZI customer" ? "" : user.full_name);
  }, [user, name]);

  // Staff and approved accounts have nothing to do here.
  useEffect(() => {
    if (loading) return;
    if (!user) router.replace("/signin?next=/register");
    else if (isAgent || isAdmin || user.identity_status === "approved") router.replace("/");
  }, [loading, user, isAgent, isAdmin, router]);

  const locate = useCallback(() => {
    if (typeof navigator === "undefined" || !navigator.geolocation) {
      setLoc("unavailable");
      return;
    }
    setLoc("asking");
    setError(null);
    navigator.geolocation.getCurrentPosition(
      (pos) => {
        const f = { lat: pos.coords.latitude, lng: pos.coords.longitude, accuracy: pos.coords.accuracy };
        setFix(f);
        setPin((p) => p ?? [f.lat, f.lng]);
        setLoc("ok");
      },
      (err) => setLoc(err.code === err.PERMISSION_DENIED ? "denied" : "unavailable"),
      { enableHighAccuracy: true, timeout: 15_000, maximumAge: 0 },
    );
  }, []);

  // Ask as soon as the location step opens.
  useEffect(() => {
    if (step === 3 && loc === "idle") locate();
  }, [step, loc, locate]);

  // Name the place under the pin, so the reviewer and the person both see it.
  const lookup = useRef(0);
  useEffect(() => {
    if (!pin) return;
    const id = ++lookup.current;
    const timer = setTimeout(() => {
      void api
        .reverseGeocode(pin[0], pin[1])
        .then((p) => {
          if (id === lookup.current && p.resolved) setLabel(p.label);
        })
        .catch(() => {});
    }, 400);
    return () => clearTimeout(timer);
  }, [pin]);

  async function pickFile(file: File | undefined) {
    if (!file) return;
    setUploading(true);
    setError(null);
    try {
      setDoc(await api.upload(file, "verification_document"));
    } catch (err) {
      setError(err instanceof ApiError ? err.message : t(["Could not upload that file.", "Imeshindwa kupakia faili hilo."] as const));
    } finally {
      setUploading(false);
    }
  }

  async function submit() {
    if (!doc || !pin || !fix) return;
    setBusy(true);
    setError(null);
    try {
      if (name.trim() && name.trim() !== user?.full_name) await api.updateMe({ full_name: name.trim() });
      await api.submitRegistration({
        intent: intent ?? "hire",
        document_type: docType,
        document_media_id: doc.id,
        document_number: docNumber.trim() || undefined,
        lat: pin[0],
        lng: pin[1],
        gps_lat: fix.lat,
        gps_lng: fix.lng,
        accuracy_m: Math.round(fix.accuracy),
        place_label: label.trim() || undefined,
      });
      await refreshUser();
      window.scrollTo(0, 0);
    } catch (err) {
      setError(err instanceof ApiError ? err.message : t(["Could not submit. Try again.", "Imeshindwa kutuma. Jaribu tena."] as const));
    } finally {
      setBusy(false);
    }
  }

  if (loading || !user) return <div className="min-h-screen bg-bg" />;

  const status = user.identity_status;

  return (
    <div className="min-h-screen bg-bg">
      <header className="border-b border-line bg-surface">
        <div className="mx-auto flex h-[64px] max-w-3xl items-center justify-between px-5">
          <Link href="/" className="flex items-baseline gap-[5px] no-underline hover:no-underline">
            <span className="font-display text-[24px] font-extrabold leading-none tracking-[-0.04em] text-brand">KAZI</span>
            <span className="mb-[3px] h-[6px] w-[6px] rounded-full bg-accent" />
          </Link>
          <div className="flex items-center gap-2">
            <LangToggle />
            <button onClick={() => void signOut().then(() => router.replace("/"))} className="kz-btn kz-btn-quiet kz-btn-sm">
              {t(["Sign out", "Toka"] as const)}
            </button>
          </div>
        </div>
      </header>

      <main className="mx-auto max-w-3xl px-5 py-10">
        {status === "pending" ? (
          <Pending worker={user.intent === "work"} />
        ) : (
          <>
            <h1 className="font-display text-[30px] font-extrabold leading-[1.15] tracking-[-0.03em] text-ink sm:text-[36px]">
              {t(["Register your account", "Sajili akaunti yako"] as const)}
            </h1>
            <p className="mt-2 max-w-xl font-sans text-[15.5px] font-medium leading-[1.6] text-ink2">
              {t([
                "To keep everyone safe, every customer and worker is verified by our team. It takes a few minutes, and you only do it once.",
                "Kwa usalama wa wote, kila mteja na mfanyakazi anathibitishwa na timu yetu. Inachukua dakika chache, mara moja tu.",
              ] as const)}
            </p>

            {status === "rejected" && user.identity_note && (
              <div role="alert" className="mt-6 flex gap-3 rounded-2xl border border-danger/40 bg-danger-soft p-4">
                <Icon d={WARNING} size={20} width={2.2} className="mt-[2px] flex-none text-danger" />
                <div>
                  <p className="font-sans text-[14.5px] font-bold text-danger">
                    {t(["We couldn't verify your last submission", "Hatukuweza kuthibitisha ombi lako la mwisho"] as const)}
                  </p>
                  <p className="mt-1 font-sans text-[14px] font-medium text-ink">{user.identity_note}</p>
                </div>
              </div>
            )}

            <ol className="mt-8 grid grid-cols-4 gap-2">
              {(
                [
                  ["Who you are", "Wewe ni nani"],
                  ["Your details", "Taarifa zako"],
                  ["Citizenship", "Uraia"],
                  ["Where you live", "Unapoishi"],
                ] as const
              ).map((l, i) => {
                const n = i as 0 | 1 | 2 | 3;
                return (
                  <li key={l[0]}>
                    <div className={`h-1 rounded-full ${n <= step ? "bg-brand" : "bg-line"}`} />
                    <p className={`mt-2 font-sans text-[12.5px] font-bold ${n === step ? "text-ink" : "text-ink3"}`}>
                      {i + 1}. {t(l)}
                    </p>
                  </li>
                );
              })}
            </ol>

            <section className="mt-6 rounded-3xl border border-line bg-surface p-6 shadow-[var(--shadow)] sm:p-8">
              {step === 0 && (
                <>
                  <h2 className="font-sans text-[19px] font-bold text-ink">{t(["Who are you?", "Wewe ni nani?"] as const)}</h2>
                  <p className="mt-1 font-sans text-[14px] font-medium text-ink2">
                    {t([
                      "Choose how you'll use KAZI. You can switch between hiring and working later.",
                      "Chagua jinsi utakavyotumia KAZI. Unaweza kubadilisha kati ya kuajiri na kufanya kazi baadaye.",
                    ] as const)}
                  </p>
                  <div className="mt-6 grid gap-4 sm:grid-cols-2">
                    {(
                      [
                        [
                          "hire",
                          "M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM4.5 21c.8-4 3.9-6 7.5-6s6.7 2 7.5 6",
                          ["I'm a task provider", "Mimi ni mtoa kazi"],
                          ["I want to hire people to do jobs for me — cleaning, repairs, moving and more.", "Nataka kuajiri watu wanifanyie kazi — usafi, matengenezo, kuhamisha na zaidi."],
                        ],
                        [
                          "work",
                          "M4 7.5h16v13H4zM8 7.5V4h8v3.5M4 12h16",
                          ["I'm a worker", "Mimi ni mfanyakazi"],
                          ["I want to find jobs near me and get paid for my skills.", "Nataka kupata kazi karibu nami na kulipwa kwa ujuzi wangu."],
                        ],
                      ] as const
                    ).map(([value, d, title, body]) => {
                      const on = intent === value;
                      return (
                        <button
                          key={value}
                          onClick={() => setIntent(value)}
                          aria-pressed={on}
                          className={`flex flex-col items-start rounded-2xl border-[1.5px] p-5 text-left transition-colors ${
                            on ? "border-brand bg-brand-soft" : "border-line bg-surface hover:border-ink3/50"
                          }`}
                        >
                          <span className="flex w-full items-center justify-between">
                            <span className={`grid h-12 w-12 place-items-center rounded-xl ${on ? "bg-brand text-brand-ink" : "bg-surface2 text-brand"}`}>
                              <Icon d={d} size={22} width={2} />
                            </span>
                            <span className={`grid h-6 w-6 place-items-center rounded-full border-2 ${on ? "border-brand bg-brand text-brand-ink" : "border-line"}`}>
                              {on && <Icon d={CHECK} size={12} width={3.2} />}
                            </span>
                          </span>
                          <span className="mt-4 font-sans text-[17px] font-bold text-ink">{t(title)}</span>
                          <span className="mt-1 font-sans text-[14px] font-medium leading-[1.55] text-ink2">{t(body)}</span>
                        </button>
                      );
                    })}
                  </div>
                  <PrimaryButton className="mt-7" disabled={!intent} onClick={() => setStep(1)}>
                    {t(["Continue", "Endelea"] as const)}
                  </PrimaryButton>
                </>
              )}

              {step === 1 && (
                <>
                  <h2 className="font-sans text-[19px] font-bold text-ink">{t(["Your details", "Taarifa zako"] as const)}</h2>
                  <label className="mt-6 block">
                    <span className="mb-2 block font-sans text-[13px] font-bold text-ink">
                      {t(["Full name, as on your document", "Jina kamili, kama kwenye hati"] as const)}
                    </span>
                    <input value={name} onChange={(e) => setName(e.target.value)} placeholder="Fatma Hamad" className="kz-input" autoComplete="name" />
                  </label>
                  <label className="mt-5 block">
                    <span className="mb-2 block font-sans text-[13px] font-bold text-ink">{t(["Phone number", "Namba ya simu"] as const)}</span>
                    <input value={user.phone ?? ""} disabled className="kz-input text-ink3" />
                  </label>
                  <div className="mt-7 flex gap-3">
                    <button onClick={() => setStep(0)} className="kz-btn kz-btn-secondary kz-btn-lg" aria-label={t(["Back", "Rudi"] as const)}>
                      <Icon d={ARROW_LEFT} size={16} width={2.4} />
                    </button>
                    <PrimaryButton disabled={name.trim().length < 3} onClick={() => setStep(2)}>
                      {t(["Continue", "Endelea"] as const)}
                    </PrimaryButton>
                  </div>
                </>
              )}

              {step === 2 && (
                <>
                  <h2 className="font-sans text-[19px] font-bold text-ink">{t(["Proof of Tanzanian citizenship", "Uthibitisho wa uraia wa Tanzania"] as const)}</h2>
                  <p className="mt-1 font-sans text-[14px] font-medium text-ink2">
                    {t([
                      "Choose one document. Only our verification team sees it — never customers or workers.",
                      "Chagua hati moja. Timu ya uthibitisho pekee ndiyo inaiona — si wateja wala wafanyakazi.",
                    ] as const)}
                  </p>

                  <div className="mt-6 grid gap-3 sm:grid-cols-2">
                    {DOCS.map((d) => (
                      <button
                        key={d.value}
                        onClick={() => setDocType(d.value)}
                        aria-pressed={docType === d.value}
                        className={`flex items-start gap-3 rounded-2xl border-[1.5px] p-4 text-left transition-colors ${
                          docType === d.value ? "border-brand bg-brand-soft" : "border-line bg-surface hover:border-ink3/50"
                        }`}
                      >
                        <span
                          className={`mt-[2px] grid h-5 w-5 flex-none place-items-center rounded-full border-2 ${
                            docType === d.value ? "border-brand bg-brand text-brand-ink" : "border-line"
                          }`}
                        >
                          {docType === d.value && <Icon d={CHECK} size={11} width={3.2} />}
                        </span>
                        <span>
                          <span className="block font-sans text-[14.5px] font-bold text-ink">{t(d.label)}</span>
                          <span className="block font-sans text-[12.5px] font-medium text-ink3">{t(d.hint)}</span>
                        </span>
                      </button>
                    ))}
                  </div>

                  <label className="mt-5 block">
                    <span className="mb-2 block font-sans text-[13px] font-bold text-ink">
                      {t(["Document number (optional)", "Namba ya hati (si lazima)"] as const)}
                    </span>
                    <input value={docNumber} onChange={(e) => setDocNumber(e.target.value)} className="kz-input" maxLength={64} />
                  </label>

                  <div className="mt-5">
                    <span className="mb-2 block font-sans text-[13px] font-bold text-ink">
                      {t(["Photo or scan of the document", "Picha au skani ya hati"] as const)}
                    </span>
                    {doc ? (
                      <div className="flex items-center gap-4 rounded-2xl border border-line bg-surface2 p-3">
                        {doc.content_type.startsWith("image/") ? (
                          // eslint-disable-next-line @next/next/no-img-element -- signed, short-lived URL
                          <img src={mediaSrc(doc.url)} alt="" className="h-16 w-24 rounded-lg object-cover" />
                        ) : (
                          <span className="grid h-16 w-24 place-items-center rounded-lg bg-surface font-sans text-[12px] font-extrabold text-ink2">PDF</span>
                        )}
                        <div className="min-w-0 flex-1">
                          <p className="flex items-center gap-2 font-sans text-[14px] font-bold text-success">
                            <Icon d={CHECK} size={15} width={2.8} /> {t(["Uploaded", "Imepakiwa"] as const)}
                          </p>
                          <p className="font-sans text-[12.5px] text-ink3">{Math.round(doc.byte_size / 1024)} KB</p>
                        </div>
                        <label className="kz-btn kz-btn-secondary kz-btn-sm cursor-pointer">
                          {t(["Replace", "Badilisha"] as const)}
                          <input type="file" accept="image/*,application/pdf" className="hidden" onChange={(e) => void pickFile(e.target.files?.[0])} />
                        </label>
                      </div>
                    ) : (
                      <label className="flex cursor-pointer flex-col items-center rounded-2xl border-[1.5px] border-dashed border-line bg-surface2/60 px-6 py-9 text-center transition-colors hover:border-brand hover:bg-brand-soft">
                        <span className="grid h-12 w-12 place-items-center rounded-xl bg-brand-soft text-brand">
                          <Icon d={SHIELD} size={22} width={2} />
                        </span>
                        <span className="mt-3 font-sans text-[15px] font-bold text-ink">
                          {uploading ? t(["Uploading…", "Inapakia…"] as const) : t(["Choose a photo or PDF", "Chagua picha au PDF"] as const)}
                        </span>
                        <span className="mt-1 font-sans text-[12.5px] font-medium text-ink3">
                          {t(["Make sure every corner is visible and the text is sharp.", "Hakikisha pembe zote zinaonekana na maandishi yanasomeka."] as const)}
                        </span>
                        <input
                          type="file"
                          accept="image/*,application/pdf"
                          capture="environment"
                          className="hidden"
                          disabled={uploading}
                          data-testid="registration-document"
                          onChange={(e) => void pickFile(e.target.files?.[0])}
                        />
                      </label>
                    )}
                  </div>

                  {error && <Alert>{error}</Alert>}

                  <div className="mt-7 flex gap-3">
                    <button onClick={() => setStep(1)} className="kz-btn kz-btn-secondary kz-btn-lg">
                      <Icon d={ARROW_LEFT} size={16} width={2.4} />
                    </button>
                    <PrimaryButton disabled={!doc || uploading} onClick={() => setStep(3)}>
                      {t(["Continue", "Endelea"] as const)}
                    </PrimaryButton>
                  </div>
                </>
              )}

              {step === 3 && (
                <>
                  <h2 className="font-sans text-[19px] font-bold text-ink">{t(["Mark where you live", "Weka alama unapoishi"] as const)}</h2>
                  <p className="mt-1 font-sans text-[14px] font-medium text-ink2">
                    {t([
                      "We use your phone's location to start. Tap the map or drag the pin onto your home.",
                      "Tunaanza na mahali simu yako ilipo. Gusa ramani au buruta alama hadi nyumbani kwako.",
                    ] as const)}
                  </p>

                  {loc === "asking" && (
                    <div className="mt-6 flex items-center gap-3 rounded-2xl border border-line bg-surface2 p-5">
                      <span className="kz-spin h-5 w-5 rounded-full border-2 border-brand border-t-transparent" />
                      <p className="font-sans text-[14.5px] font-semibold text-ink">
                        {t(["Finding your location… allow access if your browser asks.", "Tunatafuta mahali ulipo… ruhusu kivinjari kikiuliza."] as const)}
                      </p>
                    </div>
                  )}

                  {(loc === "denied" || loc === "unavailable") && (
                    <div role="alert" className="mt-6 rounded-2xl border border-danger/40 bg-danger-soft p-5">
                      <p className="flex items-center gap-2 font-sans text-[15.5px] font-bold text-danger">
                        <Icon d={PIN} size={18} width={2.2} />
                        {t(["Location is off", "Mahali pamezimwa"] as const)}
                      </p>
                      <p className="mt-2 font-sans text-[14px] font-medium leading-[1.6] text-ink">
                        {loc === "denied"
                          ? t([
                              "You can't register with location turned off. Allow location for this site in your browser settings (the icon next to the address bar), then try again.",
                              "Huwezi kusajili mahali pakiwa pamezimwa. Ruhusu mahali kwa tovuti hii kwenye mipangilio ya kivinjari, kisha jaribu tena.",
                            ] as const)
                          : t([
                              "We couldn't get your location. Turn on location services on your device, then try again.",
                              "Hatukuweza kupata mahali ulipo. Washa huduma za mahali kwenye kifaa chako, kisha jaribu tena.",
                            ] as const)}
                      </p>
                      <button onClick={locate} className="kz-btn kz-btn-primary mt-4">
                        {t(["Try again", "Jaribu tena"] as const)}
                      </button>
                    </div>
                  )}

                  {loc === "ok" && pin && fix && (
                    <>
                      <div className="mt-6 h-[340px] overflow-hidden rounded-2xl border border-line sm:h-[400px]">
                        <PinMap pinAt={pin} gps={[fix.lat, fix.lng]} accuracy={fix.accuracy} onPick={(lat, lng) => setPin([lat, lng])} />
                      </div>
                      <p className="mt-2 font-sans text-[12px] font-medium text-ink3">
                        {t([`Phone location accurate to about ${Math.round(fix.accuracy)} m`, `Usahihi wa mahali takriban mita ${Math.round(fix.accuracy)}`] as const)}
                      </p>
                      <label className="mt-5 block">
                        <span className="mb-2 block font-sans text-[13px] font-bold text-ink">
                          {t(["Describe your home (street, house number, landmark)", "Eleza nyumbani (mtaa, namba ya nyumba, alama)"] as const)}
                        </span>
                        <input value={label} onChange={(e) => setLabel(e.target.value)} className="kz-input" maxLength={255} />
                      </label>
                    </>
                  )}

                  {error && <Alert>{error}</Alert>}

                  <div className="mt-7 flex gap-3">
                    <button onClick={() => setStep(2)} className="kz-btn kz-btn-secondary kz-btn-lg">
                      <Icon d={ARROW_LEFT} size={16} width={2.4} />
                    </button>
                    <PrimaryButton disabled={busy || loc !== "ok" || !pin} onClick={() => void submit()}>
                      {busy ? t(["Submitting…", "Inatuma…"] as const) : t(["Submit for verification", "Tuma kwa uthibitisho"] as const)}
                    </PrimaryButton>
                  </div>
                </>
              )}
            </section>
          </>
        )}
      </main>
    </div>
  );
}

function Alert({ children }: { children: React.ReactNode }) {
  return (
    <p role="alert" className="mt-5 rounded-xl border border-danger/40 bg-danger-soft p-3 font-sans text-[13.5px] font-semibold text-danger">
      {children}
    </p>
  );
}

function Pending({ worker }: { worker: boolean }) {
  const t = useT();
  return (
    <div className="rounded-3xl border border-line bg-surface p-8 text-center shadow-[var(--shadow)] sm:p-12">
      <span className="mx-auto grid h-16 w-16 place-items-center rounded-2xl bg-accent-soft text-accent-ink">
        <Icon d="M12 7.5V12l3 2M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0z" size={28} width={2} />
      </span>
      <h1 className="mt-6 font-display text-[28px] font-extrabold tracking-[-0.03em] text-ink">
        {t(["Your registration is being reviewed", "Usajili wako unakaguliwa"] as const)}
      </h1>
      <p className="mx-auto mt-3 max-w-md font-sans text-[15.5px] font-medium leading-[1.6] text-ink2">
        {worker
          ? t([
              "Our team checks every document by hand. As soon as you're approved, you'll set up your worker profile — your services and prices — and start getting jobs.",
              "Timu yetu inakagua kila hati kwa mkono. Ukiidhinishwa, utaweka wasifu wako wa mfanyakazi — huduma na bei — na kuanza kupata kazi.",
            ] as const)
          : t([
              "Our team checks every document by hand. We'll notify you as soon as you're approved — then you can start hiring.",
              "Timu yetu inakagua kila hati kwa mkono. Tutakujulisha mara utakapoidhinishwa — kisha utaweza kuanza kuajiri.",
            ] as const)}
      </p>
      <Link href="/" className="kz-btn kz-btn-primary kz-btn-lg mt-8">
        {t(["Browse KAZI while you wait", "Tazama KAZI ukisubiri"] as const)}
      </Link>
    </div>
  );
}
