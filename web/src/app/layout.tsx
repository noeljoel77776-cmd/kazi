import type { Metadata, Viewport } from "next";
import { Manrope } from "next/font/google";
import { AppChrome } from "@/components/AppChrome";
import { FeaturesProvider } from "@/lib/features";
import { SessionProvider } from "@/lib/session";
import "./globals.css";

const manrope = Manrope({
  subsets: ["latin"],
  weight: ["400", "500", "600", "700", "800"],
  variable: "--font-manrope",
  display: "swap",
});

const DESCRIPTION =
  "The on-demand labour network for Dar es Salaam. Verified cleaners, plumbers, electricians and builders — fair prices up front, money held until the job is done.";

export const metadata: Metadata = {
  metadataBase: new URL(process.env.NEXT_PUBLIC_SITE_URL ?? "http://localhost:3100"),
  title: { default: "KAZI — Find someone. Get it done.", template: "%s · KAZI" },
  description: DESCRIPTION,
  openGraph: {
    type: "website",
    siteName: "KAZI",
    title: "KAZI — Find someone. Get it done.",
    description: DESCRIPTION,
    locale: "en_TZ",
  },
  twitter: { card: "summary_large_image", title: "KAZI — Find someone. Get it done.", description: DESCRIPTION },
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
    <html lang="en" data-theme="light" suppressHydrationWarning>
      <head>
        {/* Sets the theme before the first paint, so a dark device never sees a
            white flash while the app starts: a saved choice, else the device. */}
        <script
          dangerouslySetInnerHTML={{
            __html: `try{var t=localStorage.getItem("kazi.theme");if(t!=="dark"&&t!=="light")t=matchMedia("(prefers-color-scheme: dark)").matches?"dark":"light";document.documentElement.setAttribute("data-theme",t)}catch(e){}`,
          }}
        />
      </head>
      <body className={manrope.variable}>
        <SessionProvider>
          <FeaturesProvider>
            <AppChrome>{children}</AppChrome>
          </FeaturesProvider>
        </SessionProvider>
      </body>
    </html>
  );
}
