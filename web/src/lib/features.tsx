"use client";

import { createContext, useContext, useEffect, useState, type ReactNode } from "react";
import { api } from "./api";
import { useSession } from "./session";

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
    const load = () =>
      api
        .features()
        .then((res) => {
          if (!cancelled) setFeatures(res.features);
        })
        .catch(() => {
          /* leave everything as it was */
        });
    void load();
    // Read again now and then and on coming back to the tab, so switching
    // the website off reaches people who already have it open — they are
    // signed out within seconds, not whenever they next reload.
    const timer = window.setInterval(() => {
      if (document.visibilityState === "visible") void load();
    }, 20_000);
    const wake = () => document.visibilityState === "visible" && void load();
    document.addEventListener("visibilitychange", wake);
    // A request the API refused because the web is closed: believe it now
    // rather than at the next read.
    const closed = () => setFeatures((f) => ({ ...f, "web.enabled": false }));
    window.addEventListener("kazi:web-closed", closed);
    return () => {
      cancelled = true;
      window.clearInterval(timer);
      document.removeEventListener("visibilitychange", wake);
      window.removeEventListener("kazi:web-closed", closed);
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

/**
 * True while the website is switched off for this visitor: everyone but
 * staff. The home page then shows no way in — no sign-in, no browsing, no
 * posting — and the rest of the site is unreachable.
 */
export function useWebClosed(): boolean {
  const webOn = useFeature("web.enabled");
  const { isAgent, isAdmin } = useSession();
  return !webOn && !(isAgent || isAdmin);
}
