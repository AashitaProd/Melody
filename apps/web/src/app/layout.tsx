import type { Metadata, Viewport } from "next";
import { Inter } from "next/font/google";
import { themeScript } from "@/lib/theme";
import "./globals.css";

const body = Inter({ variable: "--font-body", subsets: ["latin"] });

export const metadata: Metadata = {
  title: {
    default: "Melody · Sing any song, or make your own",
    template: "%s · Melody",
  },
  description:
    "Search any song and sing along while your pitch is tracked, or turn a thought into a song sung in your own voice.",
  applicationName: "Melody by Aashita",
  keywords: ["AI song", "duet", "karaoke", "vocal coach", "pitch", "singing"],
};

// Keep in sync with --sm-bg in globals.css and applyTheme() in ThemeToggle.tsx.
export const viewport: Viewport = {
  themeColor: "#FFFFFF",
  colorScheme: "light dark",
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html
      lang="en"
      data-theme="light"
      suppressHydrationWarning
      className={`${body.variable} h-full antialiased`}
    >
      <head>
        {/* Applies a saved dark/light choice before first paint; light is the default. */}
        <script dangerouslySetInnerHTML={{ __html: themeScript }} />
      </head>
      <body className="min-h-full bg-bg text-fg">{children}</body>
    </html>
  );
}
