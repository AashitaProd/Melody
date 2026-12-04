import type { MetadataRoute } from "next";

/**
 * Makes the site installable as an app (Android, desktop Chrome and Edge, iPhone through Add to Home
 * Screen). The icons are full-bleed, so the same files serve as maskable icons.
 */
export default function manifest(): MetadataRoute.Manifest {
  return {
    id: "/app",
    name: "SongMate",
    short_name: "SongMate",
    description: "Sing along while your pitch is tracked, or turn a thought into a song of your own.",
    start_url: "/app",
    scope: "/",
    display: "standalone",
    // Keep in sync with --sm-bg (light) in globals.css.
    background_color: "#FFFFFF",
    theme_color: "#FFFFFF",
    categories: ["music", "entertainment"],
    icons: [
      { src: "/icons/icon-192.png", sizes: "192x192", type: "image/png", purpose: "any" },
      { src: "/icons/icon-512.png", sizes: "512x512", type: "image/png", purpose: "any" },
      { src: "/icons/icon-192.png", sizes: "192x192", type: "image/png", purpose: "maskable" },
      { src: "/icons/icon-512.png", sizes: "512x512", type: "image/png", purpose: "maskable" },
    ],
    shortcuts: [
      { name: "Create a song", url: "/app/create", icons: [{ src: "/icons/icon-192.png", sizes: "192x192" }] },
      { name: "Your library", url: "/app/library", icons: [{ src: "/icons/icon-192.png", sizes: "192x192" }] },
    ],
  };
}
