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

  // Restore preferences before the first paint of interactive content.
  useEffect(() => {
    setLangState(readStored<Lang>(LANG_KEY, "en"));
    setTheme(readStored<Theme>(THEME_KEY, "light"));
  }, []);

  useEffect(() => {
    document.documentElement.setAttribute("data-theme", theme);
    try {
      window.localStorage.setItem(THEME_KEY, theme);
    } catch {
      /* private browsing */
    }
  }, [theme]);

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
      toggleTheme: () => setTheme((t) => (t === "dark" ? "light" : "dark")),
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
