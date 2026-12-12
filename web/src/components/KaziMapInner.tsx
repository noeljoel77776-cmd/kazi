"use client";

import L from "leaflet";
import { useEffect, useMemo } from "react";
import {
  Circle,
  MapContainer,
  Marker,
  Polyline,
  TileLayer,
  useMap,
} from "react-leaflet";

export interface MapPoint {
  id: string;
  lat: number;
  lng: number;
  label?: string;
  initial?: string;
  focused?: boolean;
}

export type Theme = "light" | "dark";

function palette(theme: Theme) {
  return theme === "dark"
    ? { brand: "#2FA98F", surface: "#10201C", ink: "#F2F6F4", line: "#22403A" }
    : { brand: "#0C6B5C", surface: "#FFFFFF", ink: "#10201C", line: "#E2E0DA" };
}

function divIcon(html: string, w: number, h: number) {
  return L.divIcon({ html, className: "kz-pin", iconSize: [w, h], iconAnchor: [w / 2, h / 2] });
}

function homeIcon(theme: Theme) {
  const p = palette(theme);
  return divIcon(
    `<div style="width:34px;height:34px;border-radius:50%;background:${p.brand};border:3px solid ${p.surface};box-shadow:0 4px 12px rgba(0,0,0,.35);display:grid;place-items:center">
      <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><path d="M3 10.5 12 3l9 7.5"/><path d="M5 9.5V21h14V9.5"/></svg>
    </div>`,
    34,
    34,
  );
}

function chipIcon(theme: Theme, initial: string, label: string, focused: boolean) {
  const p = palette(theme);
  const bg = focused ? p.brand : p.surface;
  const border = focused ? p.brand : p.line;
  const avatarBg = focused ? "rgba(255,255,255,.22)" : theme === "dark" ? "#172E28" : "#E3F0EC";
  const avatarFg = focused ? "#fff" : p.brand;
  const textFg = focused ? "#fff" : p.ink;
  return divIcon(
    `<div style="display:flex;align-items:center;gap:6px;padding:4px 9px 4px 4px;border-radius:999px;background:${bg};box-shadow:0 3px 10px rgba(0,0,0,.28);border:1px solid ${border};white-space:nowrap">
      <div style="width:22px;height:22px;border-radius:50%;background:${avatarBg};color:${avatarFg};font:700 10px/22px Manrope,system-ui;text-align:center">${initial}</div>
      <span style="font:700 11px Manrope,system-ui;color:${textFg}">${label}</span>
    </div>`,
    112,
    30,
  );
}

function vehicleIcon(theme: Theme) {
  const p = palette(theme);
  return divIcon(
    `<div style="width:38px;height:38px;border-radius:12px;background:${p.brand};border:3px solid ${p.surface};box-shadow:0 6px 16px rgba(0,0,0,.4);display:grid;place-items:center">
      <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M3 15h18M5 15l1.5-5h11L19 15M6 19v-2M18 19v-2"/></svg>
    </div>`,
    38,
    38,
  );
}

/** Keeps the viewport sensible as data and container size change. */
function ViewController({
  center,
  fit,
}: {
  center: [number, number];
  fit: [number, number][] | null;
}) {
  const map = useMap();

  useEffect(() => {
    if (fit && fit.length > 1) {
      map.fitBounds(L.latLngBounds(fit).pad(0.35), { animate: false });
    } else {
      map.setView(center, 14, { animate: false });
    }
    const t = setTimeout(() => map.invalidateSize(), 60);
    return () => clearTimeout(t);
  }, [map, center, fit]);

  useEffect(() => {
    if (typeof ResizeObserver === "undefined") return;
    const ro = new ResizeObserver(() => map.invalidateSize());
    ro.observe(map.getContainer());
    return () => ro.disconnect();
  }, [map]);

  return null;
}

export default function KaziMapInner({
  theme = "light",
  home,
  points = [],
  route = null,
  radiusMeters = null,
  onPick,
  height,
  fitPoints = false,
  hideHome = false,
}: {
  theme?: Theme;
  home: { lat: number; lng: number };
  points?: MapPoint[];
  route?: [number, number][] | null;
  radiusMeters?: number | null;
  onPick?: (id: string) => void;
  height: number;
  /** Frame every point rather than centring on `home`. */
  fitPoints?: boolean;
  /** No house marker: for maps of other people, not "you". */
  hideHome?: boolean;
}) {
  const p = palette(theme);
  // Stable between renders with the same data, so the view is not reset
  // (and the person's panning undone) on every re-render.
  const center = useMemo<[number, number]>(() => [home.lat, home.lng], [home.lat, home.lng]);
  const pointsKey = points.map((q) => `${q.lat},${q.lng}`).join("|");
  const fit = useMemo<[number, number][] | null>(
    () => route ?? (fitPoints && points.length > 1 ? points.map((q) => [q.lat, q.lng] as [number, number]) : null),
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [route, fitPoints, pointsKey],
  );

  return (
    <div className={theme === "dark" ? "kz-map-dark" : "kz-map-light"} style={{ height }}>
      <MapContainer
        center={center}
        zoom={14}
        zoomControl={false}
        scrollWheelZoom={false}
        doubleClickZoom
        style={{ height: "100%", width: "100%" }}
      >
        <TileLayer
          url="https://tile.openstreetmap.org/{z}/{x}/{y}.png"
          attribution="&copy; OpenStreetMap contributors"
          maxZoom={19}
        />
        <ViewController center={center} fit={fit} />

        {!hideHome && <Marker position={center} icon={homeIcon(theme)} interactive={false} />}

        {radiusMeters !== null && (
          <Circle
            center={center}
            radius={radiusMeters}
            pathOptions={{
              color: p.brand,
              weight: 1,
              dashArray: "4 5",
              fillColor: p.brand,
              fillOpacity: 0.05,
            }}
          />
        )}

        {points.map((pt) => (
          <Marker
            key={pt.id}
            position={[pt.lat, pt.lng]}
            zIndexOffset={pt.focused ? 500 : 0}
            icon={chipIcon(theme, pt.initial ?? "?", pt.label ?? "", !!pt.focused)}
            eventHandlers={{ click: () => onPick?.(pt.id) }}
          />
        ))}

        {route && route.length > 1 && (
          <>
            <Polyline
              positions={route}
              pathOptions={{ color: p.surface, weight: 9, opacity: 0.35 }}
            />
            <Polyline
              positions={route}
              pathOptions={{ color: p.brand, weight: 5, opacity: 0.9, lineCap: "round" }}
            />
            <Marker position={route[0]} icon={vehicleIcon(theme)} interactive={false} />
          </>
        )}
      </MapContainer>
    </div>
  );
}
