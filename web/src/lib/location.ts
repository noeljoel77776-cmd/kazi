"use client";

import { useEffect, useState } from "react";
import { api } from "./api";
import type { Place } from "./types";

export interface Coords {
  lat: number;
  lng: number;
}

/** Central Dar es Salaam — the last resort so ranking still has an anchor. */
export const DAR_CENTRE: Coords = { lat: -6.7719, lng: 39.2652 };

/**
 * Where to rank workers from.
 *
 * Prefers the customer's default saved address, falls back to the browser's
 * position, and finally to the city centre. Without this every card loses its
 * distance, which is the fact customers actually decide on.
 */
export function useCustomerLocation(): {
  coords: Coords;
  ready: boolean;
  /** How the position was obtained, so the UI can say so honestly. */
  source: "device" | "saved" | "fallback";
} {
  const [coords, setCoords] = useState<Coords>(DAR_CENTRE);
  const [ready, setReady] = useState(false);
  const [source, setSource] = useState<"device" | "saved" | "fallback">("fallback");

  useEffect(() => {
    let cancelled = false;

    const finish = (next: Coords, how: "device" | "saved" | "fallback") => {
      if (cancelled) return;
      setCoords(next);
      setSource(how);
      setReady(true);
    };

    void (async () => {
      // The device's own position comes first — the product answers "who is
      // near me right now" — with a saved address as the fallback.
      if (typeof navigator !== "undefined" && navigator.geolocation) {
        const fromDevice = await new Promise<Coords | null>((resolve) => {
          navigator.geolocation.getCurrentPosition(
            (p) => resolve({ lat: p.coords.latitude, lng: p.coords.longitude }),
            () => resolve(null),
            { timeout: 6000, maximumAge: 300_000 },
          );
        });
        if (fromDevice) return finish(fromDevice, "device");
      }

      const addresses = await api.addresses().catch(() => []);
      const saved = addresses.find((a) => a.is_default) ?? addresses[0];
      if (saved) return finish({ lat: saved.lat, lng: saved.lng }, "saved");

      finish(DAR_CENTRE, "fallback");
    })();

    return () => {
      cancelled = true;
    };
  }, []);

  return { coords, ready, source };
}


/**
 * Resolves the customer's position to a named place, the way a ride-hailing
 * app fills in a pickup point. Falls back to the coordinates when the geocoder
 * cannot be reached, so posting a job is never blocked.
 */
export function useResolvedPlace(coords: Coords, ready: boolean): Place | null {
  const [place, setPlace] = useState<Place | null>(null);

  useEffect(() => {
    if (!ready) return;
    let cancelled = false;
    void api
      .reverseGeocode(coords.lat, coords.lng)
      .then((p) => {
        if (!cancelled) setPlace(p);
      })
      .catch(() => {
        if (!cancelled) {
          setPlace({
            label: `${coords.lat.toFixed(4)}, ${coords.lng.toFixed(4)}`,
            ward: null,
            city: "Dar es Salaam",
            lat: coords.lat,
            lng: coords.lng,
            resolved: false,
          });
        }
      });
    return () => {
      cancelled = true;
    };
  }, [coords.lat, coords.lng, ready]);

  return place;
}
