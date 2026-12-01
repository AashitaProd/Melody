import type { Metadata, Viewport } from "next";
import { Instrument_Sans, JetBrains_Mono, Schibsted_Grotesk } from "next/font/google";
import { themeScript } from "@/lib/theme";
import "./globals.css";

const body = Instrument_Sans({ variable: "--font-body", subsets: ["latin"] });
const head = Schibsted_Grotesk({ variable: "--font-head", subsets: ["latin"] });
const code = JetBrains_Mono({ variable: "--font-code", subsets: ["latin"] });

export const metadata: Metadata = {
  title: {
    default: "SongMate · Turn your thoughts into a song",
    template: "%s · SongMate",
  },
  description:
    "Turn your thoughts into an AI song, sing it as a duet with an AI partner, and get coached by an AI that knows your voice.",
  applicationName: "SongMate",
  keywords: ["AI song", "duet", "karaoke", "vocal coach", "pitch", "singing"],
};

// Keep in sync with --sm-bg in globals.css and applyTheme() in ThemeToggle.tsx.
export const viewport: Viewport = {
  themeColor: "#F4F1EA",
  colorScheme: "light dark",
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html
      lang="en"
      data-theme="light"
      suppressHydrationWarning
      className={`${body.variable} ${head.variable} ${code.variable} h-full antialiased`}
    >
      <head>
        {/* Applies a saved dark/light choice before first paint; light is the default. */}
        <script dangerouslySetInnerHTML={{ __html: themeScript }} />
      </head>
      <body className="min-h-full bg-bg text-fg">{children}</body>
    </html>
  );
}
