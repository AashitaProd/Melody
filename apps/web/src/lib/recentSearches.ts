"use client";

import { useSyncExternalStore } from "react";

/** The songs searched for on Sing, newest first, kept in this browser only. */
const KEY = "melody.recentSearches";
const MAX = 8;
const EMPTY: string[] = [];

let cache: string[] | null = null;
const listeners = new Set<() => void>();

function read(): string[] {
  if (cache) return cache;
  try {
    const parsed: unknown = JSON.parse(window.localStorage.getItem(KEY) ?? "[]");
    cache = Array.isArray(parsed) ? parsed.filter((q): q is string => typeof q === "string").slice(0, MAX) : [];
  } catch {
    cache = [];
  }
  return cache;
}

function write(list: string[]) {
  cache = list;
  try {
    if (list.length) window.localStorage.setItem(KEY, JSON.stringify(list));
    else window.localStorage.removeItem(KEY);
  } catch {
    // Storage full or blocked: the list still holds for this visit.
  }
  listeners.forEach((l) => l());
}

function subscribe(listener: () => void) {
  listeners.add(listener);
  const onStorage = (e: StorageEvent) => {
    if (e.key !== KEY) return;
    cache = null;
    listener();
  };
  window.addEventListener("storage", onStorage);
  return () => {
    listeners.delete(listener);
    window.removeEventListener("storage", onStorage);
  };
}

/** Puts a search first; the same words in another case count as the same search. */
export function addRecentSearch(query: string) {
  const q = query.trim();
  if (!q) return;
  write([q, ...read().filter((r) => r.toLowerCase() !== q.toLowerCase())].slice(0, MAX));
}

export function removeRecentSearch(query: string) {
  write(read().filter((r) => r !== query));
}

export function clearRecentSearches() {
  write([]);
}

export function useRecentSearches(): string[] {
  return useSyncExternalStore(subscribe, read, () => EMPTY);
}
