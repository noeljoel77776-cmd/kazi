"use client";

import { createContext, type ReactNode, useCallback, useContext, useEffect, useRef, useState } from "react";
import { api } from "./api";
import { useSession } from "./session";
import { useLiveConnected, useLiveEvent, useSynced } from "./live";
import type { Offer } from "./types";

/**
 * Requests waiting on the signed-in worker, polled once for the whole app.
 *
 * The header badge, the alert that follows a worker around the site and the
 * inbox on the work dashboard all read this one list, so a request shows up
 * everywhere at once and answering it clears it everywhere at once.
 */

interface OffersValue {
  offers: Offer[];
  refresh: () => Promise<void>;
  /** When the list was last fetched, so countdowns can tick from it locally. */
  fetchedAt: number;
}

const OffersContext = createContext<OffersValue>({
  offers: [],
  refresh: async () => {},
  fetchedAt: 0,
});

const POLL_MS = 5000;

export function OffersProvider({ children }: { children: ReactNode }) {
  const { user, isWorker } = useSession();
  const [offers, setOffers] = useState<Offer[]>([]);
  const [fetchedAt, setFetchedAt] = useState(0);
  const live = useRef(true);
  const connected = useLiveConnected();
  const liveRef = useRef(connected);
  useEffect(() => {
    liveRef.current = connected;
  }, [connected]);
  // A new request or a job changing is pushed; read the offers then.
  useLiveEvent(["notification", "job"], () => void refresh());
  useSynced(["jobs", "worker"], () => void refresh());

  const refresh = useCallback(async () => {
    if (!user || !isWorker) {
      setOffers([]);
      return;
    }
    const rows = await api.myOffers().catch(() => null);
    if (!live.current || rows === null) return;
    setOffers(rows);
    setFetchedAt(Date.now());
  }, [user, isWorker]);

  useEffect(() => {
    live.current = true;
    void refresh();
    if (!user || !isWorker) return;
    const poll = setInterval(() => {
      // A background tab does not need a request every five seconds, and
      // with the live socket up the server says when there is something new.
      if (document.visibilityState === "visible" && !liveRef.current) void refresh();
    }, POLL_MS);
    const wake = () => document.visibilityState === "visible" && void refresh();
    document.addEventListener("visibilitychange", wake);
    return () => {
      live.current = false;
      clearInterval(poll);
      document.removeEventListener("visibilitychange", wake);
    };
  }, [refresh, user, isWorker]);

  // A count in the tab title reaches a worker who is looking at another tab.
  useEffect(() => {
    const base = document.title.replace(/^\(\d+\)\s*/, "");
    document.title = offers.length ? `(${offers.length}) ${base}` : base;
  }, [offers.length]);

  return <OffersContext.Provider value={{ offers, refresh, fetchedAt }}>{children}</OffersContext.Provider>;
}

export function useOffers(): OffersValue {
  return useContext(OffersContext);
}

/** Seconds left on an offer, counted down locally from the last fetch. */
export function useSecondsLeft(offer: Offer, fetchedAt: number): number {
  const [now, setNow] = useState(() => Date.now());
  useEffect(() => {
    const tick = setInterval(() => setNow(Date.now()), 1000);
    return () => clearInterval(tick);
  }, []);
  const elapsed = fetchedAt ? Math.floor((now - fetchedAt) / 1000) : 0;
  return Math.max(0, offer.seconds_remaining - Math.max(0, elapsed));
}
