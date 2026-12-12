"use client";

import { useEffect, useRef, useState } from "react";

/**
 * "Directions" with a choice of map — Google Maps, Apple Maps, Waze or
 * OpenStreetMap — so whoever is responding opens the place in the map they
 * use, on a laptop or a phone.
 */
export function DirectionsMenu({
  lat,
  lng,
  label = "Directions",
  tone = "primary",
}: {
  lat: number;
  lng: number;
  label?: string;
  tone?: "primary" | "danger" | "quiet";
}) {
  const [open, setOpen] = useState(false);
  // Fixed to the viewport, so a card or list that clips its contents cannot
  // cut the menu off.
  const [pos, setPos] = useState<{ top: number; left: number } | null>(null);
  const box = useRef<HTMLDivElement>(null);
  const trigger = useRef<HTMLButtonElement>(null);

  useEffect(() => {
    if (!open) return;
    const close = (e: MouseEvent | KeyboardEvent) => {
      if (e instanceof KeyboardEvent ? e.key === "Escape" : !box.current?.contains(e.target as Node)) setOpen(false);
    };
    const away = () => setOpen(false);
    document.addEventListener("mousedown", close);
    document.addEventListener("keydown", close);
    window.addEventListener("scroll", away, true);
    return () => {
      document.removeEventListener("mousedown", close);
      document.removeEventListener("keydown", close);
      window.removeEventListener("scroll", away, true);
    };
  }, [open]);

  const at = `${lat},${lng}`;
  const maps: [string, string][] = [
    ["Google Maps", `https://www.google.com/maps/dir/?api=1&destination=${at}`],
    ["Apple Maps", `https://maps.apple.com/?daddr=${at}`],
    ["Waze", `https://waze.com/ul?ll=${at}&navigate=yes`],
    ["OpenStreetMap", `https://www.openstreetmap.org/directions?to=${at}#map=17/${lat}/${lng}`],
  ];
  const cls =
    tone === "danger"
      ? "bg-danger text-on-danger"
      : tone === "quiet"
        ? "border border-line bg-surface text-ink hover:border-ink3"
        : "bg-brand text-brand-ink";

  return (
    <div ref={box} className="relative inline-block">
      <button
        type="button"
        ref={trigger}
        onClick={(e) => {
          e.stopPropagation();
          const r = trigger.current?.getBoundingClientRect();
          if (r) {
            const below = window.innerHeight - r.bottom > 260;
            setPos({ top: below ? r.bottom + 6 : r.top - 6 - 236, left: Math.min(r.left, window.innerWidth - 216) });
          }
          setOpen((v) => !v);
        }}
        aria-haspopup="menu"
        aria-expanded={open}
        className={`inline-flex min-h-[36px] items-center gap-1.5 rounded-full px-4 font-sans text-[13px] font-bold ${cls}`}
      >
        <svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" strokeWidth="2.2" aria-hidden>
          <path d="M3 11 21 3l-8 18-2-8-8-2z" strokeLinejoin="round" />
        </svg>
        {label}
        <svg viewBox="0 0 24 24" width="13" height="13" fill="none" stroke="currentColor" strokeWidth="2.4" aria-hidden>
          <path d="m6 9 6 6 6-6" />
        </svg>
      </button>
      {open && (
        <div
          role="menu"
          style={pos ? { position: "fixed", top: pos.top, left: pos.left } : undefined}
          className="z-[1500] w-[200px] overflow-hidden rounded-xl border border-line bg-surface py-1 shadow-[var(--shadowLg)]"
        >
          {maps.map(([name, href]) => (
            <a
              key={name}
              role="menuitem"
              href={href}
              target="_blank"
              rel="noopener noreferrer"
              onClick={(e) => {
                e.stopPropagation();
                setOpen(false);
              }}
              className="block px-4 py-2.5 font-sans text-[13.5px] font-semibold text-ink no-underline hover:bg-surface2 hover:no-underline"
            >
              {name}
            </a>
          ))}
          <button
            role="menuitem"
            onClick={(e) => {
              e.stopPropagation();
              void navigator.clipboard?.writeText(at);
              setOpen(false);
            }}
            className="block w-full border-t border-line px-4 py-2.5 text-left font-sans text-[13px] font-semibold text-ink2 hover:bg-surface2"
          >
            Copy coordinates
          </button>
        </div>
      )}
    </div>
  );
}
