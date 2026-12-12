"use client";

import { useState } from "react";
import { CHEVRON_DOWN, Icon } from "./Icon";
import { useT } from "@/lib/session";
import type { TP } from "@/lib/i18n";

const FAQS: { q: TP; a: TP }[] = [
  {
    q: ["What is KAZI?", "KAZI ni nini?"],
    a: [
      "KAZI connects you with verified workers for household, manual and technical jobs across Dar es Salaam — gardening, cleaning, plumbing, electrical, moving and more.",
      "KAZI inakuunganisha na wafanyakazi waliothibitishwa kwa kazi za nyumbani, mikono na ufundi kote Dar es Salaam — bustani, usafi, mabomba, umeme, uhamishaji na zaidi.",
    ],
  },
  {
    q: ["How much does it cost to post a job?", "Inagharimu kiasi gani kutuma kazi?"],
    a: [
      "Posting is free. KAZI adds an 8% platform fee to the agreed price when the job is paid for — nothing before that.",
      "Kutuma ni bure. KAZI huongeza ada ya 8% kwenye bei iliyokubaliwa wakati wa malipo — hakuna gharama kabla ya hapo.",
    ],
  },
  {
    q: ["How are prices decided?", "Bei hupangwaje?"],
    a: [
      "Describe the job in your own words and KAZI Assist suggests a fair price range for Dar es Salaam. You can change it, hire instantly at a worker's listed price, or take bids and compare.",
      "Eleza kazi kwa maneno yako na Msaidizi wa KAZI atapendekeza bei inayofaa kwa Dar es Salaam. Unaweza kuibadilisha, kuajiri moja kwa moja kwa bei ya mfanyakazi, au kupokea bei na kulinganisha.",
    ],
  },
  {
    q: ["What does 'verified' mean?", "'Imethibitishwa' inamaanisha nini?"],
    a: [
      "Workers move through four levels: account, identity, skill, and trusted worker. A person on our team reviews the documents at every step — never an algorithm. Identity documents are never shown to customers.",
      "Wafanyakazi hupitia viwango vinne: akaunti, utambulisho, ujuzi, na mfanyakazi wa kuaminika. Mtu kutoka timu yetu hukagua nyaraka kila hatua — si mfumo. Nyaraka za utambulisho hazionyeshwi kwa wateja.",
    ],
  },
  {
    q: ["When is the worker paid?", "Mfanyakazi hulipwa lini?"],
    a: [
      "KAZI holds your payment until you confirm the job is done. Only then is it released, minus the platform fee.",
      "KAZI hushikilia malipo yako hadi uthibitishe kazi imekamilika. Ndipo hutolewa, ukiondoa ada ya jukwaa.",
    ],
  },
  {
    q: ["How do I pay?", "Nalipaje?"],
    a: [
      "Mobile money, bank card, bank transfer, or cash on completion. We only ever store a masked reference — never your full number.",
      "Pesa ya simu, kadi ya benki, uhamisho wa benki, au fedha taslimu. Tunahifadhi kumbukumbu iliyofichwa pekee — si namba yako kamili.",
    ],
  },
  {
    q: ["What if something goes wrong?", "Je, kukitokea tatizo?"],
    a: [
      "Open a dispute from the job and it freezes immediately. An agent reviews both sides and decides — including any refund. Nothing is automatic.",
      "Fungua mgogoro kutoka kwenye kazi na itasimama mara moja. Afisa atakagua pande zote mbili na kuamua — pamoja na marejesho. Hakuna kinachofanyika kiotomatiki.",
    ],
  },
  {
    q: ["Can I work on KAZI?", "Naweza kufanya kazi KAZI?"],
    a: [
      "Yes. Create a worker profile, pick your skills, set your prices and submit your documents for verification. You keep 92% of every job you complete.",
      "Ndiyo. Tengeneza wasifu wa mfanyakazi, chagua ujuzi wako, weka bei zako na uwasilishe nyaraka kwa uthibitisho. Unabaki na 92% ya kila kazi unayokamilisha.",
    ],
  },
];

export function Faq() {
  const t = useT();
  const [open, setOpen] = useState<number | null>(0);

  return (
    <section id="faq" className="scroll-mt-24 py-20 sm:py-28">
      <div className="grid gap-12 lg:grid-cols-[minmax(0,5fr)_minmax(0,7fr)] lg:gap-16">
        <div className="lg:sticky lg:top-28 lg:self-start">
          <span className="kz-eyebrow">{t(["FAQ", "Maswali"] as const)}</span>
          <h2 className="mt-4 font-display text-[34px] font-bold leading-[1.08] tracking-[-0.035em] sm:text-[44px]">
            {t(["Questions, answered.", "Maswali, yamejibiwa."] as const)}
          </h2>
          <p className="mt-4 max-w-sm font-sans text-[15.5px] font-medium leading-[1.65] text-ink2">
            {t([
              "Everything you need to know about hiring and working on KAZI. Can't find it here?",
              "Kila unachohitaji kujua kuhusu kuajiri na kufanya kazi KAZI. Hukupata jibu?",
            ] as const)}
          </p>
          <a
            href="mailto:msaada@kazi.co.tz"
            className="kz-btn kz-btn-secondary mt-6"
          >
            {t(["Talk to our team", "Ongea na timu yetu"] as const)}
          </a>
        </div>

        <div className="flex flex-col gap-3">
          {FAQS.map((item, i) => {
            const isOpen = open === i;
            return (
              <div
                key={item.q[0]}
                className={`rounded-2xl border bg-surface transition-[border-color,box-shadow] duration-200 ${
                  isOpen ? "border-brand/40 shadow-[var(--shadow)]" : "border-line hover:border-ink3/40"
                }`}
              >
                <h3>
                  <button
                    onClick={() => setOpen(isOpen ? null : i)}
                    aria-expanded={isOpen}
                    className="flex w-full items-center gap-4 px-5 py-[18px] text-left sm:px-6"
                  >
                    <span className="flex-1 font-sans text-[15.5px] font-bold text-ink">
                      {t(item.q)}
                    </span>
                    <span
                      className={`grid h-8 w-8 flex-none place-items-center rounded-full transition-colors ${
                        isOpen ? "bg-brand text-brand-ink" : "bg-surface2 text-ink2"
                      }`}
                    >
                      <Icon
                        d={CHEVRON_DOWN}
                        size={15}
                        width={2.4}
                        className={`transition-transform duration-200 ${isOpen ? "rotate-180" : ""}`}
                      />
                    </span>
                  </button>
                </h3>
                {isOpen && (
                  <p className="kz-up px-5 pb-5 pr-14 font-sans text-[14.5px] font-medium leading-[1.7] text-ink2 sm:px-6 sm:pr-16">
                    {t(item.a)}
                  </p>
                )}
              </div>
            );
          })}
        </div>
      </div>
    </section>
  );
}
