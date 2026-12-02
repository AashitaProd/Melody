"use client";

/**
 * Upload of the voice test's recording (PUT /api/profile/voice/consent-audio), made after the profile is
 * saved. It lives outside the screens so it carries on (and can be retried) after the voice test closes.
 * The audio stays in this tab's memory only, and is dropped on sign in/out and when the profile is deleted.
 */
import { useSyncExternalStore } from "react";
import { api, ApiError, getToken, isApiError, subscribeToken, type MeResponse } from "@/lib/api";
import { keys } from "@/lib/data";
import { invalidate, setQueryData } from "@/lib/query";

export type ConsentUploadStatus =
  | "idle"
  | "uploading"
  /** Not saved, and trying again may work. */
  | "failed"
  /** Not saved, and the server won't take this recording: a new one is needed. */
  | "rejected"
  /** 409 no_voice_profile: the profile is gone from the server. */
  | "noProfile";

let status: ConsentUploadStatus = "idle";
let pending: { audio: Blob; token: string | null } | null = null;
/** Bumped whenever the pending recording changes, so an older response is ignored. */
let run = 0;
let watchingToken = false;

const listeners = new Set<() => void>();
function set(next: ConsentUploadStatus) {
  status = next;
  for (const l of listeners) l();
}

/** Errors the same audio would get again. (Full storage is not one: a new recording wouldn't fit either.) */
const willFailAgain = (err: unknown) => err instanceof ApiError && err.code !== "storage_full" && [400, 413, 415].includes(err.status);

async function send(): Promise<void> {
  const p = pending;
  if (!p || status === "uploading") return;
  if (p.token !== getToken()) return consentUpload.clear();
  const id = ++run;
  set("uploading");
  try {
    const saved = await api.uploadConsentAudio(p.audio);
    if (id !== run) return;
    pending = null;
    setQueryData<MeResponse>(keys.me, (prev) => (prev ? { ...prev, voiceProfile: saved } : prev));
    invalidate(keys.me);
    set("idle");
  } catch (err) {
    if (id !== run) return;
    if (isApiError(err, "no_voice_profile")) {
      pending = null;
      invalidate(keys.me);
      set("noProfile");
    } else if (willFailAgain(err)) {
      pending = null;
      set("rejected");
    } else set("failed");
  }
}

export const consentUpload = {
  /** Uploads `audio`. Never throws: the result is in the status. Only call once the person agreed. */
  start(audio: Blob): Promise<void> {
    if (!watchingToken) {
      watchingToken = true;
      subscribeToken(() => {
        if (pending && pending.token !== getToken()) consentUpload.clear();
      });
    }
    run++;
    status = "idle";
    pending = { audio, token: getToken() };
    return send();
  },
  retry: send,
  /** Forgets the recording and any message about it. */
  clear() {
    run++;
    pending = null;
    set("idle");
  },
};

function subscribe(l: () => void) {
  listeners.add(l);
  return () => {
    listeners.delete(l);
  };
}

export const useConsentUpload = (): ConsentUploadStatus =>
  useSyncExternalStore(
    subscribe,
    () => status,
    () => "idle",
  );
