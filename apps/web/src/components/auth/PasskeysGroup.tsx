"use client";

import { useCallback, useEffect, useState } from "react";
import { Fingerprint, KeyRound, Loader2, Trash2 } from "lucide-react";
import { api, type PasskeyInfo } from "@/lib/api";
import { createPasskey, passkeyError, passkeysSupported } from "@/lib/passkeys";
import { InlineError } from "@/components/ApiState";
import { ButtonRow, Group, Row } from "@/components/voice/Group";

const day = (iso: string) => new Date(iso).toLocaleDateString(undefined, { day: "numeric", month: "short", year: "numeric" });

/** Settings: sign in with a fingerprint, face or screen lock instead of the password. */
export function PasskeysGroup() {
  const [supported, setSupported] = useState(false);
  const [list, setList] = useState<PasskeyInfo[] | null>(null);
  const [busy, setBusy] = useState<string | null>(null);
  const [error, setError] = useState<unknown>(null);
  const [message, setMessage] = useState<string | null>(null);

  const load = useCallback(() => api.passkeys().then(setList, setError), []);

  useEffect(() => {
    // Only known in the browser.
    // eslint-disable-next-line react-hooks/set-state-in-effect
    setSupported(passkeysSupported());
    void load();
  }, [load]);

  if (!supported && !list?.length) return null;

  const add = async () => {
    setBusy("add");
    setError(null);
    setMessage(null);
    try {
      await createPasskey();
      await load();
      setMessage("Passkey added. Next time, sign in with your fingerprint or face.");
    } catch (err) {
      setMessage(passkeyError(err));
    } finally {
      setBusy(null);
    }
  };

  const remove = async (id: string) => {
    setBusy(id);
    setError(null);
    setMessage(null);
    try {
      await api.deletePasskey(id);
      await load();
    } catch (err) {
      setError(err);
    } finally {
      setBusy(null);
    }
  };

  return (
    <Group
      title="Fingerprint and passkeys"
      note={message ?? "Sign in with your fingerprint, face or screen lock. Your phone or computer keeps the passkey; we never see your fingerprint."}
    >
      {list?.map((p, i) => (
        <Row
          key={p.id}
          icon={KeyRound}
          title={`Passkey ${i + 1}`}
          sub={`Added ${day(p.createdAt)}${p.lastUsedAt ? ` · last used ${day(p.lastUsedAt)}` : ""}`}
          trailing={
            <button
              type="button"
              onClick={() => remove(p.id)}
              disabled={!!busy}
              aria-label={`Remove passkey ${i + 1}`}
              className="grid size-10 place-items-center rounded-full text-muted transition-colors hover:bg-danger/[0.08] hover:text-danger disabled:opacity-50"
            >
              {busy === p.id ? <Loader2 className="size-4 animate-spin" aria-hidden /> : <Trash2 className="size-4" aria-hidden />}
            </button>
          }
        />
      ))}
      {supported && (
        <ButtonRow
          icon={Fingerprint}
          title={list?.length ? "Add another passkey" : "Add a passkey"}
          sub={list?.length ? undefined : "Sign in without typing your password"}
          disabled={!!busy}
          trailing={busy === "add" ? <Loader2 className="size-4 animate-spin text-muted" /> : undefined}
          onClick={add}
        />
      )}
      {error != null && (
        <div className="px-4 py-3">
          <InlineError error={error} />
        </div>
      )}
    </Group>
  );
}
