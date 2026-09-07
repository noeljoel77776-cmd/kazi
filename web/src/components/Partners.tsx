"use client";

import { useT } from "@/lib/session";

/**
 * Business customers who post work on KAZI.
 *
 * Placeholder wordmarks — set as text so they stay crisp at any size and adapt
 * to dark mode. Swap each entry for a real SVG logo once the agreements are in
 * place; do not show a company here before then.
 */
const PARTNERS = [
  { name: "Mikocheni Estates", mark: "ME" },
  { name: "Serengeti Foods", mark: "SF" },
  { name: "Kilimanjaro Group", mark: "KG" },
  { name: "Bahari Logistics", mark: "BL" },
  { name: "Uhuru Properties", mark: "UP" },
  { name: "Zanzi Retail", mark: "ZR" },
];

export function Partners() {
  const t = useT();
  return (
    <section className="border-y border-line py-10">
      <p className="mb-7 text-center font-sans text-[12px] font-extrabold uppercase tracking-[0.12em] text-ink3">
        {t([
          "Businesses hiring on KAZI",
          "Biashara zinazoajiri kupitia KAZI",
        ] as const)}
      </p>
      <ul className="flex flex-wrap items-center justify-center gap-x-10 gap-y-6 sm:gap-x-14">
        {PARTNERS.map((p) => (
          <li
            key={p.name}
            className="flex items-center gap-2 opacity-50 grayscale transition-opacity hover:opacity-80"
          >
            <span
              aria-hidden="true"
              className="grid h-7 w-7 place-items-center rounded-md bg-ink font-display text-[11px] font-extrabold text-bg"
            >
              {p.mark}
            </span>
            <span className="font-display text-[17px] font-bold tracking-[-0.02em] text-ink">
              {p.name}
            </span>
          </li>
        ))}
      </ul>
    </section>
  );
}
