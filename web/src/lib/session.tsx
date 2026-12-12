"use client";

import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useState,
  type ReactNode,
} from "react";
import { api, tokens } from "./api";
import type { Lang } from "./i18n";
import type { User } from "./types";

type Theme = "light" | "dark";

interface SessionValue {
  user: User | null;
  loading: boolean;
  lang: Lang;
  theme: Theme;
  setLang: (lang: Lang) => void;
  toggleTheme: () => void;
  signIn: (pair: Parameters<typeof tokens.save>[0]) => Promise<void>;
  signOut: () => Promise<void>;
  refreshUser: () => Promise<void>;
  isWorker: boolean;
  isAgent: boolean;
  isAdmin: boolean;
}

const SessionContext = createContext<SessionValue | null>(null);

const LANG_KEY = "kazi.lang";
const THEME_KEY = "kazi.theme";

function readStored<T extends string>(key: string, fallback: T): T {
  if (typeof window === "undefined") return fallback;
  try {
    return (window.localStorage.getItem(key) as T | null) ?? fallback;
  } catch {
    return fallback;
  }
}

export function SessionProvider({ children }: { children: ReactNode }) {
  const [user, setUser] = useState<User | null>(null);
  const [loading, setLoading] = useState(true);
  const [lang, setLangState] = useState<Lang>("en");
  const [theme, setTheme] = useState<Theme>("light");

  // Until the stored theme has been read, writing would overwrite it with the
  // default — and under Strict Mode the restore effect runs a second time and
  // reads that default back, so a saved "dark" never survived a reload.
  const [restored, setRestored] = useState(false);

  // Restore preferences before the first paint of interactive content.
  useEffect(() => {
    setLangState(readStored<Lang>(LANG_KEY, "en"));
    // A theme the person chose wins; otherwise follow the device, and keep
    // following it — someone whose phone turns dark at sunset gets a dark
    // KAZI too. It used to start light whatever the device said.
    const chosen = readStored<Theme | "">(THEME_KEY, "");
    const media = window.matchMedia?.("(prefers-color-scheme: dark)");
    setTheme(chosen === "dark" || chosen === "light" ? chosen : media?.matches ? "dark" : "light");
    setRestored(true);
    if (!chosen && media) {
      const follow = (e: MediaQueryListEvent) => {
        if (!readStored<Theme | "">(THEME_KEY, "")) setTheme(e.matches ? "dark" : "light");
      };
      media.addEventListener("change", follow);
      return () => media.removeEventListener("change", follow);
    }
  }, []);

  useEffect(() => {
    if (!restored) return;
    document.documentElement.setAttribute("data-theme", theme);
  }, [theme, restored]);

  const refreshUser = useCallback(async () => {
    if (!tokens.access) {
      setUser(null);
      setLoading(false);
      return;
    }
    try {
      const me = await api.me();
      setUser(me);
      setLangState(me.locale === "sw" ? "sw" : "en");
    } catch {
      tokens.clear();
      setUser(null);
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    void refreshUser();
  }, [refreshUser]);

  const setLang = useCallback(
    (next: Lang) => {
      setLangState(next);
      try {
        window.localStorage.setItem(LANG_KEY, next);
      } catch {
        /* private browsing */
      }
      // Persist the preference so notifications and SMS use it too.
      if (tokens.access) void api.updateMe({ locale: next }).catch(() => {});
    },
    [],
  );

  const value = useMemo<SessionValue>(
    () => ({
      user,
      loading,
      lang,
      theme,
      setLang,
      // Only a deliberate choice is saved; until then the device decides.
      toggleTheme: () =>
        setTheme((t) => {
          const next = t === "dark" ? "light" : "dark";
          try {
            window.localStorage.setItem(THEME_KEY, next);
          } catch {
            /* private browsing */
          }
          return next;
        }),
      signIn: async (pair) => {
        tokens.save(pair);
        await refreshUser();
      },
      signOut: async () => {
        try {
          await api.logout();
        } catch {
          /* token may already be revoked */
        }
        tokens.clear();
        setUser(null);
      },
      refreshUser,
      isWorker: !!user?.roles.includes("worker"),
      isAgent: !!user?.roles.includes("agent"),
      isAdmin: !!user?.roles.includes("admin"),
    }),
    [user, loading, lang, theme, setLang, refreshUser],
  );

  return <SessionContext.Provider value={value}>{children}</SessionContext.Provider>;
}

export function useSession(): SessionValue {
  const ctx = useContext(SessionContext);
  if (!ctx) throw new Error("useSession must be used inside <SessionProvider>");
  return ctx;
}

export function useT() {
  const { lang } = useSession();
  return useCallback(
    (pair: readonly [string, string]) => (lang === "sw" ? pair[1] : pair[0]),
    [lang],
  );
}
