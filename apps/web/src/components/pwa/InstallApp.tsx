"use client";

import { useState, useSyncExternalStore } from "react";
import { Check, Copy, Download, EllipsisVertical, ExternalLink, Share, SquarePlus, X } from "lucide-react";
import { isAndroid, openInChromeHref, promptInstall, useInstallKind, type InstallKind } from "@/lib/install";
import { Button, Card, cx } from "@/components/ui";

/** Kinds with something to offer: a dialog, or steps to follow. */
const OFFERED: InstallKind[] = ["prompt", "ios", "in-app", "android", "mac-safari"];

const BUTTON_LABEL: Partial<Record<InstallKind, string>> = {
  prompt: "Install app",
  ios: "Add to Home Screen",
  "in-app": "Open in your browser",
  android: "How to install",
  "mac-safari": "Add to Dock",
};

const PITCH = "It opens full screen from your home screen, like any app, and can tell you when your songs are ready.";

/** What the install button does here: the browser's own dialog, or showing the steps. */
function useInstall() {
  const kind = useInstallKind();
  const [showSteps, setShowSteps] = useState(false);
  const [declined, setDeclined] = useState(false);
  const act = async () => {
    if (kind === "prompt") {
      setDeclined(!(await promptInstall()));
      return;
    }
    setShowSteps((v) => !v);
  };
  return { kind, offered: OFFERED.includes(kind), showSteps, declined, act };
}

function Step({ n, children }: { n: number; children: React.ReactNode }) {
  return (
    <li className="flex gap-3">
      <span className="grid size-6 shrink-0 place-items-center rounded-full bg-fg/[0.07] text-[13px] font-semibold tabular-nums">{n}</span>
      <span className="min-w-0 pt-0.5">{children}</span>
    </li>
  );
}

const Key = ({ children }: { children: React.ReactNode }) => <span className="font-semibold text-fg">{children}</span>;
const inlineIcon = "mx-0.5 inline size-[1.1em] -translate-y-px align-middle";

function CopyLink() {
  const [copied, setCopied] = useState(false);
  return (
    <Button
      variant="secondary"
      size="sm"
      onClick={async () => {
        try {
          await navigator.clipboard.writeText(window.location.href);
          setCopied(true);
        } catch {
          window.prompt("Copy this link:", window.location.href);
        }
      }}
    >
      {copied ? <Check className="size-4" aria-hidden /> : <Copy className="size-4" aria-hidden />}
      {copied ? "Link copied" : "Copy link"}
    </Button>
  );
}

/** How to install on browsers without a dialog for it. */
export function InstallSteps({ kind, className }: { kind: InstallKind; className?: string }) {
  if (kind === "ios")
    return (
      <div className={cx("text-[15px] text-muted", className)}>
        <ol className="space-y-2.5">
          <Step n={1}>
            Tap <Key>Share</Key> <Share className={inlineIcon} aria-label="(the square with an arrow)" /> in Safari&apos;s toolbar (in Chrome, it&apos;s at the top right).
          </Step>
          <Step n={2}>
            Scroll down and tap <Key>Add to Home Screen</Key> <SquarePlus className={inlineIcon} aria-hidden />.
          </Step>
          <Step n={3}>
            Tap <Key>Add</Key>, then open SongMate from your Home Screen.
          </Step>
        </ol>
        <p className="mt-3 text-[13px]">No &quot;Add to Home Screen&quot;? Open this page in Safari first. Notifications need iOS 16.4 or newer.</p>
      </div>
    );
  if (kind === "in-app") {
    const chrome = openInChromeHref();
    return (
      <div className={cx("text-[15px] text-muted", className)}>
        <p>
          You&apos;re inside another app (like WhatsApp or Instagram), which can&apos;t install apps. Tap <Key>⋯</Key> or <Key>⋮</Key> and choose{" "}
          <Key>{isAndroid() ? "Open in Chrome" : "Open in Safari"}</Key> (or <Key>Open in browser</Key>), then install from there.
        </p>
        <div className="mt-3 flex flex-wrap gap-2">
          {chrome && (
            <a href={chrome} className="inline-flex h-9 items-center gap-1.5 rounded-[10px] bg-accent px-3.5 text-sm font-semibold text-accent-ink">
              <ExternalLink className="size-4" aria-hidden /> Open in Chrome
            </a>
          )}
          <CopyLink />
        </div>
      </div>
    );
  }
  if (kind === "android")
    return (
      <p className={cx("text-[15px] text-muted", className)}>
        Open your browser&apos;s menu <EllipsisVertical className={inlineIcon} aria-label="(three dots)" /> and tap <Key>Install app</Key> or <Key>Add to Home screen</Key>.
      </p>
    );
  if (kind === "mac-safari")
    return (
      <p className={cx("text-[15px] text-muted", className)}>
        In the menu bar, choose <Key>File</Key> → <Key>Add to Dock</Key>.
      </p>
    );
  return null;
}

/** "Get the app" card for the landing page. Hidden where there is nothing to offer (or it is installed). */
export function InstallCard({ className }: { className?: string }) {
  const { kind, offered, showSteps, declined, act } = useInstall();
  if (!offered) return null;
  return (
    <Card className={cx("p-4 sm:p-5", className)}>
      <div className="flex items-center gap-4">
        {/* eslint-disable-next-line @next/next/no-img-element -- a fixed 48 px icon from /public */}
        <img src="/icons/icon-192.png" alt="" width={48} height={48} className="size-12 shrink-0 rounded-[12px]" />
        <div className="min-w-0 flex-1">
          <p className="text-[15px] font-semibold">Save SongMate as an app</p>
          <p className="text-[13px] text-muted">{PITCH}</p>
        </div>
      </div>
      <Button className="mt-4 w-full sm:w-auto" onClick={act} aria-expanded={kind === "prompt" ? undefined : showSteps}>
        <Download className="size-4" aria-hidden /> {BUTTON_LABEL[kind]}
      </Button>
      {declined && <p className="mt-2 text-[13px] text-muted">No problem. You can install it any time from here or from your browser&apos;s menu.</p>}
      {showSteps && <InstallSteps kind={kind} className="mt-4" />}
    </Card>
  );
}

/** A row for Settings. Says so when the app is already installed. */
export function InstallRow() {
  const { kind, offered, showSteps, declined, act } = useInstall();
  if (kind === "installed")
    return (
      <div className="flex min-h-14 items-center gap-3.5 px-4 py-3">
        <Check className="size-5 shrink-0 text-success" aria-hidden />
        <span className="text-[15px] font-medium">You&apos;re using the installed app</span>
      </div>
    );
  if (!offered)
    return (
      <div className="px-4 py-3 text-[15px] text-muted">
        Open SongMate in Chrome, Edge or Safari on your phone to install it as an app.
      </div>
    );
  return (
    <div className="px-4 py-3">
      <div className="flex min-h-8 items-center gap-3.5">
        <Download className="size-5 shrink-0 text-muted" strokeWidth={1.75} aria-hidden />
        <span className="min-w-0 flex-1 text-[15px] font-medium">Save SongMate as an app</span>
        <Button size="sm" onClick={act} aria-expanded={kind === "prompt" ? undefined : showSteps}>
          {BUTTON_LABEL[kind]}
        </Button>
      </div>
      {declined && <p className="mt-2 text-[13px] text-muted">You can install it any time from here or from your browser&apos;s menu.</p>}
      {showSteps && <InstallSteps kind={kind} className="mt-3 mb-1" />}
    </div>
  );
}

// ---------- one-time banner ----------

const BANNER_KEY = "songmate:install-banner";
const bannerListeners = new Set<() => void>();

function bannerDismissed(): boolean {
  try {
    return window.localStorage.getItem(BANNER_KEY) === "dismissed";
  } catch {
    return false;
  }
}
function dismissBanner() {
  try {
    window.localStorage.setItem(BANNER_KEY, "dismissed");
  } catch {
    // Private mode: it comes back next visit, which is fine.
  }
  for (const l of bannerListeners) l();
}
function subscribeBanner(l: () => void) {
  bannerListeners.add(l);
  return () => bannerListeners.delete(l);
}

/**
 * Offers installing once, at the top of the app, on phones and tablets (desktop people find it in
 * Settings and on the landing page). Gone for good once closed or installed.
 */
export function InstallBanner() {
  const { kind, offered, showSteps, act } = useInstall();
  const dismissed = useSyncExternalStore(subscribeBanner, bannerDismissed, () => true);
  const touch = useSyncExternalStore(
    () => () => {},
    () => window.matchMedia("(pointer: coarse)").matches,
    () => false,
  );
  if (dismissed || !offered || !touch) return null;
  return (
    <Card className="animate-fade-up mb-6 p-4" role="region" aria-label="Install the app">
      <div className="flex items-start gap-3.5">
        {/* eslint-disable-next-line @next/next/no-img-element -- a fixed 40 px icon from /public */}
        <img src="/icons/icon-192.png" alt="" width={40} height={40} className="size-10 shrink-0 rounded-[10px]" />
        <div className="min-w-0 flex-1">
          <p className="text-[15px] font-semibold">Save SongMate as an app</p>
          <p className="text-[13px] text-muted">Open it from your home screen and get told when songs are ready.</p>
        </div>
        <button type="button" onClick={dismissBanner} className="-m-2 grid size-10 shrink-0 place-items-center rounded-full text-muted hover:text-fg" aria-label="Not now">
          <X className="size-5" aria-hidden />
        </button>
      </div>
      <Button
        size="sm"
        className="mt-3"
        aria-expanded={kind === "prompt" ? undefined : showSteps}
        onClick={async () => {
          await act();
          // After Chrome's dialog (either answer) the banner has done its job; the steps stay until closed.
          if (kind === "prompt") dismissBanner();
        }}
      >
        <Download className="size-4" aria-hidden /> {BUTTON_LABEL[kind]}
      </Button>
      {showSteps && <InstallSteps kind={kind} className="mt-4" />}
    </Card>
  );
}
