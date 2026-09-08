"use client";

import { useRouter } from "next/navigation";
import { useState } from "react";
import { Icon, ARROW_LEFT, CHECK, ENVELOPE } from "@/components/Icon";
import { PrimaryButton, StepBar } from "@/components/ui";
import { api, ApiError } from "@/lib/api";
import { useFeature } from "@/lib/features";
import { useSession, useT } from "@/lib/session";
import { C } from "@/lib/copy";

export default function SignInPage() {
  const router = useRouter();
  const { signIn } = useSession();
  const t = useT();

  const passwordSignInOn = useFeature("auth.password");
  const [step, setStep] = useState<"phone" | "code" | "staff">("phone");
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
      router.replace("/");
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
      router.replace("/");
    } catch (err) {
      setError(
        err instanceof ApiError ? err.message : "Could not sign you in",
      );
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="mx-auto flex min-h-screen w-full max-w-md flex-col px-6 py-10">
      <div className="mb-8 flex items-baseline gap-2">
        <span className="font-display text-4xl font-extrabold leading-none tracking-[-0.04em] text-brand">
          KAZI
        </span>
        <span className="mb-[5px] h-2 w-2 rounded-full bg-accent" />
      </div>

      {step === "phone" ? (
        <>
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
          <div className="flex min-h-[58px] items-center gap-[10px] rounded-[14px] border-[1.5px] border-line bg-surface px-[14px] shadow-[var(--shadow)] focus-within:border-brand">
            <span className="font-sans text-base font-bold text-ink2">+255</span>
            <div className="h-[26px] w-px bg-line" />
            <input
              id="phone"
              value={phone}
              onChange={(e) => setPhone(e.target.value)}
              inputMode="numeric"
              autoComplete="tel-national"
              placeholder="712 345 678"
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
            className="min-h-[52px] w-full rounded-[14px] border-[1.5px] border-line bg-surface px-4 font-sans text-[15px] font-medium text-ink shadow-[var(--shadow)] outline-none focus:border-brand"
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
            className="mt-6 font-sans text-[13px] font-bold text-ink3 underline underline-offset-4 hover:text-ink2"
          >
            {t(["Staff sign in", "Kuingia kwa wafanyakazi"] as const)}
          </button>
          )}
        </>
      ) : step === "staff" ? (
        <>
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
            className="min-h-[58px] w-full rounded-[14px] border-[1.5px] border-line bg-surface px-[14px] font-sans text-base font-semibold text-ink shadow-[var(--shadow)] outline-none focus:border-brand"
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
            className="min-h-[58px] w-full rounded-[14px] border-[1.5px] border-line bg-surface px-[14px] font-sans text-base font-semibold text-ink shadow-[var(--shadow)] outline-none focus:border-brand"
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
            className="w-full rounded-2xl border-[1.5px] border-line bg-surface py-4 text-center font-sans text-[32px] font-extrabold tracking-[0.4em] text-ink shadow-[var(--shadow)] outline-none focus:border-brand"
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

      <p className="mt-auto pt-8 text-center font-sans text-[11.5px] font-medium leading-[1.5] text-ink3">
        {t(C.terms)}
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
