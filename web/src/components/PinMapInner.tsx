"use client";

import L from "leaflet";
import { useEffect, useMemo, useRef } from "react";
import { Circle, MapContainer, Marker, TileLayer, useMap, useMapEvents } from "react-leaflet";

/**
 * A map for marking one place by hand: tap anywhere, or drag the pin.
 *
 * The device's own fix is drawn as an accuracy circle, so someone moving the
 * pin can see where their phone thinks they are.
 */

const pin = L.divIcon({
  className: "kz-pin",
  iconSize: [40, 48],
  iconAnchor: [20, 46],
  html: `<div style="position:relative;width:40px;height:48px">
    <svg width="40" height="48" viewBox="0 0 40 48"><path d="M20 47s16-15.6 16-27A16 16 0 1 0 4 20c0 11.4 16 27 16 27z" fill="var(--brand)" stroke="var(--surface)" stroke-width="3"/><circle cx="20" cy="20" r="6" fill="var(--surface)"/></svg>
  </div>`,
});

function Clicks({ onPick }: { onPick: (lat: number, lng: number) => void }) {
  useMapEvents({ click: (e) => onPick(e.latlng.lat, e.latlng.lng) });
  return null;
}

function Follow({ at }: { at: [number, number] }) {
  const map = useMap();
  const first = useRef(true);
  useEffect(() => {
    if (first.current) {
      first.current = false;
      return;
    }
    if (!map.getBounds().pad(-0.2).contains(at)) map.panTo(at);
  }, [map, at]);
  return null;
}

export default function PinMapInner({
  pinAt,
  gps,
  accuracy,
  onPick,
}: {
  pinAt: [number, number];
  gps: [number, number];
  accuracy: number | null;
  onPick: (lat: number, lng: number) => void;
}) {
  const handlers = useMemo(
    () => ({
      dragend: (e: L.LeafletEvent) => {
        const p = (e.target as L.Marker).getLatLng();
        onPick(p.lat, p.lng);
      },
    }),
    [onPick],
  );

  return (
    <div className="kz-map-light h-full">
      <MapContainer center={pinAt} zoom={17} zoomControl scrollWheelZoom style={{ height: "100%", width: "100%" }}>
        <TileLayer url="https://tile.openstreetmap.org/{z}/{x}/{y}.png" attribution="&copy; OpenStreetMap contributors" maxZoom={19} />
        <Clicks onPick={onPick} />
        <Follow at={pinAt} />
        {accuracy !== null && (
          <Circle
            center={gps}
            radius={Math.max(accuracy, 10)}
            pathOptions={{ color: "#2563a8", weight: 1, fillColor: "#2563a8", fillOpacity: 0.08 }}
          />
        )}
        <Marker position={pinAt} icon={pin} draggable eventHandlers={handlers} />
      </MapContainer>
    </div>
  );
}
