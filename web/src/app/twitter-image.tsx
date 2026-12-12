import { ImageResponse } from "next/og";

export const alt = "KAZI — Find someone. Get it done. On-demand labour for Dar es Salaam.";
export const size = { width: 1200, height: 630 };
export const contentType = "image/png";

export default function TwitterImage() {
  return new ImageResponse(
    (
      <div style={{ width: "100%", height: "100%", display: "flex", flexDirection: "column", background: "#f6f5f2" }}>
        <div style={{ display: "flex", flex: 1, flexDirection: "column", padding: "64px 72px", position: "relative" }}>
          {/* worker dots, as on the live map */}
          {[
            [880, 150],
            [1010, 250],
            [930, 360],
            [1080, 420],
            [820, 300],
          ].map(([x, y], i) => (
            <div
              key={i}
              style={{
                position: "absolute",
                left: x,
                top: y,
                width: 18,
                height: 18,
                borderRadius: 999,
                background: "#0c6b5c",
                boxShadow: "0 0 0 6px #ffffff, 0 0 0 16px rgba(12,107,92,.14)",
              }}
            />
          ))}

          <div style={{ display: "flex", alignItems: "flex-end", gap: 8 }}>
            <span style={{ fontSize: 40, fontWeight: 800, color: "#0c6b5c", letterSpacing: -2 }}>KAZI</span>
            <span style={{ width: 10, height: 10, borderRadius: 99, background: "#f2b12a", marginBottom: 10 }} />
          </div>

          <div style={{ display: "flex", flexDirection: "column", marginTop: "auto" }}>
            <span style={{ fontSize: 22, color: "#5a6b66", letterSpacing: 4, textTransform: "uppercase" }}>
              Dar es Salaam · on-demand labour
            </span>
            <span style={{ fontSize: 96, fontWeight: 800, color: "#10201c", letterSpacing: -5, lineHeight: 1, marginTop: 18 }}>
              Find someone.
            </span>
            <span style={{ fontSize: 96, fontWeight: 800, color: "#0c6b5c", letterSpacing: -5, lineHeight: 1 }}>
              Get it done.
            </span>
          </div>
        </div>
        <div style={{ height: 14, background: "#0c6b5c", display: "flex" }} />
      </div>
    ),
    size,
  );
}
