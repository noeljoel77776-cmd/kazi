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
    <section className="py-14">
      <div className="mb-10 text-center">
        <span className="inline-flex rounded-full border border-line bg-surface px-4 py-[6px] font-sans text-[12.5px] font-bold text-ink2">
          {t(["FAQ", "Maswali"] as const)}
        </span>
        <h2 className="mx-auto mt-4 max-w-2xl font-display text-[30px] font-bold leading-[1.15] tracking-[-0.03em] sm:text-[38px]">
          <mark className="bg-brand px-2 text-brand-ink">
            {t(["Got questions?", "Una maswali?"] as const)}
          </mark>{" "}
          {t(["We've got answers.", "Tuna majibu."] as const)}
        </h2>
      </div>

      <div className="mx-auto grid max-w-4xl gap-x-8 gap-y-2 md:grid-cols-2">
        {FAQS.map((item, i) => {
          const isOpen = open === i;
          return (
            <div key={item.q[0]} className="border-b border-line">
              <h3>
                <button
                  onClick={() => setOpen(isOpen ? null : i)}
                  aria-expanded={isOpen}
                  className="flex w-full items-start gap-3 py-4 text-left"
                >
                  <span className="mt-[2px] grid h-7 w-7 flex-none place-items-center rounded-lg bg-brand-soft font-sans text-[13px] font-extrabold text-brand">
                    ?
                  </span>
                  <span className="flex-1 font-sans text-[15px] font-bold text-ink">
                    {t(item.q)}
                  </span>
                  <Icon
                    d={CHEVRON_DOWN}
                    size={16}
                    width={2.4}
                    className={`mt-1 flex-none text-ink3 transition-transform ${
                      isOpen ? "rotate-180" : ""
                    }`}
                  />
                </button>
              </h3>
              {isOpen && (
                <p className="pb-5 pl-10 pr-6 font-sans text-[13.5px] font-medium leading-[1.65] text-ink2">
                  {t(item.a)}
                </p>
              )}
            </div>
          );
        })}
      </div>

      <p className="mt-10 text-center font-sans text-[13.5px] font-medium text-ink2">
        {t(["Still stuck?", "Bado una swali?"] as const)}{" "}
        <a href="mailto:msaada@kazi.co.tz" className="font-bold underline underline-offset-4">
          {t(["Talk to us.", "Wasiliana nasi."] as const)}
        </a>
      </p>
    </section>
  );
}
