"use client";

/** Data hooks and session helpers on top of the API client + query cache. */
import { useSyncExternalStore } from "react";
import type { CreateSongInput, Exercise, ProgressPoint, Song, Take, VoiceProfile } from "@songmate/shared";
import {
  api,
  getToken,
  isOutOfCredits,
  onAccountChangedElsewhere,
  setToken,
  setUnauthorizedHandler,
  subscribeToken,
  type ApiUser,
  type AuthResponse,
  type BillingInfo,
  type MeResponse,
  type StyleSamples,
} from "./api";
import { flushIdeas, ideasSignedIn, ideasSignedOut } from "./ideas";
import { clearQueries, invalidate, removeQuery, setQueryData, useQuery } from "./query";
import { localPrefs } from "./store";

export const keys = {
  me: "me",
  songs: "songs",
  styleSamples: "styleSamples",
  song: (id: string) => `song:${id}`,
  takes: "takes",
  songTakes: (songId: string) => `takes:song:${songId}`,
  take: (id: string) => `take:${id}`,
  plan: "plan",
  progress: "progress",
};

/** Someone else may be using the app now: nothing of the last account may stay on screen. */
function accountChanged() {
  clearQueries();
}

// An expired or revoked token: drop it and carry on as the guest user.
setUnauthorizedHandler(() => {
  setToken(null);
  accountChanged();
});

// Signed in or out in another tab: show that account here too.
onAccountChangedElsewhere(accountChanged);

// ---------- queries ----------

export const useMe = () => useQuery<MeResponse>(keys.me, api.me);
export const useSongs = () => useQuery<Song[]>(keys.songs, api.listSongs);
export const useStyleSamples = () => useQuery<StyleSamples>(keys.styleSamples, api.styleSamples);
export const useSongQuery = (id: string) => useQuery<Song>(keys.song(id), () => api.getSong(id));
export const useTakes = (songId?: string) => useQuery<Take[]>(songId ? keys.songTakes(songId) : keys.takes, () => api.listTakes(songId));
export const useTake = (id: string) => useQuery<Take>(keys.take(id), () => api.getTake(id));
export const usePlan = (enabled = true) => useQuery<Exercise[]>(enabled ? keys.plan : null, () => api.getPlan());
export const useProgress = () => useQuery<ProgressPoint[]>(keys.progress, () => api.progress(14));

/** The imported library song of a search hit, if any. */
export const catalogSongFor = (songs: Song[] | undefined, videoId: string): Song | undefined => songs?.find((s) => s.source === "catalog" && s.catalog?.videoId === videoId);

/** Whether songs can be made in the user's own voice (a voice test recording is stored). */
export function useHasVoiceRecording(): boolean {
  return !!useMe().data?.voiceProfile?.consentAudioUrl;
}

/** The stored voice profile (null while loading, on error, or when the user has none). */
export function useVoiceProfile(): VoiceProfile | null {
  return useMe().data?.voiceProfile ?? null;
}

/**
 * Billing from /api/me, or derived from the user on a server that predates `billing`. A missing
 * `enabled` (older server) counts as off: everything is free and nobody is blocked.
 */
function billingOf(me: MeResponse | undefined): BillingInfo | null {
  if (!me) return null;
  if (me.billing) return { ...me.billing, enabled: me.billing.enabled === true };
  const u: ApiUser = me.user;
  return { plan: u.plan, enabled: false, songCredits: u.songCredits, unlimited: true, songCost: 0, canCreateSong: true, dailyFreeCredits: 3, creditsResetAt: "" };
}

/**
 * The account shown in the UI. Plan and credits come from the server, which enforces them
 * (POST /api/songs/draft answers 402 `out_of_credits`) only while `billing.enabled` is true.
 * While it's false SongMate is free: screens show no credits, plan badges or upgrade prompts.
 * Payments aren't integrated yet, so there is no way to change the plan from the app.
 */
export function useAccount() {
  const me = useMe();
  const user = me.data?.user;
  const billing = billingOf(me.data);
  const billingEnabled = billing?.enabled === true;
  return {
    ...me,
    user,
    plan: billing?.plan ?? "free",
    billing,
    /** Whether to show credits, plan and upgrade UI at all. False while loading and while everything is free. */
    billingEnabled,
    /** Null while loading: let the server decide. Always true while billing is off. */
    canCreateSong: billing ? !billingEnabled || billing.canCreateSong : null,
    outOfCredits: billingEnabled && billing != null && !billing.canCreateSong,
    name: user?.displayName || (user?.isGuest === false ? user.email : null) || "there",
  };
}

/** When the next free credits arrive (`billing.creditsResetAt`), in the viewer's local time, e.g. "Wed 5:30 AM". Null if unknown. */
export function creditsResetLabel(iso: string | null | undefined): string | null {
  if (!iso) return null;
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return null;
  return d.toLocaleString(undefined, { weekday: "short", hour: "numeric", minute: "2-digit" });
}

// ---------- mutations that touch several caches ----------

export function cacheSong(song: Song) {
  setQueryData<Song>(keys.song(song.id), song);
  setQueryData<Song[]>(keys.songs, (prev) => (prev ? (prev.some((s) => s.id === song.id) ? prev.map((s) => (s.id === song.id ? song : s)) : [song, ...prev]) : prev));
}

/**
 * POST /api/songs/draft and update the caches (the draft spends a credit while billing is on). Reuse `idempotencyKey`
 * when the user retries the same request so it can't create or pay for a second song. On 402
 * `out_of_credits` the account is refreshed, then the error is rethrown.
 */
export async function createDraft(input: CreateSongInput & { voiceProfile?: VoiceProfile }, opts: { idempotencyKey?: string; signal?: AbortSignal } = {}) {
  try {
    const song = await api.draftSong(input, opts);
    cacheSong(song);
    invalidate(keys.me);
    return song;
  } catch (err) {
    if (isOutOfCredits(err)) invalidate(keys.me);
    throw err;
  }
}

/** POST /api/catalog/songs, adding the song to the cached library. */
export async function importCatalogSong(videoId: string) {
  const r = await api.importCatalogSong(videoId);
  cacheSong(r.song);
  return r;
}

export async function deleteSong(id: string) {
  await api.deleteSong(id);
  setQueryData<Song[]>(keys.songs, (prev) => prev?.filter((s) => s.id !== id));
  removeQuery(keys.song(id));
  invalidate(keys.takes, keys.plan, keys.progress);
}

export function afterTake(take: Take) {
  setQueryData<Take>(keys.take(take.id), take);
  invalidate(keys.takes, keys.plan, keys.progress, keys.me);
}

// ---------- session ----------

export function useToken(): string | null {
  return useSyncExternalStore(subscribeToken, getToken, () => null);
}

/** `sameVisitor`: a guest made an account, so their unfinished song stays. */
export function signIn(auth: AuthResponse, sameVisitor: boolean) {
  setToken(auth.token);
  ideasSignedIn(auth.user.id);
  localPrefs.reset();
  if (sameVisitor) clearQueries();
  else accountChanged();
}

export async function signOut() {
  await flushIdeas(); // needs the token
  try {
    await api.logout();
  } catch {
    // Signing out locally is what matters; the server token expires on its own.
  }
  setToken(null);
  ideasSignedOut();
  localPrefs.reset();
  accountChanged();
}
