"use client";

import L from "leaflet";
import { useEffect } from "react";
import { Circle, MapContainer, Marker, Polyline, TileLayer, useMap } from "react-leaflet";

/**
 * Maps for the landing page and the signed-in home.
 *
 * The OpenStreetMap raster the app already uses, drained of colour by
 * `.kz-map-soft` so the pins and routes carry it. Pins are drawn with the
 * theme's CSS variables, so they follow light and dark without a prop; only
 * the vector paths, which Leaflet paints with literal colours, need `theme`.
 * Display-only: no dragging or zooming to hijack a scroll.
 */

const TILES = "https://tile.openstreetmap.org/{z}/{x}/{y}.png";
const ATTRIBUTION = "&copy; OpenStreetMap contributors";

export type MapTheme = "light" | "dark";

const PATH = {
  light: { brand: "#0c6b5c", amber: "#d4900a" },
  dark: { brand: "#2fa98f", amber: "#f2b12a" },
} as const;

const STATIC = {
  zoomControl: false,
  scrollWheelZoom: false,
  dragging: false,
  doubleClickZoom: false,
  touchZoom: false,
  boxZoom: false,
  keyboard: false,
  attributionControl: false,
} as const;

function icon(html: string, size: number) {
  return L.divIcon({ html, className: "kz-pin", iconSize: [size, size], iconAnchor: [size / 2, size / 2] });
}

function Resize() {
  const map = useMap();
  useEffect(() => {
    if (typeof ResizeObserver === "undefined") return;
    const ro = new ResizeObserver(() => map.invalidateSize());
    ro.observe(map.getContainer());
    return () => ro.disconnect();
  }, [map]);
  return null;
}

function Recenter({ center, zoom }: { center: [number, number]; zoom: number }) {
  const map = useMap();
  useEffect(() => {
    map.setView(center, zoom, { animate: false });
  }, [map, center, zoom]);
  return null;
}

const FONT = "var(--font-manrope),Manrope,system-ui,sans-serif";

/* -------------------------------------------------------------------------- */

export interface LivePoint {
  id: string;
  lat: number;
  lng: number;
  label: string;
  /** Short caption drawn beside the dot. */
  tag?: string;
}

const liveDot = (label: string, tag?: string) =>
  icon(
    `<div title="${label.replace(/"/g, "")}" style="position:relative;width:20px;height:20px">
      <span class="kz-ping" style="position:absolute;inset:0;border-radius:999px;background:var(--brand);opacity:.5"></span>
      <span style="position:absolute;inset:3px;border-radius:999px;background:var(--brand);box-shadow:0 0 0 3px var(--surface),0 4px 10px rgba(0,0,0,.25)"></span>
      ${
        tag
          ? `<span style="position:absolute;left:26px;top:50%;transform:translateY(-50%);white-space:nowrap;padding:5px 10px;border-radius:999px;background:var(--surface);border:1px solid var(--line);color:var(--ink);font:700 11.5px ${FONT};box-shadow:0 6px 16px rgba(16,32,28,.14)">${tag}</span>`
          : ""
      }
    </div>`,
    20,
  );

/** Workers who are available right now, at their real positions. */
export function LiveMap({
  points,
  center,
  zoom = 15,
}: {
  points: LivePoint[];
  center: [number, number];
  zoom?: number;
}) {
  return (
    <MapContainer center={center} zoom={zoom} {...STATIC} className="kz-map-soft" style={{ height: "100%", width: "100%" }}>
      <TileLayer url={TILES} attribution={ATTRIBUTION} maxZoom={19} />
      <Resize />
      <Recenter center={center} zoom={zoom} />
      {points.map((p) => (
        <Marker key={p.id} position={[p.lat, p.lng]} icon={liveDot(p.label, p.tag)} interactive={false} />
      ))}
    </MapContainer>
  );
}

/* -------------------------------------------------------------------------- */

export interface SimWorker {
  id: string;
  initials: string;
  lat: number;
  lng: number;
  /** Offers the service being booked. */
  match: boolean;
}

export type SimState = "idle" | "candidate" | "offered" | "declined" | "accepted";

const CHIP: Record<SimState, { bg: string; fg: string; ring: string; op: number }> = {
  idle: { bg: "var(--surface2)", fg: "var(--ink3)", ring: "var(--line)", op: 0.8 },
  candidate: { bg: "var(--surface)", fg: "var(--brand)", ring: "var(--brand)", op: 1 },
  offered: { bg: "var(--accent)", fg: "#2b1d00", ring: "var(--accent)", op: 1 },
  declined: { bg: "var(--dangerSoft)", fg: "var(--danger)", ring: "var(--danger)", op: 0.9 },
  accepted: { bg: "var(--brand)", fg: "var(--brandInk)", ring: "var(--brand)", op: 1 },
};

const workerChip = (initials: string, state: SimState, note?: string) => {
  const s = CHIP[state];
  const pulse =
    state === "offered" || state === "candidate"
      ? `<span class="kz-ping" style="position:absolute;inset:0;border-radius:999px;border:2px solid ${s.ring}"></span>`
      : "";
  const tag = note
    ? `<span style="position:absolute;left:50%;top:-28px;transform:translateX(-50%);white-space:nowrap;padding:3px 9px;border-radius:999px;background:${s.bg};color:${s.fg};font:800 10.5px/1.3 ${FONT};border:1px solid ${s.ring};box-shadow:0 6px 16px rgba(16,32,28,.18)">${note}</span>`
    : "";
  return icon(
    `<div style="position:relative;width:38px;height:38px;opacity:${s.op}">
      ${pulse}
      <div style="position:absolute;inset:0;border-radius:999px;background:${s.bg};color:${s.fg};border:2px solid ${s.ring};display:grid;place-items:center;font:800 12px ${FONT};box-shadow:0 6px 16px rgba(16,32,28,.2)">${initials}</div>
      ${tag}
    </div>`,
    38,
  );
};

const homePin = icon(
  `<div style="width:42px;height:42px;border-radius:14px;background:var(--ink);display:grid;place-items:center;box-shadow:0 10px 24px rgba(16,32,28,.35)">
    <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="var(--bg)" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><path d="M3 10.5 12 3l9 7.5"/><path d="M5 9.5V21h14V9.5"/></svg>
  </div>`,
  42,
);

const vehicle = icon(
  `<div style="width:32px;height:32px;border-radius:10px;background:var(--brand);border:3px solid var(--surface);box-shadow:0 8px 20px rgba(16,32,28,.35);display:grid;place-items:center">
    <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="var(--brandInk)" stroke-width="2.8" stroke-linecap="round" stroke-linejoin="round"><path d="M5 12h13M13 6l6 6-6 6"/></svg>
  </div>`,
  32,
);

/** The simulation's map: one customer, the workers around them, and what dispatch is doing. */
export function SimMap({
  theme,
  home,
  workers,
  states,
  notes,
  radius,
  offerTo,
  route,
  progress,
}: {
  theme: MapTheme;
  home: [number, number];
  workers: SimWorker[];
  states: Record<string, SimState>;
  notes: Record<string, string | undefined>;
  radius: number | null;
  offerTo: [number, number] | null;
  route: [number, number][] | null;
  /** 0–1 along the route. */
  progress: number;
}) {
  const c = PATH[theme];

  let carAt: [number, number] | null = null;
  if (route && route.length > 1) {
    const segs = route.length - 1;
    const t = Math.min(Math.max(progress, 0), 1) * segs;
    const i = Math.min(Math.floor(t), segs - 1);
    const f = t - i;
    carAt = [
      route[i][0] + (route[i + 1][0] - route[i][0]) * f,
      route[i][1] + (route[i + 1][1] - route[i][1]) * f,
    ];
  }

  return (
    <MapContainer center={home} zoom={15} {...STATIC} className="kz-map-soft" style={{ height: "100%", width: "100%" }}>
      <TileLayer url={TILES} attribution={ATTRIBUTION} maxZoom={19} />
      <Resize />
      <Recenter center={home} zoom={15} />

      {radius !== null && (
        <Circle
          center={home}
          radius={radius}
          pathOptions={{ color: c.brand, weight: 1.5, dashArray: "4 6", fillColor: c.brand, fillOpacity: 0.07 }}
        />
      )}

      {offerTo && (
        <Polyline positions={[home, offerTo]} pathOptions={{ color: c.amber, weight: 2.5, dashArray: "2 8", lineCap: "round" }} />
      )}

      {route && carAt && (
        <>
          <Polyline positions={route} pathOptions={{ color: c.brand, weight: 10, opacity: 0.15 }} />
          <Polyline positions={route} pathOptions={{ color: c.brand, weight: 4, opacity: 0.9, lineCap: "round" }} />
          <Marker position={carAt} icon={vehicle} interactive={false} zIndexOffset={900} />
        </>
      )}

      <Marker position={home} icon={homePin} interactive={false} zIndexOffset={800} />

      {workers.map((w) =>
        route && states[w.id] === "accepted" ? null : (
          <Marker
            key={w.id + states[w.id] + (notes[w.id] ?? "")}
            position={[w.lat, w.lng]}
            icon={workerChip(w.initials, states[w.id] ?? "idle", notes[w.id])}
            interactive={false}
            zIndexOffset={states[w.id] === "offered" || states[w.id] === "accepted" ? 600 : 0}
          />
        ),
      )}
    </MapContainer>
  );
}
