/**
 * A job description typed before signing in.
 *
 * The landing page asks for the job first and the phone number second, so the
 * sentence has to survive the trip through sign-in. Session storage is enough:
 * it is a convenience, and losing it only means typing the sentence again.
 */
const KEY = "kazi.draft";

export function saveDraft(text: string) {
  try {
    window.sessionStorage.setItem(KEY, text.slice(0, 2000));
  } catch {
    /* storage blocked; the user retypes */
  }
}

/** Returns the draft once, then forgets it. */
export function takeDraft(): string | null {
  try {
    const text = window.sessionStorage.getItem(KEY);
    window.sessionStorage.removeItem(KEY);
    return text && text.trim() ? text : null;
  } catch {
    return null;
  }
}

/** Only same-site paths, so `?next=` cannot bounce someone to another origin. */
export function safeNext(raw: string | null): string {
  if (!raw || !raw.startsWith("/") || raw.startsWith("//") || raw.startsWith("/\\")) return "/";
  return raw;
}

/** Reads the draft without consuming it — for showing it back on sign-in. */
export function peekDraft(): string | null {
  try {
    return window.sessionStorage.getItem(KEY);
  } catch {
    return null;
  }
}
