"use client";

import { createContext, useContext, useEffect, useState, type ReactNode } from "react";
import { api } from "./api";

/**
 * Which pages an administrator has left open.
 *
 * Fails open in two directions. While the answer is still loading the app
 * renders normally, because a spinner over the whole product on every cold
 * start is a worse outage than the one the switch exists to cause. And if the
 * request fails the switches read as on, because a flag service that can take
 * the product down when it hiccups is not worth having.
 */
const FeaturesContext = createContext<Record<string, boolean>>({});

export function FeaturesProvider({ children }: { children: ReactNode }) {
  const [features, setFeatures] = useState<Record<string, boolean>>({});

  useEffect(() => {
    let cancelled = false;
    void api
      .features()
      .then((res) => {
        if (!cancelled) setFeatures(res.features);
      })
      .catch(() => {
        /* leave everything on */
      });
    return () => {
      cancelled = true;
    };
  }, []);

  return (
    <FeaturesContext.Provider value={features}>{children}</FeaturesContext.Provider>
  );
}

/** True unless an administrator has explicitly turned this off. */
export function useFeature(key: string): boolean {
  const features = useContext(FeaturesContext);
  return features[key] !== false;
}
