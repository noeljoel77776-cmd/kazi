import type { Metadata, Viewport } from "next";
import { Manrope, Outfit } from "next/font/google";
import { AppChrome } from "@/components/AppChrome";
import { FeaturesProvider } from "@/lib/features";
import { SessionProvider } from "@/lib/session";
import "./globals.css";

const outfit = Outfit({
  subsets: ["latin"],
  weight: ["400", "500", "600", "700", "800"],
  variable: "--font-outfit",
  display: "swap",
});

const manrope = Manrope({
  subsets: ["latin"],
  weight: ["400", "500", "600", "700", "800"],
  variable: "--font-manrope",
  display: "swap",
});

export const metadata: Metadata = {
  title: "KAZI — Find someone. Get it done.",
  description:
    "Verified workers for household and manual jobs across Dar es Salaam. Clear prices. Safe payment.",
};

export const viewport: Viewport = {
  width: "device-width",
  initialScale: 1,
  themeColor: [
    { media: "(prefers-color-scheme: light)", color: "#f6f5f2" },
    { media: "(prefers-color-scheme: dark)", color: "#0a1512" },
  ],
};

export default function RootLayout({
  children,
}: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="en" data-theme="light">
      <body className={`${outfit.variable} ${manrope.variable}`}>
        <SessionProvider>
          <FeaturesProvider>
            <AppChrome>{children}</AppChrome>
          </FeaturesProvider>
        </SessionProvider>
      </body>
    </html>
  );
}
