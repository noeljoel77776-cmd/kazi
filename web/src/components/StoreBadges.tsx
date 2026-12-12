"use client";

import { useT } from "@/lib/session";

/**
 * Where to get the phone app. Set the real listings with
 * NEXT_PUBLIC_APP_STORE_URL and NEXT_PUBLIC_PLAY_STORE_URL once KAZI is
 * published; until then they open the stores themselves.
 */
const APP_STORE = process.env.NEXT_PUBLIC_APP_STORE_URL || "https://apps.apple.com/";
const PLAY_STORE = process.env.NEXT_PUBLIC_PLAY_STORE_URL || "https://play.google.com/store/apps";

const APPLE =
  "M18.71 19.5c-.83 1.24-1.71 2.45-3.05 2.47-1.34.03-1.77-.79-3.29-.79-1.53 0-2 .77-3.27.82-1.31.05-2.3-1.32-3.14-2.53C4.25 17 2.94 12.45 4.7 9.39c.87-1.52 2.43-2.48 4.12-2.51 1.28-.02 2.5.87 3.29.87.78 0 2.26-1.07 3.81-.91.65.03 2.47.26 3.64 1.98-.09.06-2.17 1.28-2.15 3.81.03 3.02 2.65 4.03 2.68 4.04-.03.07-.42 1.44-1.38 2.83M13 3.5c.73-.83 1.94-1.46 2.94-1.5.13 1.17-.34 2.35-1.04 3.19-.69.85-1.83 1.51-2.95 1.42-.15-1.15.41-2.35 1.05-3.11z";
const PLAY =
  "M3.6 1.8 13.8 12 3.6 22.2c-.4-.2-.6-.6-.6-1.1V2.9c0-.5.2-.9.6-1.1zm11.3 11.3 2.4 2.4-11 6.3 8.6-8.7zm3.6-3.5 2.6 1.5c.8.5.8 1.3 0 1.8l-2.6 1.5-2.7-2.4 2.7-2.4zM6.3 2.2l11 6.3-2.4 2.4-8.6-8.7z";

function Badge({ href, path, small, big, label }: { href: string; path: string; small: string; big: string; label: string }) {
  return (
    <a
      href={href}
      target="_blank"
      rel="noopener noreferrer"
      aria-label={label}
      className="inline-flex min-h-[54px] items-center gap-3 rounded-xl bg-[#0b0b0b] px-4 text-white no-underline ring-1 ring-white/15 transition-transform hover:-translate-y-px hover:text-white hover:no-underline"
    >
      <svg viewBox="0 0 24 24" width="24" height="24" aria-hidden fill="currentColor">
        <path d={path} />
      </svg>
      <span className="flex flex-col leading-none">
        <span className="font-sans text-[10.5px] font-semibold tracking-[0.02em] text-white/80">{small}</span>
        <span className="mt-[3px] font-sans text-[17px] font-bold tracking-[-0.01em]">{big}</span>
      </span>
    </a>
  );
}

/** "Download on the App Store" and "Get it on Google Play". */
export function StoreBadges({ className = "" }: { className?: string }) {
  const t = useT();
  return (
    <div className={`flex flex-wrap gap-3 ${className}`}>
      <Badge
        href={APP_STORE}
        path={APPLE}
        small={t(["Download on the", "Pakua kwenye"] as const)}
        big="App Store"
        label={t(["Download KAZI on the App Store", "Pakua KAZI kwenye App Store"] as const)}
      />
      <Badge
        href={PLAY_STORE}
        path={PLAY}
        small={t(["Get it on", "Ipate kwenye"] as const)}
        big="Google Play"
        label={t(["Get KAZI on Google Play", "Pata KAZI kwenye Google Play"] as const)}
      />
    </div>
  );
}
