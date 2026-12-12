"use client";

import dynamic from "next/dynamic";

/** Leaflet touches `window` on import, so the map only loads in the browser. */
export const PinMap = dynamic(() => import("./PinMapInner"), {
  ssr: false,
  loading: () => <div className="kz-shimmer h-full w-full" />,
});
