"use client";

import Link from "next/link";
import { useWebClosed } from "@/lib/features";
import { useT } from "@/lib/session";
import type { TP } from "@/lib/i18n";

const COLUMNS: { title: TP; links: { label: TP; href: string }[] }[] = [
  {
    title: ["Customers", "Wateja"],
    links: [
      { label: ["Post a job", "Tuma kazi"], href: "/jobs/new" },
      { label: ["Browse workers", "Angalia wafanyakazi"], href: "/workers" },
      { label: ["Your jobs", "Kazi zako"], href: "/jobs" },
      { label: ["How pricing works", "Bei hupangwaje"], href: "/#faq" },
    ],
  },
  {
    title: ["Workers", "Wafanyakazi"],
    links: [
      { label: ["Work on KAZI", "Fanya kazi KAZI"], href: "/signin" },
      { label: ["Get verified", "Thibitishwa"], href: "/signin" },
      { label: ["Set your prices", "Weka bei zako"], href: "/signin" },
      { label: ["Getting paid", "Kulipwa"], href: "/#faq" },
    ],
  },
  {
    title: ["Services", "Huduma"],
    links: [
      { label: ["Gardening", "Bustani"], href: "/workers?service=gardening" },
      { label: ["Cleaning", "Usafi"], href: "/workers?service=cleaning" },
      { label: ["Plumbing", "Mabomba"], href: "/workers?service=plumbing" },
      { label: ["Electrical", "Umeme"], href: "/workers?service=electrical" },
    ],
  },
  {
    title: ["Company", "Kampuni"],
    links: [
      { label: ["About KAZI", "Kuhusu KAZI"], href: "/" },
      { label: ["Trust and safety", "Usalama"], href: "/#faq" },
      { label: ["Help centre", "Kituo cha msaada"], href: "/#faq" },
      { label: ["Contact us", "Wasiliana nasi"], href: "mailto:msaada@kazi.co.tz" },
    ],
  },
];

export function Footer() {
  const t = useT();
  // With the website switched off, only the company links stay: nothing that
  // leads to signing in, browsing or posting.
  const closed = useWebClosed();
  const columns = closed ? COLUMNS.filter((c) => c.title[0] === "Company") : COLUMNS;
  const year = new Date().getFullYear();

  return (
    <footer className="bg-[#0f1a17] text-white">
      <div className="mx-auto w-full max-w-[1200px] px-5 pt-16 sm:px-8">
        <div className="grid gap-12 md:grid-cols-[1.4fr_repeat(4,1fr)]">
          <div>
            <div className="flex items-baseline gap-[5px]">
              <span className="font-display text-[26px] font-extrabold leading-none tracking-[-0.04em] text-white">KAZI</span>
              <span className="mb-[3px] h-[6px] w-[6px] rounded-full bg-accent" />
            </div>
            <p className="mt-4 max-w-xs font-sans text-[14px] font-medium leading-[1.65] text-white/60">
              {t([
                "Verified workers for household and manual jobs across Dar es Salaam. Fair prices, protected payment.",
                "Wafanyakazi waliothibitishwa kwa kazi za nyumbani kote Dar es Salaam. Bei ya haki, malipo salama.",
              ] as const)}
            </p>
            <div className="mt-6 flex flex-col gap-2">
              <a href="mailto:msaada@kazi.co.tz" className="font-sans text-[14px] font-semibold text-white no-underline hover:text-white hover:underline">
                msaada@kazi.co.tz
              </a>
              <a href="tel:+255222100000" className="font-sans text-[14px] font-semibold text-white no-underline hover:text-white hover:underline">
                +255 22 210 0000
              </a>
            </div>
          </div>

          {columns.map((col) => (
            <nav key={col.title[0]}>
              <h3 className="mb-4 font-sans text-[14px] font-bold text-white">{t(col.title)}</h3>
              <ul className="flex flex-col gap-[10px]">
                {col.links.map((link) => (
                  <li key={link.label[0]}>
                    <Link
                      href={link.href}
                      className="font-sans text-[14px] font-medium text-white/60 no-underline transition-colors hover:text-white hover:no-underline"
                    >
                      {t(link.label)}
                    </Link>
                  </li>
                ))}
              </ul>
            </nav>
          ))}
        </div>

        <div className="mt-14 flex flex-col justify-between gap-3 border-t border-white/10 py-7 sm:flex-row">
          <p className="font-sans text-[13px] font-medium text-white/50">
            © {year} {t(["KAZI. All rights reserved.", "KAZI. Haki zote zimehifadhiwa."] as const)}
          </p>
          <div className="flex gap-6">
            <Link href="/" className="font-sans text-[13px] font-medium text-white/50 no-underline hover:text-white">
              {t(["Privacy policy", "Sera ya faragha"] as const)}
            </Link>
            <Link href="/" className="font-sans text-[13px] font-medium text-white/50 no-underline hover:text-white">
              {t(["Terms and conditions", "Masharti"] as const)}
            </Link>
          </div>
        </div>
      </div>
    </footer>
  );
}
