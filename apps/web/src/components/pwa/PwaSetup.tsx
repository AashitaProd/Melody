"use client";

import { useEffect } from "react";
import { useRouter } from "next/navigation";
import { registerServiceWorker } from "@/lib/push";

/** On every page: registers the service worker, and opens pages a tapped notification asks for. */
export function PwaSetup() {
  const router = useRouter();
  useEffect(() => {
    if (!("serviceWorker" in navigator)) return;
    void registerServiceWorker();
    // sw.js sends this when it can't move an open window itself.
    const onMessage = (e: MessageEvent) => {
      const data = e.data as { type?: unknown; url?: unknown } | null;
      if (data?.type !== "songmate:open" || typeof data.url !== "string") return;
      const url = new URL(data.url, window.location.origin);
      if (url.origin === window.location.origin) router.push(`${url.pathname}${url.search}${url.hash}`);
    };
    navigator.serviceWorker.addEventListener("message", onMessage);
    return () => navigator.serviceWorker.removeEventListener("message", onMessage);
  }, [router]);
  return null;
}
