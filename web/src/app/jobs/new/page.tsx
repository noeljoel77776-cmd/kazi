"use client";

import { useRouter, useSearchParams } from "next/navigation";
import { Suspense, useCallback, useEffect, useState } from "react";
import {
  CALENDAR,
  CHECK,
  CHEVRON_RIGHT,
  Icon,
  PIN,
  Sparkle,
} from "@/components/Icon";
import { MediaPicker } from "@/components/MediaPicker";
import { Card, EmptyState, PrimaryButton, Radio, Select } from "@/components/ui";
import { takeDraft } from "@/lib/draft";
import { api, ApiError } from "@/lib/api";
import { C } from "@/lib/copy";
import { tsh } from "@/lib/domain";
import { serviceName } from "@/lib/labels";
import { useCustomerLocation, useResolvedPlace } from "@/lib/location";
import { useSession, useT } from "@/lib/session";
import type { Address, AssistResult, Media, Service, ServiceTask } from "@/lib/types";

const EXAMPLES = [
  {
    label: ["Cut the grass", "Kata nyasi"] as const,
    text: "I need someone to cut the grass around my house.",
  },
  {
    label: ["Fix a leaking tap", "Rekebisha bomba"] as const,
    text: "Bomba la jikoni linavuja maji, nahitaji fundi leo.",
  },
  {
    label: ["Move furniture", "Hamisha samani"] as const,
    text: "Move a fridge, a sofa and six boxes from Mikocheni to Kinondoni.",
  },
];

export default function NewJobPage() {
  return (
    <Suspense fallback={<div className="kz-shimmer h-64 rounded-2xl" />}>
      <NewJobForm />
    </Suspense>
  );
}

function NewJobForm() {
  const router = useRouter();
  const params = useSearchParams();
  const { lang, user, isAgent, isAdmin } = useSession();
  const t = useT();

  const [step, setStep] = useState<"pick" | "describe" | "review">("pick");
  const [text, setText] = useState("");
  const [assist, setAssist] = useState<AssistResult | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const [services, setServices] = useState<Service[]>([]);
  const [addresses, setAddresses] = useState<Address[]>([]);
  const { coords, ready: locationReady, source } = useCustomerLocation();
  const place = useResolvedPlace(coords, locationReady);
  const [serviceSlug, setServiceSlug] = useState(params.get("service") ?? "");
  const [addressId, setAddressId] = useState<string | null>(null);
  /** Off by default: the pin from the phone is the normal way to post. */
  const [pickSaved, setPickSaved] = useState(false);
  const [mode, setMode] = useState<"instant" | "bid">(
    params.get("worker") ? "instant" : "bid",
  );
  const [budgetMin, setBudgetMin] = useState(15000);
  const [budgetMax, setBudgetMax] = useState(25000);
  const [task, setTask] = useState("");
  const [duration, setDuration] = useState("2 hours");
  const [photos, setPhotos] = useState<Media[]>([]);

  useEffect(() => {
    void (async () => {
      const [svc, addr] = await Promise.all([
        api.services(),
        api.addresses().catch(() => []),
      ]);
      setServices(svc);
      setAddresses(addr);
      if (!serviceSlug && svc[0]) setServiceSlug(svc[0].slug);
    })();
    // Runs once; the service preselection comes from the query string.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // A sentence typed on the landing page before signing in: open on the
  // describe step with it filled in, and run Assist as soon as the catalogue
  // is loaded so the category can be matched.
  const [autoAnalyse, setAutoAnalyse] = useState(false);
  useEffect(() => {
    const draft = takeDraft();
    if (draft) {
      setText(draft);
      setStep("describe");
      setAutoAnalyse(true);
    }
  }, []);

  const analyse = useCallback(async () => {
    if (!text.trim()) {
      setError(t(C.describeFirst));
      return;
    }
    setBusy(true);
    setError(null);
    try {
      const result = await api.assist(text);
      setAssist(result);
      setTask(result.task);
      setDuration(result.duration);
      setBudgetMin(result.price_min);
      setBudgetMax(result.price_max);
      const match = services.find(
        (s) => s.name_en.toLowerCase() === result.category.toLowerCase(),
      );
      if (match) setServiceSlug(match.slug);
      setStep("review");
    } catch {
      setError(t(C.assistUnavailableBody));
    } finally {
      setBusy(false);
    }
  }, [text, services, t]);

  useEffect(() => {
    if (autoAnalyse && services.length > 0 && text) {
      setAutoAnalyse(false);
      void analyse();
    }
  }, [autoAnalyse, services, text, analyse]);

  async function post() {
    setBusy(true);
    setError(null);
    try {
      const job = await api.createJob({
        description: text,
        service_slug: serviceSlug,
        task,
        estimated_duration: duration,
        budget_min: budgetMin,
        budget_max: budgetMax,
        // A dropped pin is the default; a saved address only when chosen.
        ...(pickSaved && addressId
          ? { address_id: addressId }
          : { lat: coords.lat, lng: coords.lng, address_label: place?.label }),
        mode,
        scheduled_for: new Date(Date.now() + 3 * 3600_000).toISOString(),
        photos: photos.map((p) => p.id),
        assist,
      });
      // Came from picking someone on the map: hand them the job directly
      // instead of dropping the customer back into bidding.
      const preselected = params.get("worker");
      if (preselected) {
        await api.assign(job.id, preselected).catch(() => {
          // Worker became unavailable between choosing and posting — the job
          // stays open and the customer picks again.
        });
      }
      router.replace(`/jobs/${job.id}`);
    } catch (err) {
      setError(err instanceof ApiError ? err.message : "Could not post the job");
      setBusy(false);
    }
  }

  const service = services.find((s) => s.slug === serviceSlug) ?? null;

  /** Choosing a listed task fills in everything the review step needs. */
  function chooseTask(svc: Service, chosen: ServiceTask) {
    setServiceSlug(svc.slug);
    setTask(lang === "sw" ? chosen.name_sw : chosen.name_en);
    setDuration(chosen.typical_duration);
    setBudgetMin(chosen.price_min);
    setBudgetMax(chosen.price_max);
    setText(
      lang === "sw"
        ? `${chosen.name_sw} — ${svc.name_sw}.`
        : `${chosen.name_en} — ${svc.name_en}.`,
    );
    setAssist(null);
    setStep("review");
  }

  if (user && !isAgent && !isAdmin && user.identity_status !== "approved") {
    return (
      <div className="mx-auto max-w-xl py-6">
        <EmptyState
          icon="M12 7.5V12l3 2M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0z"
          title={t(["You can post jobs once you're verified", "Utaweza kutuma kazi ukithibitishwa"] as const)}
          body={t([
            "Our team is reviewing your registration. We'll notify you the moment you're approved.",
            "Timu yetu inakagua usajili wako. Tutakujulisha mara utakapoidhinishwa.",
          ] as const)}
        />
      </div>
    );
  }

  if (step === "pick") {
    return (
      <div className="mx-auto flex max-w-xl flex-col gap-4">
        <h1 className="font-display text-[28px] font-bold leading-[1.1] tracking-[-0.03em] sm:text-[34px]">
          {t(["What do you need done?", "Unahitaji kufanywa nini?"] as const)}
        </h1>
        <p className="font-sans text-[14.5px] font-medium leading-[1.6] text-ink2">
          {t([
            "Pick the job from the list, or describe it in your own words.",
            "Chagua kazi kutoka orodha, au ieleze kwa maneno yako.",
          ] as const)}
        </p>

        {/*
          Categories as pills, not a `<select>`. A native select draws the OS
          chevron and the OS popup — the one control on the screen the design
          never reaches — and it hid fourteen other categories behind a tap.
          Services already appear as pills on Home and Workers, so this is also
          the shape people have already learned.
        */}
        <div>
          <span className="mb-[10px] block font-sans text-[13px] font-bold text-ink">
            {t(C.category)}
          </span>
          <div className="flex flex-wrap gap-2">
            {services.map((s) => {
              const on = s.slug === serviceSlug;
              return (
                <button
                  key={s.slug}
                  onClick={() => setServiceSlug(s.slug)}
                  aria-pressed={on}
                  className={`flex min-h-[42px] items-center gap-2 rounded-full border px-[15px] font-sans text-[13.5px] font-bold transition-colors ${
                    on
                      ? "border-brand bg-brand text-brand-ink"
                      : "border-line bg-surface text-ink2 hover:border-ink3 hover:text-ink"
                  }`}
                >
                  <Icon
                    d={s.icon_path}
                    size={15}
                    width={2.2}
                    className="flex-none"
                  />
                  {serviceName(s, lang)}
                </button>
              );
            })}
          </div>
        </div>

        {service && service.tasks.length > 0 && (
          <div>
            <span className="mb-[10px] block font-sans text-[13px] font-bold text-ink">
              {t(["Choose a task", "Chagua kazi"] as const)}
            </span>
            <ul className="flex flex-col gap-2">
              {service.tasks.map((task) => (
                <li key={task.id}>
                  <button
                    onClick={() => chooseTask(service, task)}
                    className="kz-lift flex w-full items-center gap-3 rounded-2xl border border-line bg-surface px-5 py-4 text-left shadow-[var(--shadowSm)]"
                  >
                    <span className="min-w-0 flex-1">
                      <span className="block font-sans text-[15px] font-bold text-ink">
                        {lang === "sw" ? task.name_sw : task.name_en}
                      </span>
                      <span className="mt-[3px] block font-sans text-[12.5px] font-semibold text-ink2">
                        {task.typical_duration}
                      </span>
                    </span>
                    {/*
                      The price is what the choice turns on, so it gets its own
                      column and real weight. It used to trail the duration in
                      the dimmest colour on the screen.
                    */}
                    <span className="flex-none font-sans text-[14px] font-extrabold text-ink">
                      {tsh(task.price_min)}–
                      {task.price_max.toLocaleString("en-US")}
                    </span>
                    <Icon
                      d={CHEVRON_RIGHT}
                      size={17}
                      width={2.6}
                      className="flex-none text-ink3"
                    />
                  </button>
                </li>
              ))}
            </ul>
          </div>
        )}

        {/* Solid, not dashed: a dashed border reads as a placeholder or a drop
            target, and this is a real action. */}
        <button
          onClick={() => setStep("describe")}
          className="flex min-h-[54px] w-full items-center justify-center gap-2 rounded-2xl border-[1.5px] border-dashed border-line bg-surface/60 font-sans text-[14.5px] font-bold text-ink transition-colors hover:border-brand hover:bg-brand-soft hover:text-brand"
        >
          <Sparkle size={16} />
          {t([
            "Not listed — describe it instead",
            "Haipo — ieleze mwenyewe",
          ] as const)}
        </button>
      </div>
    );
  }

  if (step === "describe") {
    return (
      <div className="mx-auto flex max-w-xl flex-col gap-4">
        <div className="inline-flex w-fit items-center gap-[6px] rounded-full bg-brand-soft px-[11px] py-[6px] font-sans text-[10.5px] font-extrabold uppercase tracking-[0.07em] text-brand">
          <Sparkle size={11} />
          {t(C.kaziAssist)}
        </div>
        <h1 className="font-display text-[28px] font-bold leading-[1.1] tracking-[-0.03em] sm:text-[34px]">
          {t(C.createTitle)}
        </h1>
        <p className="font-sans text-[14.5px] font-medium leading-[1.6] text-ink2">
          {t(C.createBody)}
        </p>

        <textarea
          value={text}
          onChange={(e) => setText(e.target.value)}
          rows={5}
          placeholder={t(C.createPlaceholder)}
          className="w-full resize-none rounded-2xl border-[1.5px] border-line bg-surface p-4 font-sans text-[15px] font-medium leading-[1.6] text-ink shadow-[var(--shadow)] outline-none transition-[border-color,box-shadow] focus:border-brand focus:shadow-[var(--ring)]"
        />

        <div className="kz-scroll flex gap-2 overflow-x-auto pb-1">
          {EXAMPLES.map((e) => (
            <button
              key={e.label[0]}
              onClick={() => setText(e.text)}
              className="flex-none whitespace-nowrap rounded-full border border-line bg-surface2 px-[13px] py-[9px] font-sans text-[12.5px] font-semibold text-ink2"
            >
              {t(e.label)}
            </button>
          ))}
        </div>

        {error && <ErrorNote>{error}</ErrorNote>}

        <button
          onClick={analyse}
          disabled={busy}
          className={`flex min-h-[56px] w-full items-center justify-center gap-[9px] rounded-2xl font-sans text-base font-bold text-brand-ink shadow-[var(--shadow)] ${
            busy ? "bg-brand-deep" : "bg-brand"
          }`}
        >
          {busy ? (
            <>
              <span className="kz-spin h-[17px] w-[17px] rounded-full border-[2.5px] border-white/35 border-t-white" />
              {t(C.analysing)}
            </>
          ) : (
            <>
              <Sparkle size={18} />
              {t(C.analyse)}
            </>
          )}
        </button>
        <p className="text-center font-sans text-xs font-medium text-ink3">
          {t(C.changeLater)}
        </p>
      </div>
    );
  }

  return (
    <div className="mx-auto flex max-w-xl flex-col gap-4">
      <button
        onClick={() => setStep(assist ? "describe" : "pick")}
        className="w-fit font-sans text-sm font-bold text-ink2"
      >
        ← {t(C.back)}
      </button>
      <h1 className="font-display text-[28px] font-bold leading-[1.1] tracking-[-0.03em] sm:text-[34px]">
        {t(C.reviewTitle)}
      </h1>

      {assist && (
        <Card className="overflow-hidden">
          <div className="flex items-center gap-2 bg-brand-soft px-4 py-3 text-brand">
            <Sparkle size={14} />
            <span className="font-sans text-[11px] font-extrabold uppercase tracking-[0.07em]">
              {t(C.assistReadThisAs)}
            </span>
            {assist.source === "heuristic" && (
              <span className="ml-auto font-sans text-[10px] font-bold uppercase text-ink3">
                {t(["offline estimate", "makadirio ya nje ya mtandao"] as const)}
              </span>
            )}
          </div>
          {assist.notes.length > 0 && (
            <ul className="border-b border-line bg-accent-soft px-4 py-3">
              {assist.notes.map((n, i) => (
                <li
                  key={i}
                  className="font-sans text-[13px] font-medium leading-[1.5] text-accent-ink"
                >
                  · {n}
                </li>
              ))}
            </ul>
          )}
        </Card>
      )}

      <Field label={t(C.task)}>
        <input
          value={task}
          onChange={(e) => setTask(e.target.value)}
          className={inputClass}
        />
      </Field>

      <Field label={t(C.category)}>
        <Select value={serviceSlug} onChange={setServiceSlug}>
          {services.map((s) => (
            <option key={s.slug} value={s.slug}>
              {serviceName(s, lang)}
            </option>
          ))}
        </Select>
      </Field>

      <Field label={t(C.duration)}>
        <input
          value={duration}
          onChange={(e) => setDuration(e.target.value)}
          className={inputClass}
        />
      </Field>

      {/*
        On the review step rather than beside the description, because the two
        ways into this screen — picking a listed task, or describing one — only
        meet here. Asked on the describe step, half the customers would never
        be offered it.
      */}
      <div>
        <span className="mb-2 block font-sans text-[13px] font-bold text-ink">
          {t(C.addPhotos)}
        </span>
        <MediaPicker
          kind="job_photo"
          value={photos}
          onChange={setPhotos}
          label={t(["Photo", "Picha"] as const)}
          hint={t(C.photosHint)}
        />
      </div>

      <div className="grid grid-cols-2 gap-3">
        <Field label={t(["Budget from", "Bajeti kuanzia"] as const)}>
          <input
            type="number"
            value={budgetMin}
            onChange={(e) => setBudgetMin(Number(e.target.value))}
            className={inputClass}
          />
        </Field>
        <Field label={t(["Budget to", "Bajeti hadi"] as const)}>
          <input
            type="number"
            value={budgetMax}
            onChange={(e) => setBudgetMax(Number(e.target.value))}
            className={inputClass}
          />
        </Field>
      </div>

      <div>
        <span className="mb-2 block font-sans text-[13px] font-bold text-ink">
          {t(C.location)}
        </span>

        {!pickSaved ? (
          <div className="rounded-2xl border border-line bg-surface p-4">
            <div className="flex items-start gap-3">
              <span className="mt-[2px] grid h-9 w-9 flex-none place-items-center rounded-full bg-brand-soft text-brand">
                <Icon d={PIN} size={18} width={2.2} />
              </span>
              <div className="min-w-0 flex-1">
                {!locationReady || !place ? (
                  <>
                    <p className="font-sans text-[14.5px] font-bold text-ink">
                      {t(["Finding your location…", "Tunatafuta eneo lako…"] as const)}
                    </p>
                    <div className="kz-shimmer mt-2 h-3 w-40 rounded-full" />
                  </>
                ) : (
                  <>
                    <p className="font-sans text-[14.5px] font-bold text-ink">
                      {place.label}
                    </p>
                    <p className="mt-[2px] font-sans text-[12.5px] font-medium text-ink2">
                      {source === "device"
                        ? t(["From your phone's location", "Kutoka eneo la simu yako"] as const)
                        : source === "saved"
                          ? t(["From a saved address", "Kutoka anwani iliyohifadhiwa"] as const)
                          : t(["Approximate — Dar es Salaam", "Takribani — Dar es Salaam"] as const)}
                      {" · "}
                      {place.lat.toFixed(4)}, {place.lng.toFixed(4)}
                    </p>
                  </>
                )}
              </div>
            </div>

            {addresses.length > 0 && (
              <button
                onClick={() => {
                  setPickSaved(true);
                  setAddressId(
                    (addresses.find((a) => a.is_default) ?? addresses[0]).id,
                  );
                }}
                className="mt-3 font-sans text-[13px] font-bold text-brand underline underline-offset-4"
              >
                {t(["Use a saved address instead", "Tumia anwani iliyohifadhiwa"] as const)}
              </button>
            )}
          </div>
        ) : (
          <>
            <Select value={addressId ?? ""} onChange={setAddressId}>
              {addresses.map((a) => (
                <option key={a.id} value={a.id}>
                  {a.label} — {a.line1}
                </option>
              ))}
            </Select>
            <button
              onClick={() => setPickSaved(false)}
              className="mt-3 font-sans text-[13px] font-bold text-brand underline underline-offset-4"
            >
              {t(["Use my current location", "Tumia eneo langu la sasa"] as const)}
            </button>
          </>
        )}
      </div>
      <div className="h-2" />

      <h3 className="mt-2 font-display text-[15px] font-bold">{t(C.howHire)}</h3>
      <div className="flex flex-col gap-[10px]">
        <ModeButton
          active={mode === "instant"}
          onClick={() => setMode("instant")}
          title={t(C.instantJob)}
          body={t(C.instantJobBody)}
        />
        <ModeButton
          active={mode === "bid"}
          onClick={() => setMode("bid")}
          title={t(C.takeBids)}
          body={t(C.takeBidsBody)}
        />
      </div>

      {error && <ErrorNote>{error}</ErrorNote>}

      <PrimaryButton
        onClick={post}
        disabled={
          busy ||
          !serviceSlug ||
          (pickSaved ? !addressId : !locationReady)
        }
        icon={<Icon d={CHECK} size={19} width={2.4} />}
      >
        {t(C.postTheJob)}
      </PrimaryButton>
    </div>
  );
}

const inputClass =
  "min-h-[52px] w-full rounded-[14px] border-[1.5px] border-line bg-surface px-4 font-sans text-[15px] font-medium text-ink shadow-[var(--shadow)] outline-none transition-[border-color,box-shadow] focus:border-brand focus:shadow-[var(--ring)]";

function Field({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <label className="block">
      <span className="mb-2 block font-sans text-[13px] font-bold text-ink">{label}</span>
      {children}
    </label>
  );
}

function ModeButton({
  active,
  onClick,
  title,
  body,
}: {
  active: boolean;
  onClick: () => void;
  title: string;
  body: string;
}) {
  return (
    <button
      onClick={onClick}
      className={`flex w-full items-center justify-between gap-3 rounded-2xl border-[1.5px] bg-surface p-[15px] text-left shadow-[var(--shadow)] ${
        active ? "border-brand text-brand" : "border-line text-ink"
      }`}
    >
      <span>
        <span className="block font-sans text-[14.5px] font-bold">{title}</span>
        <span className="mt-[2px] block font-sans text-[12.5px] font-medium opacity-75">
          {body}
        </span>
      </span>
      <Radio on={active} />
    </button>
  );
}

function ErrorNote({ children }: { children: React.ReactNode }) {
  return (
    <p
      role="alert"
      className="rounded-xl border border-danger bg-danger-soft p-3 font-sans text-[13px] font-semibold text-danger"
    >
      {children}
    </p>
  );
}
