"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useState } from "react";
import { LangToggle } from "@/components/LangToggle";
import { Icon, ARROW_LEFT, CHECK, ENVELOPE } from "@/components/Icon";
import { PrimaryButton, StepBar } from "@/components/ui";
import { api, ApiError } from "@/lib/api";
import { useFeature } from "@/lib/features";
import { useSession, useT } from "@/lib/session";
import { C } from "@/lib/copy";
import { peekDraft, safeNext } from "@/lib/draft";

export default function SignInPage() {
  const router = useRouter();
  const { signIn } = useSession();
  const t = useT();

  const passwordSignInOn = useFeature("auth.password");
  const webOn = useFeature("web.enabled");
  const [step, setStep] = useState<"phone" | "code" | "staff">("phone");
  // With the website switched off only staff may sign in here (the API
  // refuses everyone else), so the page is the staff form and nothing else.
  useEffect(() => {
    if (!webOn) setStep("staff");
  }, [webOn]);
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [phone, setPhone] = useState("");
  const [name, setName] = useState("");
  const [code, setCode] = useState("");
  const [devCode, setDevCode] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function sendCode() {
    setBusy(true);
    setError(null);
    try {
      const res = await api.startPhone(phone, name || undefined);
      setDevCode(res.dev_code);
      setStep("code");
    } catch (err) {
      setError(err instanceof ApiError ? err.message : "Could not send the code");
    } finally {
      setBusy(false);
    }
  }

  async function verify() {
    setBusy(true);
    setError(null);
    try {
      const pair = await api.verifyPhone(phone, code);
      await signIn(pair);
      router.replace(safeNext(new URLSearchParams(window.location.search).get("next")));
    } catch (err) {
      setError(err instanceof ApiError ? err.message : "Could not verify the code");
    } finally {
      setBusy(false);
    }
  }

  async function signInWithPassword() {
    setBusy(true);
    setError(null);
    try {
      const pair = await api.passwordSignIn(email, password);
      await signIn(pair);
      router.replace(safeNext(new URLSearchParams(window.location.search).get("next")));
    } catch (err) {
      setError(
        err instanceof ApiError ? err.message : "Could not sign you in",
      );
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="grid min-h-screen grid-cols-[minmax(0,1fr)] bg-bg lg:grid-cols-[minmax(0,1fr)_minmax(0,1.1fr)]">
      <BrandPanel />
      <div className="flex min-h-screen flex-col bg-bg px-6 py-8 sm:px-10">
      <div className="flex items-center justify-between">
        <Link href="/" className="flex items-baseline gap-[5px] no-underline hover:no-underline lg:invisible">
          <span className="font-display text-[28px] font-extrabold leading-none tracking-[-0.04em] text-brand">
            KAZI
          </span>
          <span className="mb-[4px] h-[6px] w-[6px] rounded-full bg-accent" />
        </Link>
        <div className="flex items-center gap-2">
          <LangToggle />
          <Link href="/" aria-label={t(["Back to site", "Rudi kwenye tovuti"] as const)} className="kz-btn kz-btn-quiet kz-btn-sm">
            <Icon d={ARROW_LEFT} size={15} width={2.4} />
            <span className="hidden sm:inline">{t(["Back to site", "Rudi kwenye tovuti"] as const)}</span>
          </Link>
        </div>
      </div>
      <div className="mx-auto flex w-full max-w-[420px] flex-1 flex-col justify-center py-10">
      <div className="kz-up rounded-[28px] border border-line bg-surface p-6 shadow-[var(--shadowLg)] sm:p-8">

      {step === "phone" ? (
        <>
          <SavedJob />
          <StepBar step={1} />
          <h1 className="mb-2 font-display text-[27px] font-bold leading-[1.2] tracking-[-0.02em]">
            {t(C.phoneTitle)}
          </h1>
          <p className="mb-6 font-sans text-[14.5px] font-medium leading-[1.6] text-ink2">
            {t(C.phoneBody)}
          </p>

          <label htmlFor="phone" className="mb-2 block font-sans text-[13px] font-bold">
            {t(C.phoneLabel)}
          </label>
          <div className="flex min-h-[58px] items-center gap-[10px] rounded-[14px] border-[1.5px] border-line bg-surface px-[14px] shadow-[var(--shadowSm)] transition-[border-color,box-shadow] focus-within:border-brand focus-within:shadow-[var(--ring)]">
            <span className="font-sans text-base font-bold text-ink2">+255</span>
            <div className="h-[26px] w-px bg-line" />
            <input
              id="phone"
              value={phone}
              onChange={(e) => setPhone(e.target.value)}
              inputMode="numeric"
              autoComplete="tel-national"
              placeholder="712 345 678"
              autoFocus
              onKeyDown={(e) => {
                if (e.key === "Enter" && !busy && phone.replace(/\D/g, "").length >= 9) void sendCode();
              }}
              className="min-w-0 flex-1 border-0 bg-transparent font-sans text-[17px] font-semibold text-ink outline-none"
            />
          </div>
          <p className="mt-2 font-sans text-[12.5px] font-medium text-ink3">
            {t(C.phoneExample)}
          </p>

          <label htmlFor="name" className="mb-2 mt-5 block font-sans text-[13px] font-bold">
            {t(["Your name (new accounts)", "Jina lako (akaunti mpya)"] as const)}
          </label>
          <input
            id="name"
            value={name}
            onChange={(e) => setName(e.target.value)}
            placeholder="Fatma Hamad"
            onKeyDown={(e) => {
              if (e.key === "Enter" && !busy && phone.replace(/\D/g, "").length >= 9) void sendCode();
            }}
            className="min-h-[52px] w-full rounded-[14px] border-[1.5px] border-line bg-surface px-4 font-sans text-[15px] font-medium text-ink shadow-[var(--shadowSm)] outline-none transition-[border-color,box-shadow] focus:border-brand focus:shadow-[var(--ring)]"
          />

          {error && <ErrorNote>{error}</ErrorNote>}

          <PrimaryButton
            onClick={sendCode}
            disabled={busy || phone.replace(/\D/g, "").length < 9}
            icon={<Icon d={ENVELOPE} size={19} width={2.3} />}
            className="mt-6"
          >
            {t(C.sendCode)}
          </PrimaryButton>

          {/* Staff work from a desk and should not wait on an SMS to a handset
              that may not be theirs. Kept small and out of the way: almost
              nobody signing in here is staff, and an administrator can hide it
              entirely with the auth.password switch. */}
          {passwordSignInOn && (
          <button
            onClick={() => {
              setStep("staff");
              setError(null);
            }}
            className="mx-auto mt-5 block font-sans text-[13px] font-bold text-ink3 underline underline-offset-4 hover:text-ink2"
          >
            {t(["Staff sign in", "Kuingia kwa wafanyakazi"] as const)}
          </button>
          )}
        </>
      ) : step === "staff" ? (
        <>
          {webOn && (
            <button
              onClick={() => {
                setStep("phone");
                setError(null);
              }}
              className="mb-2 flex min-h-[44px] items-center gap-2 font-sans text-sm font-bold text-ink2"
            >
              <Icon d={ARROW_LEFT} size={18} width={2.4} />
              {t(C.back)}
            </button>
          )}
          <h1 className="mb-2 font-display text-[27px] font-bold leading-[1.2] tracking-[-0.02em]">
            {t(["Staff sign in", "Kuingia kwa wafanyakazi"] as const)}
          </h1>
          <p className="mb-6 font-sans text-[14.5px] font-medium leading-[1.6] text-ink2">
            {t([
              "For agents and administrators. Everyone else signs in with their phone.",
              "Kwa mawakala na wasimamizi. Wengine wote wanaingia kwa simu.",
            ] as const)}
          </p>

          <label htmlFor="email" className="mb-2 block font-sans text-[13px] font-bold">
            {t(["Email", "Barua pepe"] as const)}
          </label>
          <input
            id="email"
            type="email"
            value={email}
            onChange={(e) => setEmail(e.target.value)}
            autoComplete="username"
            placeholder="you@kazi.co.tz"
            className="min-h-[58px] w-full rounded-[14px] border-[1.5px] border-line bg-surface px-[14px] font-sans text-base font-semibold text-ink shadow-[var(--shadowSm)] outline-none transition-[border-color,box-shadow] focus:border-brand focus:shadow-[var(--ring)]"
          />

          <label
            htmlFor="password"
            className="mb-2 mt-4 block font-sans text-[13px] font-bold"
          >
            {t(["Password", "Nenosiri"] as const)}
          </label>
          <input
            id="password"
            type="password"
            value={password}
            onChange={(e) => setPassword(e.target.value)}
            autoComplete="current-password"
            onKeyDown={(e) => {
              if (e.key === "Enter" && email && password && !busy) {
                void signInWithPassword();
              }
            }}
            className="min-h-[58px] w-full rounded-[14px] border-[1.5px] border-line bg-surface px-[14px] font-sans text-base font-semibold text-ink shadow-[var(--shadowSm)] outline-none transition-[border-color,box-shadow] focus:border-brand focus:shadow-[var(--ring)]"
          />

          {error && <ErrorNote>{error}</ErrorNote>}

          <PrimaryButton
            onClick={signInWithPassword}
            disabled={busy || !email || !password}
            icon={<Icon d={CHECK} size={19} width={2.5} />}
            className="mt-6"
          >
            {t(["Sign in", "Ingia"] as const)}
          </PrimaryButton>
        </>
      ) : (
        <>
          <button
            onClick={() => setStep("phone")}
            className="mb-2 flex min-h-[44px] items-center gap-2 font-sans text-sm font-bold text-ink2"
          >
            <Icon d={ARROW_LEFT} size={18} width={2.4} />
            {t(C.back)}
          </button>
          <StepBar step={2} />
          <h1 className="mb-2 font-display text-[27px] font-bold leading-[1.2] tracking-[-0.02em]">
            {t(C.otpTitle)}
          </h1>
          <p className="mb-6 font-sans text-[14.5px] font-medium leading-[1.6] text-ink2">
            {t(C.otpSentTo)} <strong className="text-ink">{phone}</strong>
          </p>

          {devCode && (
            <div className="mb-4 rounded-2xl border border-accent bg-accent-soft p-3 font-sans text-[13px] font-semibold text-accent-ink">
              {t([
                "Development mode — no SMS is sent. Your code is",
                "Hali ya majaribio — hakuna SMS. Namba yako ni",
              ] as const)}{" "}
              <strong>{devCode}</strong>
            </div>
          )}

          <input
            value={code}
            onChange={(e) => setCode(e.target.value.replace(/\D/g, "").slice(0, 4))}
            inputMode="numeric"
            autoComplete="one-time-code"
            placeholder="0000"
            autoFocus
            onKeyDown={(e) => {
              if (e.key === "Enter" && !busy && code.length === 4) void verify();
            }}
            className="w-full rounded-2xl border-[1.5px] border-line bg-surface py-4 text-center font-sans text-[32px] font-extrabold tracking-[0.4em] text-ink shadow-[var(--shadowSm)] outline-none transition-[border-color,box-shadow] focus:border-brand focus:shadow-[var(--ring)]"
          />

          {error && <ErrorNote>{error}</ErrorNote>}

          <PrimaryButton
            onClick={verify}
            disabled={busy || code.length < 4}
            icon={<Icon d={CHECK} size={19} width={2.5} />}
            className="mt-6"
          >
            {t(C.verify)}
          </PrimaryButton>
        </>
      )}

      </div>
      <p className="pt-6 text-center font-sans text-[12px] font-medium leading-[1.5] text-ink3">
        {t(C.terms)}
      </p>
      </div>
      </div>
    </div>
  );
}

/** Desktop-only brand panel beside the form. */
function BrandPanel() {
  const t = useT();
  return (
    <aside className="relative hidden flex-col overflow-hidden bg-brand-panel p-12 text-white lg:flex xl:p-16">
      <Link href="/" className="flex items-baseline gap-[6px] no-underline hover:no-underline">
        <span className="font-display text-[30px] font-extrabold leading-none tracking-[-0.04em] text-white">KAZI</span>
        <span className="mb-[4px] h-[7px] w-[7px] rounded-full bg-accent" />
      </Link>

      <div className="my-auto max-w-md py-12">
        <h2 className="font-display text-[46px] font-extrabold leading-[1.05] tracking-[-0.04em]">
          {t(["Find someone.", "Pata mtu."] as const)}
          <br />
          {t(["Get it done.", "Kazi ikamilike."] as const)}
        </h2>
        <p className="mt-5 font-sans text-[16.5px] font-medium leading-[1.6] text-white/80">{t(C.welcomeBody)}</p>
        <ul className="mt-10 grid gap-4">
          {(
            [
              ["Workers checked by real people", "Wafanyakazi wanakaguliwa na watu"],
              ["A fair price before you book", "Bei ya haki kabla ya kuajiri"],
              ["Pay only when the job is done", "Lipa tu kazi ikikamilika"],
            ] as const
          ).map((line) => (
            <li key={line[0]} className="flex items-center gap-3 font-sans text-[15.5px] font-semibold">
              <span className="grid h-7 w-7 flex-none place-items-center rounded-full bg-white/15">
                <Icon d={CHECK} size={14} width={2.8} />
              </span>
              {t(line)}
            </li>
          ))}
        </ul>
      </div>

      <p className="font-sans text-[13px] font-medium text-white/60">
        {t(["Help in English and Swahili · msaada@kazi.co.tz", "Msaada kwa Kiingereza na Kiswahili · msaada@kazi.co.tz"] as const)}
      </p>
    </aside>
  );
}

/** The sentence typed on the landing page, shown back so the detour makes sense. */
function SavedJob() {
  const t = useT();
  const [draft, setDraft] = useState<string | null>(null);
  useEffect(() => setDraft(peekDraft()), []);
  if (!draft) return null;
  return (
    <div className="mb-6 rounded-2xl border border-accent/40 bg-accent-soft px-4 py-3">
      <p className="font-sans text-[11px] font-extrabold uppercase tracking-[0.1em] text-accent-ink">
        {t(["Your job is saved", "Kazi yako imehifadhiwa"] as const)}
      </p>
      <p className="mt-1 line-clamp-2 font-sans text-[14px] font-semibold text-ink">&ldquo;{draft}&rdquo;</p>
      <p className="mt-1 font-sans text-[12.5px] font-medium text-ink2">
        {t(["Sign in and we'll price it straight away.", "Ingia na tutaweka bei mara moja."] as const)}
      </p>
    </div>
  );
}

function ErrorNote({ children }: { children: React.ReactNode }) {
  return (
    <p
      role="alert"
      className="mt-4 rounded-xl border border-danger bg-danger-soft p-3 font-sans text-[13px] font-semibold text-danger"
    >
      {children}
    </p>
  );
}
