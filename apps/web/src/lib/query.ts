"use client";

/**
 * A very small fetch cache shared by every screen (think SWR, minus the dependency).
 * Entries are keyed by string ("songs", "song:<id>", "takes", …), read through
 * `useSyncExternalStore`, and refetched when invalidated while a screen is watching them.
 */
import { useCallback, useEffect, useRef, useSyncExternalStore } from "react";

export interface QueryState<T> {
  data: T | undefined;
  error: unknown;
  /** True while a request is in flight (including background refetches). */
  fetching: boolean;
  /** Set by invalidate(): the next watcher refetches. */
  stale: boolean;
}

const EMPTY: QueryState<never> = { data: undefined, error: undefined, fetching: false, stale: true };

const cache = new Map<string, QueryState<unknown>>();
const fetchers = new Map<string, () => Promise<unknown>>();
const inflight = new Map<string, Promise<void>>();
const listeners = new Map<string, Set<() => void>>();
/** Bumped by clearQueries so responses from before a sign-in/out are dropped. */
let generation = 0;
/** Latest request per key, so an older response never overwrites a newer one. */
const latest = new Map<string, number>();
let requestSeq = 0;

function write(key: string, patch: Partial<QueryState<unknown>>) {
  cache.set(key, { ...(cache.get(key) ?? EMPTY), ...patch });
  for (const l of listeners.get(key) ?? []) l();
}

function load(key: string): Promise<void> {
  const running = inflight.get(key);
  if (running) return running;
  const fetcher = fetchers.get(key);
  if (!fetcher) return Promise.resolve();
  const gen = generation;
  const id = ++requestSeq;
  latest.set(key, id);
  const current = () => gen === generation && latest.get(key) === id;
  write(key, { fetching: true, stale: false });
  const p = fetcher()
    .then(
      (data) => {
        if (current()) write(key, { data, error: undefined, fetching: false });
      },
      (error: unknown) => {
        if (current()) write(key, { error, fetching: false });
      },
    )
    .finally(() => {
      if (inflight.get(key) === p) inflight.delete(key);
    });
  inflight.set(key, p);
  return p;
}

function subscribe(key: string, listener: () => void) {
  let set = listeners.get(key);
  if (!set) listeners.set(key, (set = new Set()));
  set.add(listener);
  return () => {
    set.delete(listener);
  };
}

const watched = (key: string) => (listeners.get(key)?.size ?? 0) > 0;

/**
 * Reads `key`, fetching it with `fetcher` when missing or stale. Pass `null` to skip.
 * `loading` is true only when there's nothing to show yet.
 */
export function useQuery<T>(key: string | null, fetcher: () => Promise<T>) {
  const fetcherRef = useRef(fetcher);
  useEffect(() => {
    fetcherRef.current = fetcher;
  });

  const sub = useCallback((l: () => void) => (key ? subscribe(key, l) : () => {}), [key]);
  const state = useSyncExternalStore(
    sub,
    () => (key ? ((cache.get(key) as QueryState<T> | undefined) ?? EMPTY) : EMPTY),
    () => EMPTY,
  ) as QueryState<T>;

  useEffect(() => {
    if (!key) return;
    fetchers.set(key, () => fetcherRef.current());
    if (state.stale && !inflight.has(key)) void load(key);
  }, [key, state.stale]);

  const reload = useCallback(() => (key ? load(key) : Promise.resolve()), [key]);

  return {
    data: state.data,
    error: state.data === undefined ? state.error : undefined,
    /** An error from a background refetch while older data is still shown. */
    refetchError: state.data !== undefined ? state.error : undefined,
    loading: key != null && state.data === undefined && state.error === undefined,
    fetching: state.fetching,
    reload,
  };
}

/** Reads a cached value without fetching (e.g. a placeholder from a list). */
export function peekQuery<T>(key: string): T | undefined {
  return cache.get(key)?.data as T | undefined;
}

/** Writes data into the cache (after a mutation), notifying watchers. */
export function setQueryData<T>(key: string, value: T | ((prev: T | undefined) => T | undefined)) {
  const prev = cache.get(key)?.data as T | undefined;
  const next = typeof value === "function" ? (value as (p: T | undefined) => T | undefined)(prev) : value;
  latest.delete(key); // a mutation result wins over any request still in flight
  if (next === undefined) {
    // Nothing known yet to change: the next watcher has to fetch it.
    removeQuery(key);
    if (watched(key)) void load(key);
    return;
  }
  write(key, { data: next, error: undefined, stale: false, fetching: false });
}

/** Marks every key equal to or starting with one of `prefixes` as stale; watched keys refetch now. */
export function invalidate(...prefixes: string[]) {
  for (const key of [...cache.keys()]) {
    if (!prefixes.some((p) => key === p || key.startsWith(`${p}:`) || key.startsWith(`${p}?`))) continue;
    if (watched(key)) {
      inflight.delete(key);
      void load(key);
    } else cache.delete(key);
  }
}

/** Removes a key entirely (e.g. a deleted song). */
export function removeQuery(key: string) {
  cache.delete(key);
  inflight.delete(key);
}

/** Drops everything (sign in / sign out). Watched keys refetch as the new user. */
export function clearQueries() {
  generation++;
  inflight.clear();
  for (const key of [...cache.keys()]) {
    if (watched(key)) {
      cache.set(key, EMPTY);
      void load(key);
      for (const l of listeners.get(key) ?? []) l();
    } else cache.delete(key);
  }
}
