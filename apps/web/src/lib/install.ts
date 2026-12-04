/**
 * Installing the site as an app. Chrome and Edge (Android, desktop) offer it through the
 * `beforeinstallprompt` event; iPhone and iPad only through Share → Add to Home Screen; in-app browsers
 * (WhatsApp, Instagram, Facebook…) not at all, so people must open the page in their browser first.
 */
import { useSyncExternalStore } from "react";
import { INSTALL_EVENT } from "./installScript";

interface BeforeInstallPromptEvent extends Event {
  prompt(): Promise<void>;
  userChoice: Promise<{ outcome: "accepted" | "dismissed" }>;
}

declare global {
  interface Window {
    __smInstall?: BeforeInstallPromptEvent | null;
    __smInstalled?: boolean;
  }
  interface Navigator {
    /** iOS Safari: true when opened from the Home Screen. */
    standalone?: boolean;
  }
}

const EVENT = INSTALL_EVENT;

/**
 * How this browser installs the app:
 * - `installed`: already running as the installed app
 * - `prompt`: Chrome/Edge's own install dialog is ready
 * - `ios`: iPhone/iPad, through Share → Add to Home Screen
 * - `in-app`: inside WhatsApp, Instagram… (open in Safari or Chrome first)
 * - `android`: Android without the dialog (Firefox, Samsung…): from the browser menu
 * - `mac-safari`: Safari on a Mac, File → Add to Dock
 * - `none`: nothing to offer (yet: desktop Chrome fires its offer a moment after loading)
 * - `unknown`: on the server and before hydration
 */
export type InstallKind = "installed" | "prompt" | "ios" | "in-app" | "android" | "mac-safari" | "none" | "unknown";

const IN_APP = /FBAN|FBAV|FB_IAB|FBIOS|Instagram|WhatsApp|Snapchat|Line\/|LinkedInApp|musical_ly|BytedanceWebview|Pinterest|GSA\//i;

export function isIos(): boolean {
  if (typeof navigator === "undefined") return false;
  // iPadOS asks for desktop sites and says it is a Mac: touch gives it away.
  return /iPhone|iPad|iPod/.test(navigator.userAgent) || (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1);
}

export const isAndroid = () => typeof navigator !== "undefined" && /Android/i.test(navigator.userAgent);

/** True inside an app that shows web pages itself (WhatsApp, Instagram, Facebook…). */
export const isInAppBrowser = () => typeof navigator !== "undefined" && IN_APP.test(navigator.userAgent);

/** Running as the installed app (from the Home Screen or the app list). */
export function isStandalone(): boolean {
  if (typeof window === "undefined") return false;
  return (
    window.__smInstalled === true ||
    navigator.standalone === true ||
    ["standalone", "fullscreen", "minimal-ui", "window-controls-overlay"].some((m) => window.matchMedia(`(display-mode: ${m})`).matches)
  );
}

function detect(): InstallKind {
  if (typeof window === "undefined") return "unknown";
  if (isStandalone()) return "installed";
  if (isInAppBrowser()) return "in-app";
  if (window.__smInstall) return "prompt";
  if (isIos()) return "ios";
  if (isAndroid()) return "android";
  const ua = navigator.userAgent;
  if (/Macintosh/.test(ua) && /Safari\//.test(ua) && !/Chrome|Chromium|CriOS|Edg|Firefox|FxiOS|OPR/.test(ua)) return "mac-safari";
  return "none";
}

function subscribe(onChange: () => void) {
  window.addEventListener(EVENT, onChange);
  const media = window.matchMedia("(display-mode: standalone)");
  media.addEventListener("change", onChange);
  return () => {
    window.removeEventListener(EVENT, onChange);
    media.removeEventListener("change", onChange);
  };
}

export function useInstallKind(): InstallKind {
  return useSyncExternalStore(subscribe, detect, () => "unknown");
}

/** Shows Chrome's install dialog. True when the person installed the app. */
export async function promptInstall(): Promise<boolean> {
  const e = window.__smInstall;
  if (!e) return false;
  await e.prompt();
  const { outcome } = await e.userChoice;
  // The offer can be used once.
  window.__smInstall = null;
  if (outcome === "accepted") window.__smInstalled = true;
  window.dispatchEvent(new Event(EVENT));
  return outcome === "accepted";
}

/**
 * Android only: a link that opens this page in Chrome from an in-app browser. Undefined elsewhere
 * (iPhone apps can't be told to open Safari).
 */
export function openInChromeHref(): string | undefined {
  if (typeof window === "undefined" || !isAndroid()) return undefined;
  const { host, pathname, search } = window.location;
  return `intent://${host}${pathname}${search}#Intent;scheme=https;package=com.android.chrome;end`;
}
