export type Lang = "en" | "sw";

/** A translated string: [English, Swahili]. */
export type TP = readonly [en: string, sw: string];

export const tp = (en: string, sw: string): TP => [en, sw] as const;

export function t(lang: Lang, pair: TP): string {
  return lang === "sw" ? pair[1] : pair[0];
}

/** Curried form, convenient inside a component that already has `lang`. */
export function translator(lang: Lang) {
  return (pair: TP) => t(lang, pair);
}
