"use client";

/** Stroked line icon. Every icon in the design is a 24×24 path on this grid. */
export function Icon({
  d,
  size = 20,
  width = 2.1,
  className,
  color = "currentColor",
}: {
  d: string;
  size?: number;
  width?: number;
  className?: string;
  color?: string;
}) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke={color}
      strokeWidth={width}
      strokeLinecap="round"
      strokeLinejoin="round"
      className={className}
      aria-hidden="true"
    >
      <path d={d} />
    </svg>
  );
}

export const ARROW_RIGHT = "M5 12h13M13 6l6 6-6 6";
export const ARROW_LEFT = "M19 12H6M11 6l-6 6 6 6";
export const CHECK = "M5 12.5 10 17.5 19.5 7";
export const CHEVRON_RIGHT = "m9 6 6 6-6 6";
export const CHEVRON_DOWN = "m6 9 6 6 6-6";
export const CLOSE = "M6 6l12 12M18 6 6 18";
export const PIN =
  "M12 21.5s7-5.6 7-11a7 7 0 1 0-14 0c0 5.4 7 11 7 11zM12 13.1a2.6 2.6 0 1 0 0-5.2 2.6 2.6 0 0 0 0 5.2z";
export const PHONE_CALL =
  "M4 5.5c0-1 .8-1.8 1.8-1.8h2c.8 0 1.5.5 1.7 1.3l.7 2.5c.2.7 0 1.4-.6 1.8l-1.3 1a11 11 0 0 0 5.4 5.4l1-1.3c.4-.6 1.1-.8 1.8-.6l2.5.7c.8.2 1.3.9 1.3 1.7v2c0 1-.8 1.8-1.8 1.8A16 16 0 0 1 4 5.5z";
export const CHAT_BUBBLE =
  "M20.5 11.5a7.5 7.5 0 0 1-11 6.6L4.5 20l1.4-4.5a7.5 7.5 0 1 1 14.6-4z";
export const BELL =
  "M6 9a6 6 0 0 1 12 0c0 4 1.5 5.5 1.5 5.5h-15S6 13 6 9zM10 18.5a2 2 0 0 0 4 0";
export const SEARCH = "M18 11a7 7 0 1 1-14 0 7 7 0 0 1 14 0zm-1.5 5.5 4 4";
export const HEART =
  "M12 20.5s-7.5-4.6-7.5-10a4.4 4.4 0 0 1 7.5-3 4.4 4.4 0 0 1 7.5 3c0 5.4-7.5 10-7.5 10z";
export const CALENDAR =
  "M3.5 5h17v15.5h-17zM8 3v4M16 3v4M3.5 10h17";
export const WARNING = "M12 3 2.5 20h19L12 3zM12 9v4.5M12 17v.4";
export const SHIELD =
  "M12 2.5 4 6v6c0 5 3.4 8.4 8 9.5 4.6-1.1 8-4.5 8-9.5V6l-8-3.5zM12 8.5v4M12 15.6v.4";
export const BOLT = "M13 2.5 4.5 13.5H11l-.8 8L19 10.5h-6.5l.5-8z";
export const BARS = "M4 20h16M6 16V9M12 16V5M18 16v-4";
export const CAMERA =
  "M3 8.5h4l1.5-2.5h7L17 8.5h4v11H3zM15.2 14a3.2 3.2 0 1 1-6.4 0 3.2 3.2 0 0 1 6.4 0z";
export const MIC = "M12 2.5a3 3 0 0 0-3 3v5a3 3 0 0 0 6 0v-5a3 3 0 0 0-3-3zM5.5 11.5a6.5 6.5 0 0 0 13 0M12 18v3.5";
export const RECEIPT = "M4 7.5h16v11H4zM4 11h16M7.5 15h3";
export const LOGOUT = "M15 4.5H19V19.5h-4M11 8l-4 4 4 4M7 12h9";
export const HOME_PIN = "M3 10.5 12 3l9 7.5M5 9.5V21h14V9.5";
export const ENVELOPE = "M4 6.5h16v11H4zm.6.5 7.4 6 7.4-6";

/** Filled star. Used for ratings throughout. */
export function Star({ size = 13, fill = "var(--accent)" }: { size?: number; fill?: string }) {
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill={fill} aria-hidden="true">
      <path d="M12 2l2.9 6.3 6.9.8-5.1 4.7 1.4 6.9L12 17.4 5.9 20.7l1.4-6.9L2.2 9.1l6.9-.8L12 2z" />
    </svg>
  );
}

/** Four-pointed sparkle. Marks anything produced by KAZI Assist. */
export function Sparkle({ size = 12 }: { size?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
      <path d="M12 2l2.2 6.2L20.5 9l-5 4.2 1.7 6.3L12 16l-5.2 3.5 1.7-6.3L3.5 9l6.3-.8L12 2z" />
    </svg>
  );
}

/** Verification rosette. Only shown for workers who cleared identity checks. */
export function VerifiedBadge({
  size = 14,
  tick = "#fff",
}: {
  size?: number;
  tick?: string;
}) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="var(--brand)"
      aria-label="Verified"
      role="img"
    >
      <path d="M12 1.8 14.3 4l3.1-.3.9 3 2.7 1.6-1.2 2.9 1.2 2.9L18.3 17l-.9 3-3.1-.3L12 22.2 9.7 19.7l-3.1.3-.9-3L3 14.5l1.2-2.9L3 8.7l2.7-1.6.9-3L9.7 4 12 1.8z" />
      <path
        d="M8.6 12.2l2.3 2.3 4.5-4.7"
        stroke={tick}
        strokeWidth="2"
        fill="none"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}

export const BRIEFCASE = "M4 7.5h16v13H4zM8 7.5V4h8v3.5M4 12h16";
export const BADGE_CHECK =
  "M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM8.5 12.2l2.3 2.3 4.7-4.9";
export const CASH = "M2.5 7h19v10h-19zM15 12a3 3 0 1 1-6 0 3 3 0 0 1 6 0z";
export const CLOCK = "M12 7.5V12l3 2M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0z";
export const SORT = "M7 4v16M7 4 4 7.5M7 4l3 3.5M17 20V4m0 16 3-3.5M17 20l-3-3.5";
export const LIST_ROWS = "M4 7h16M4 12h16M4 17h16";
export const MAP_FOLD = "M9 4.5 3.5 6.5v13L9 17.5m0-13 6 2m-6-2v13m6-11 5.5-2v13L15 19.5m0-13v13m-6-2 6 2";
export const SLIDERS =
  "M4 7h10M18 7h2M4 12h2M10 12h10M4 17h8M16 17h4M14 5v4M6 10v4M12 15v4";

export const STAR_OUTLINE =
  "M12 3.5l2.6 5.6 6.1.7-4.5 4.2 1.2 6.1L12 17.2 6.6 20.1l1.2-6.1L3.3 9.8l6.1-.7L12 3.5z";
