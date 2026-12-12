"use client";

import dynamic from "next/dynamic";
import type { MapPoint, Theme } from "./KaziMapInner";

/** Leaflet touches `window` on import, so the map only loads in the browser. */
const KaziMapInner = dynamic(() => import("./KaziMapInner"), {
  ssr: false,
  loading: () => <div className="h-full w-full bg-surface2" />,
});

export type { MapPoint };

export function KaziMap(props: {
  theme?: Theme;
  home: { lat: number; lng: number };
  points?: MapPoint[];
  route?: [number, number][] | null;
  radiusMeters?: number | null;
  onPick?: (id: string) => void;
  height: number;
  fitPoints?: boolean;
  hideHome?: boolean;
}) {
  return (
    <div style={{ height: props.height }} className="overflow-hidden bg-surface2">
      <KaziMapInner {...props} />
    </div>
  );
}
