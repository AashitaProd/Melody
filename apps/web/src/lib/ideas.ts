"use client";

/**
 * Ideas people write on the Create screen: kept in this browser on every keystroke, then saved to the account.
 *
 * The browser keeps one localStorage entry per idea and owner: every idea of a guest (a guest has no way
 * back to its server account on another device, so theirs stay in the browser), and for a signed-in user the ones the server doesn't
 * have yet plus the open one. The server refuses a save over a version this browser hasn't seen; the idea
 * is then kept twice, so neither text is lost.
 */
import { useSyncExternalStore } from "react";
import type { Idea } from "@songmate/shared";
import { accountToken, api, isApiError } from "./api";

type Form = Record<string, unknown>;

interface LocalIdea extends Idea {
  /** The version (updatedAt) the server has; null when it has none. */
  base: string | null;
  /** Versions sent without hearing back: the server may have one of them. */
  sent?: string[];
  /** Deleted here, not yet on the server. */
  deleted?: boolean;
  /** The server can't take this version (too large): don't try it again. */
  rejected?: string;
}

/** Where an idea is kept: the account, this device (so far), on its way to the account, or nowhere but this page. */
export type SaveStatus = "account" | "device" | "saving" | "unsaved";

const PREFIX = "songmate:idea:";
const OPEN = "songmate:idea-open:";
const OWNER = "songmate:ideas-owner";
const GUEST = "guest";
const DEBOUNCE_MS = 1500;
const PULL_EVERY_MS = 30_000;

// ---------- browser storage ----------

/** What storage refused (full or blocked). It lives as long as this page. */
const memory = new Map<string, string>();

function getItem(key: string): string | null {
  const m = memory.get(key);
  if (m !== undefined) return m;
  try {
    return window.localStorage.getItem(key);
  } catch {
    return null;
  }
}

function setItem(key: string, value: string) {
  try {
    window.localStorage.setItem(key, value);
    memory.delete(key);
  } catch {
    memory.set(key, value);
  }
}

function removeItem(key: string) {
  memory.delete(key);
  try {
    window.localStorage.removeItem(key);
  } catch {
    // Blocked storage has nothing to remove.
  }
}

function keysOf(prefix: string): string[] {
  const keys = new Set([...memory.keys()].filter((k) => k.startsWith(prefix)));
  try {
    for (let i = 0; i < window.localStorage.length; i++) {
      const k = window.localStorage.key(i);
      if (k?.startsWith(prefix)) keys.add(k);
    }
  } catch {
    // Blocked: only what is in memory.
  }
  return [...keys];
}

const ideaKey = (owner: string, id: string) => `${PREFIX}${owner}:${id}`;

function parse(raw: string | null): LocalIdea | null {
  if (!raw) return null;
  try {
    const r = JSON.parse(raw) as LocalIdea;
    return r && typeof r.id === "string" && typeof r.updatedAt === "string" && r.form && typeof r.form === "object" ? r : null;
  } catch {
    return null;
  }
}

const read = (owner: string, id: string) => parse(getItem(ideaKey(owner, id)));
const write = (owner: string, r: LocalIdea) => setItem(ideaKey(owner, r.id), JSON.stringify(r));
const locals = (owner: string) => keysOf(`${PREFIX}${owner}:`).flatMap((k) => parse(getItem(k)) ?? []);
const isDirty = (r: LocalIdea) => !!r.deleted || r.base !== r.updatedAt;

// ---------- owner ----------

/** Which session an owner was stored for, so ideas are never sent with someone else's token. */
const stamp = (token: string) => token.slice(-8);

function readOwner(): { id: string; stamp: string } | null {
  try {
    const o = JSON.parse(getItem(OWNER) ?? "null") as { id: string; stamp: string } | null;
    return o && typeof o.id === "string" ? o : null;
  } catch {
    return null;
  }
}

/** Whose ideas these are. An expired session keeps its owner: the ideas stay in view until they can be saved again. */
export const ownerId = () => readOwner()?.id ?? GUEST;
export const GUEST_OWNER = GUEST;

// ---------- state ----------

let server: Map<string, Idea> | null = null;
let pullError: unknown = null;
let pulledAt = 0;
let running: Promise<void> | null = null;
let again = false;
let timer: ReturnType<typeof setTimeout> | undefined;
/** Failures in a row. */
let failures = 0;
let openId: string | null = null;
/** Ideas that got a new id because the old one changed somewhere else. */
const renamed = new Map<string, string>();
const listeners = new Set<() => void>();
let version = 0;

function changed() {
  version++;
  for (const l of [...listeners]) l();
}

let wired = false;
function wire() {
  if (wired || typeof window === "undefined") return;
  wired = true;
  window.addEventListener("storage", (e) => {
    if (e.key !== null && e.key !== OWNER && !e.key.startsWith(PREFIX)) return;
    if (e.key === OWNER || e.key === null) server = null;
    // Another tab saved or deleted an idea: the copy of the server's list is out of date.
    if (e.newValue === null) pulledAt = 0;
    changed();
  });
  window.addEventListener("online", () => void syncNow());
  document.addEventListener("visibilitychange", () => void syncNow());
}

export function subscribe(listener: () => void) {
  wire();
  listeners.add(listener);
  return () => {
    listeners.delete(listener);
  };
}

// ---------- reading ----------

/** The id `id` goes by now. */
export function currentId(id: string): string {
  for (let next = renamed.get(id); next; next = renamed.get(id)) id = next;
  return id;
}

/** The idea as it is kept now, if it is. */
export function getIdea(id: string): Idea | null {
  const r = read(ownerId(), id);
  return r ? (r.deleted ? null : r) : (server?.get(id) ?? null);
}

/** Only what this browser keeps: for noticing that another tab changed an idea. */
export function localVersion(id: string): string | null {
  const r = read(ownerId(), id);
  return r && !r.deleted ? r.updatedAt : null;
}

function statusOf(owner: string, id: string): SaveStatus | null {
  const r = read(owner, id);
  if (!r) return server?.has(id) ? "account" : null;
  if (owner !== GUEST && !isDirty(r)) return "account";
  if (owner !== GUEST && accountToken() && !failures && r.rejected !== r.updatedAt) return "saving";
  return memory.has(ideaKey(owner, id)) ? "unsaved" : "device";
}

interface IdeaList {
  ideas: Idea[];
  /** The account's ideas are still on their way. */
  loading: boolean;
  error: unknown;
}

const NONE: IdeaList = { ideas: [], loading: true, error: null };
let listCache: { version: number; value: IdeaList } | null = null;

function list(): IdeaList {
  if (listCache?.version === version) return listCache.value;
  const owner = ownerId();
  const all = new Map<string, Idea>(server ?? []);
  for (const r of locals(owner)) {
    if (r.deleted) all.delete(r.id);
    else all.set(r.id, r);
  }
  const ideas = [...all.values()].sort((a, b) => b.updatedAt.localeCompare(a.updatedAt));
  const value = { ideas, loading: !!accountToken() && !server && !pullError, error: server ? null : pullError };
  listCache = { version, value };
  return value;
}

/** Every idea of this user, last changed first. */
export const useIdeas = () => useSyncExternalStore(subscribe, list, () => NONE);

/** True when the browser refused to keep the idea and the account doesn't have it: closing the page loses it. */
export const onlyInMemory = (id: string) => memory.has(ideaKey(ownerId(), id)) && statusOf(ownerId(), id) !== "account";

/** Where an idea is kept; null when there is nothing of it to keep. */
export const useSaveStatus = (id: string) => useSyncExternalStore(subscribe, () => statusOf(ownerId(), id), () => null);

// ---------- writing ----------

/** A UUID. `crypto.randomUUID` only exists on https and localhost. */
export function newId(): string {
  if (typeof crypto.randomUUID === "function") return crypto.randomUUID();
  const b = crypto.getRandomValues(new Uint8Array(16));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  const hex = Array.from(b, (x) => x.toString(16).padStart(2, "0")).join("");
  return [hex.slice(0, 8), hex.slice(8, 12), hex.slice(12, 16), hex.slice(16, 20), hex.slice(20)].join("-");
}

/** Now, but after every given version: device clocks differ, and each version needs its own time. */
function later(...versions: (string | null)[]): string {
  return new Date(Math.max(Date.now(), ...versions.map((v) => (v ? Date.parse(v) + 1 : 0)))).toISOString();
}

/**
 * Saves an idea. `seen` is the version the caller started from (null: a new idea). When the idea has changed
 * since, both are kept: the saved one gets a new id, which is returned.
 */
export function saveIdea(id: string, form: Form, seen: string | null, songId?: string): { id: string; updatedAt: string } {
  wire();
  const owner = ownerId();
  let prev = read(owner, id);
  if (prev && (prev.deleted || prev.updatedAt !== seen)) {
    const copy = newId();
    if (openId === id) openId = copy;
    id = copy;
    prev = null;
    seen = null;
  }
  const known = prev ?? server?.get(id);
  // Not kept here any more means the server has it: the version this page saw is the server's.
  const base = prev ? prev.base : owner === GUEST ? null : seen;
  const now = new Date().toISOString();
  const r: LocalIdea = {
    id,
    form,
    songId: songId ?? known?.songId ?? null,
    createdAt: known?.createdAt ?? now,
    updatedAt: later(seen, base),
    base,
    ...(prev?.sent ? { sent: prev.sent } : {}),
  };
  write(owner, r);
  if (openId === id) rememberOpen(id);
  changed();
  schedule();
  return { id, updatedAt: r.updatedAt };
}

export function deleteIdea(id: string) {
  const owner = ownerId();
  const r = read(owner, id);
  const known = r ?? server?.get(id);
  if (!known) return;
  if (owner === GUEST) removeItem(ideaKey(owner, id));
  else write(owner, { ...known, base: r ? r.base : known.updatedAt, form: {}, deleted: true });
  changed();
  schedule(0);
}

/** Keeps the idea that is open in this browser, so a reload brings it back. */
export function setOpen(id: string | null, idea?: Idea) {
  openId = id;
  rememberOpen(id);
  const owner = ownerId();
  if (idea && owner !== GUEST && !read(owner, idea.id)) write(owner, { ...idea, base: idea.updatedAt });
}

function rememberOpen(id: string | null) {
  const key = OPEN + ownerId();
  // Per tab first, so two tabs each come back to their own idea; the shared one is for a new tab.
  for (const store of ["sessionStorage", "localStorage"] as const) {
    try {
      if (id) window[store].setItem(key, id);
      else window[store].removeItem(key);
    } catch {
      // Not remembered: the idea is still in the history.
    }
  }
}

export function openIdeaId(): string | null {
  const key = OPEN + ownerId();
  for (const store of ["sessionStorage", "localStorage"] as const) {
    try {
      const id = window[store].getItem(key);
      if (id) return id;
    } catch {
      // Try the next one.
    }
  }
  return null;
}

// ---------- session ----------

/** A guest's ideas move into the account they sign in to. */
function adoptGuestIdeas(owner: string) {
  for (const r of locals(GUEST)) {
    const id = read(owner, r.id) ? newId() : r.id;
    write(owner, { ...r, id, base: null });
    removeItem(ideaKey(GUEST, r.id));
  }
}

/** Called after the token is set. */
export function ideasSignedIn(userId: string) {
  const token = accountToken();
  if (!token || userId === readOwner()?.id) {
    if (token) setItem(OWNER, JSON.stringify({ id: userId, stamp: stamp(token) }));
  } else {
    // The sign-in page is often loaded afresh, so the open idea may only be in storage.
    const open = openId ?? (ownerId() === GUEST ? openIdeaId() : null);
    adoptGuestIdeas(userId);
    setItem(OWNER, JSON.stringify({ id: userId, stamp: stamp(token) }));
    if (open) rememberOpen(open);
  }
  server = null;
  pullError = null;
  pulledAt = 0;
  failures = 0;
  changed();
  schedule(0);
}

/** Called before signing out, while the token still works: saves what it can, without keeping the user waiting. */
export async function flushIdeas() {
  if (!locals(ownerId()).some(isDirty)) return;
  await Promise.race([syncNow(), new Promise((r) => setTimeout(r, 4000))]);
}

/** Signed out: nothing of the account stays here, except what it doesn't have yet. */
export function ideasSignedOut() {
  const owner = ownerId();
  clearTimeout(timer);
  if (owner !== GUEST) {
    setOpen(null);
    for (const r of locals(owner)) if (!isDirty(r)) removeItem(ideaKey(owner, r.id));
    removeItem(OWNER);
  }
  server = null;
  pullError = null;
  failures = 0;
  changed();
}

// ---------- sync ----------

function schedule(ms = DEBOUNCE_MS) {
  if (!accountToken()) return;
  clearTimeout(timer);
  timer = setTimeout(() => void syncNow(), ms);
}

/** Sends what the account doesn't have, and fetches its ideas when the last look was a while ago. */
export function syncNow(): Promise<void> {
  wire();
  if (!accountToken()) return Promise.resolve();
  if (running) {
    again = true;
    return running;
  }
  clearTimeout(timer);
  running = (async () => {
    do {
      again = false;
      await syncOnce();
    } while (again && !failures);
  })().finally(() => {
    running = null;
    changed();
  });
  return running;
}

/** Fetches the account's ideas now (the history page). */
export function refreshIdeas(): Promise<void> {
  pulledAt = 0;
  pullError = null;
  return syncNow();
}

/** One tab at a time, so tabs don't send the same idea and see each other's answer as a change. */
const locked = (fn: () => Promise<void>): Promise<unknown> => (navigator.locks ? navigator.locks.request("songmate-ideas", fn) : fn());

async function syncOnce() {
  try {
    const owner = await syncOwner();
    if (!owner) {
      // A guest's ideas are only kept here: there is nothing to fetch.
      server ??= new Map();
      return;
    }
    await locked(async () => {
      adoptGuestIdeas(owner);
      if (locals(owner).some((r) => r.deleted || r.sent?.length)) await pull(owner); // what did the server get?
      for (const r of locals(owner)) {
        if (!mine(owner)) return;
        if (isDirty(r) && r.rejected !== r.updatedAt) await push(owner, r.id);
      }
      if (Date.now() - pulledAt > PULL_EVERY_MS && document.visibilityState === "visible") await pull(owner);
    });
    failures = 0;
  } catch (err) {
    failures++;
    pullError = err;
    if (accountToken()) schedule(Math.min(60_000, 2500 * 2 ** failures));
  }
}

/** True while the token is still `owner`'s. */
function mine(owner: string) {
  const token = accountToken();
  const o = readOwner();
  return !!token && o?.id === owner && o.stamp === stamp(token);
}

/** The signed-in user. Sessions from before ideas were saved don't have one stored yet. */
async function syncOwner(): Promise<string | null> {
  const token = accountToken();
  if (!token) return null;
  const o = readOwner();
  if (o?.stamp === stamp(token)) return o.id;
  const { user } = await api.me();
  if (user.isGuest || accountToken() !== token) return null;
  ideasSignedIn(user.id);
  return user.id;
}

async function pull(owner: string) {
  const got = await api.listIdeas();
  if (!mine(owner)) return;
  server = new Map(got.map((i) => [i.id, i]));
  pulledAt = Date.now();
  pullError = null;
  for (const r of locals(owner)) {
    const s = server.get(r.id);
    if (isDirty(r)) {
      // An answer got lost: the server has a version this browser sent.
      if (s && s.updatedAt !== r.base && r.sent?.includes(s.updatedAt)) write(owner, { ...r, base: s.updatedAt, sent: undefined });
      else if (r.sent && !r.deleted) write(owner, { ...r, sent: undefined });
    } else if (!s) removeItem(ideaKey(owner, r.id));
    else if (s.updatedAt !== r.updatedAt) write(owner, { ...s, base: s.updatedAt });
  }
  changed();
}

async function push(owner: string, id: string) {
  const r = read(owner, id);
  if (!r) return;
  if (r.deleted) {
    await api.deleteIdea(id);
    server?.delete(id);
    removeItem(ideaKey(owner, id));
    changed();
    return;
  }
  write(owner, { ...r, sent: [...(r.sent ?? []), r.updatedAt] });
  try {
    const saved = await api.saveIdea(id, { form: r.form, songId: r.songId, createdAt: r.createdAt, updatedAt: r.updatedAt, baseUpdatedAt: r.base });
    if (!mine(owner)) return;
    server?.set(id, saved);
    const now = read(owner, id);
    if (!now) return;
    const next: LocalIdea = { ...now, base: r.updatedAt, sent: undefined };
    // The account has it: only the open idea stays here too.
    if (!isDirty(next) && id !== openId && id !== openIdeaId()) removeItem(ideaKey(owner, id));
    else write(owner, next);
    if (isDirty(next)) again = true;
  } catch (err) {
    const now = read(owner, id);
    if (!now || now.deleted || !mine(owner)) throw err;
    if (isApiError(err, "idea_changed")) {
      // Changed or deleted somewhere else: keep this one as an idea of its own.
      const copy = newId();
      write(owner, { ...now, id: copy, base: null, sent: undefined });
      removeItem(ideaKey(owner, id));
      renamed.set(id, copy);
      if (openIdeaId() === id) rememberOpen(copy);
      if (openId === id) openId = copy;
      pulledAt = 0;
      again = true;
      changed();
    } else if (isApiError(err) && (err.status === 400 || err.status === 413)) {
      write(owner, { ...now, rejected: r.updatedAt, sent: undefined });
    } else throw err;
  }
  changed();
}
