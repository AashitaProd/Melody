"use client";

import { useState } from "react";
import { Bell, BellRing, Loader2 } from "lucide-react";
import { api, errorMessage } from "@/lib/api";
import { disablePush, enablePush, usePushState } from "@/lib/push";
import { Button, cx } from "@/components/ui";
import { ButtonRow, Group, Row } from "@/components/voice/Group";

function Switch({ checked, disabled, onChange, label }: { checked: boolean; disabled?: boolean; onChange: (v: boolean) => void; label: string }) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={checked}
      aria-label={label}
      disabled={disabled}
      onClick={() => onChange(!checked)}
      className="relative -m-2 shrink-0 p-2 disabled:opacity-50 focus-visible:outline-2 focus-visible:outline-accent"
    >
      <span className={cx("relative block h-[26px] w-[44px] rounded-full transition-colors duration-150", checked ? "bg-accent" : "bg-line-strong")}>
        <span className={cx("absolute top-[3px] size-5 rounded-full bg-white shadow-card transition-all duration-150", checked ? "left-[21px]" : "left-[3px]")} />
      </span>
    </button>
  );
}

const WHY_NOT: Record<string, string> = {
  unsupported: "This browser can't show notifications. Try Chrome, Edge, Firefox or Safari.",
  "needs-install": "On iPhone and iPad, add SongMate to your Home Screen first (see above), open it from there, then turn this on.",
  denied: "Notifications are blocked for this site. Allow them in your browser's site settings, then come back.",
};

/** Settings: turn notifications on or off for this browser, and send a test one. */
export function NotificationsGroup() {
  const state = usePushState();
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<{ text: string; error?: boolean } | null>(null);
  const on = state === "on";

  const toggle = async (next: boolean) => {
    setBusy(true);
    setMsg(null);
    try {
      if (next) await enablePush();
      else await disablePush();
      setMsg({ text: next ? "Notifications are on. We'll tell you when your songs are ready." : "Notifications are off on this device." });
    } catch (err) {
      setMsg({ text: errorMessage(err), error: true });
    } finally {
      setBusy(false);
    }
  };

  const test = async () => {
    setBusy(true);
    setMsg(null);
    try {
      const { sent } = await api.testPush();
      setMsg(sent ? { text: "Sent. It should show up in a few seconds." } : { text: "Nothing was sent: turn notifications off and on again.", error: true });
    } catch (err) {
      setMsg({ text: errorMessage(err), error: true });
    } finally {
      setBusy(false);
    }
  };

  const unavailable = WHY_NOT[state];
  return (
    <Group title="Notifications" note={msg ? <span className={cx(msg.error && "text-danger")}>{msg.text}</span> : unavailable}>
      <Row
        icon={Bell}
        title="When a song is ready"
        sub={state === "unknown" ? "Checking…" : unavailable ? "Not available here" : on ? "On for this device" : "Off for this device"}
        trailing={
          state === "on" || state === "off" ? (
            busy ? <Loader2 className="size-5 animate-spin text-muted" aria-label="Working" /> : <Switch checked={on} onChange={toggle} label="Notify me when a song is ready" />
          ) : undefined
        }
      />
      {on && <ButtonRow icon={BellRing} title="Send a test notification" disabled={busy} onClick={test} />}
    </Group>
  );
}

/** On the "making your song" screen: one tap to be told when it's done. Shows nothing where it can't work. */
export function NotifyWhenReady({ className }: { className?: string }) {
  const state = usePushState();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  if (state === "on")
    return (
      <p className={cx("flex items-center justify-center gap-2 text-center text-[13px] text-muted", className)} role="status">
        <BellRing className="size-4 text-accent" aria-hidden /> We&apos;ll notify you when it&apos;s ready. You can leave this page.
      </p>
    );
  if (state !== "off") return null;
  return (
    <div className={cx("text-center", className)}>
      <Button
        variant="secondary"
        className="w-full"
        disabled={busy}
        onClick={async () => {
          setBusy(true);
          setError(null);
          try {
            await enablePush();
          } catch (err) {
            setError(errorMessage(err));
          } finally {
            setBusy(false);
          }
        }}
      >
        {busy ? <Loader2 className="size-4 animate-spin" aria-hidden /> : <Bell className="size-4" aria-hidden />} Notify me when it&apos;s ready
      </Button>
      {error && (
        <p className="mt-2 text-[13px] text-danger" role="alert">
          {error}
        </p>
      )}
    </div>
  );
}
