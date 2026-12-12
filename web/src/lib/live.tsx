"use client";

import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { api, BASE, tokens } from "./api";
import { useSession } from "./session";

/**
 * Live updates: one WebSocket per tab. The server sends a short signal when
 * something this person can see has changed — `{type: "bids", data: {job_id}}`
 * — and the components showing it re-read through the normal API. Polling
 * carries on underneath, slowed right down while the socket is up.
 */
export type LiveEvent = { type: string; data: Record<string, unknown> };

type LiveValue = {
  connected: boolean;
  subscribe: (handler: (e: LiveEvent) => void) => () => void;
};

const LiveContext = createContext<LiveValue>({ connected: false, subscribe: () => () => {} });

export function LiveProvider({ children }: { children: ReactNode }) {
  const { user } = useSession();
  const [connected, setConnected] = useState(false);
  const handlers = useRef(new Set<(e: LiveEvent) => void>());
  // Staff too: the safety desk must hear an SOS the moment it is raised.
  const wanted = !!user;

  useEffect(() => {
    if (!wanted) return;
    let socket: WebSocket | null = null;
    let retry: number | undefined;
    let ping: number | undefined;
    let attempt = 0;
    let hellos = 0;
    let stopped = false;

    const connect = async () => {
      // Make sure the access token is fresh: the socket cannot refresh it.
      await api.unreadNotifications().catch(() => {});
      const token = tokens.access;
      if (stopped || !token) return;
      const ws = new WebSocket(`${BASE.replace(/^http/, "ws")}/live`);
      socket = ws;
      // The token goes in the first message, never the URL, which ends up in logs.
      ws.onopen = () => ws.send(JSON.stringify({ token }));
      ws.onmessage = (m) => {
        if (m.data === "pong") return;
        let event: LiveEvent;
        try {
          event = JSON.parse(String(m.data));
        } catch {
          return;
        }
        if (event.type === "hello") {
          attempt = 0;
          setConnected(true);
          // Back after a dropped connection: changes made meanwhile — on a
          // phone too — were not heard live, so everything re-reads.
          if (hellos++ > 0) handlers.current.forEach((h) => h({ type: "sync", data: { area: "all" } }));
          return;
        }
        handlers.current.forEach((h) => h(event));
      };
      ws.onclose = () => {
        setConnected(false);
        window.clearInterval(ping);
        if (stopped) return;
        // 1, 2, 4 … 30 seconds; polling covers the gap.
        const wait = Math.min(30, 2 ** attempt) * 1000;
        attempt = Math.min(attempt + 1, 5);
        retry = window.setTimeout(() => void connect(), wait);
      };
      ping = window.setInterval(() => ws.readyState === WebSocket.OPEN && ws.send("ping"), 25000);
    };

    void connect();
    return () => {
      stopped = true;
      window.clearTimeout(retry);
      window.clearInterval(ping);
      socket?.close();
      setConnected(false);
    };
  }, [wanted, user?.id]);

  const subscribe = useCallback((h: (e: LiveEvent) => void) => {
    handlers.current.add(h);
    return () => {
      handlers.current.delete(h);
    };
  }, []);
  const value = useMemo<LiveValue>(() => ({ connected, subscribe }), [connected, subscribe]);
  return <LiveContext.Provider value={value}>{children}</LiveContext.Provider>;
}

/** Whether the live socket is up (so polling can slow down). */
export function useLiveConnected() {
  return useContext(LiveContext).connected;
}

/**
 * Runs `handler` for live events of the given types. The latest handler is
 * always the one called, so it may close over fresh state.
 */
/**
 * Re-read when this person changed one of these areas on another device (or
 * this one): "profile", "billing", "payment_methods", "addresses",
 * "notifications", "worker" or "jobs". A reconnect counts as every area.
 */
export function useSynced(areas: string[], reload: (e: LiveEvent) => void) {
  const key = areas.join(",");
  useLiveEvent(["sync"], (e) => {
    const area = String(e.data?.area ?? "all");
    if (area === "all" || key.split(",").includes(area)) reload(e);
  });
}

export function useLiveEvent(types: string[], handler: (e: LiveEvent) => void) {
  const { subscribe } = useContext(LiveContext);
  const latest = useRef(handler);
  useEffect(() => {
    latest.current = handler;
  });
  const key = types.join(",");
  useEffect(() => {
    const wanted = new Set(key.split(","));
    return subscribe((e) => {
      if (wanted.has(e.type)) latest.current(e);
    });
  }, [key, subscribe]);
}
