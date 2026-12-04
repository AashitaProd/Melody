"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import type { Generation } from "@songmate/shared";
import { api, type ArchivedFilter } from "@/lib/api";

/** GET /api/history sends this many at most; a full page means there may be more. */
const PAGE = 100;

interface Loaded {
  /** The filters these are for. */
  key: string;
  items: Generation[];
  error: unknown;
  more: boolean;
}

/**
 * Generations for one filter, newest first, a page at a time. `archived`: undefined = the ones in use,
 * "only" = the archived ones. Changing the filter starts again from the newest.
 */
export function useHistory(kind: Generation["kind"] | undefined, archived: ArchivedFilter | undefined) {
  const key = `${kind ?? "all"}:${archived ?? "active"}`;
  const [loaded, setLoaded] = useState<Loaded | null>(null);
  const [loadingMore, setLoadingMore] = useState(false);
  const [moreError, setMoreError] = useState<unknown>(null);
  const [round, setRound] = useState(0);
  const current = useRef(key);

  useEffect(() => {
    current.current = key;
    let live = true;
    api.listHistory({ kind, archived }).then(
      (items) => live && setLoaded({ key, items, error: null, more: items.length >= PAGE }),
      (error: unknown) => live && setLoaded({ key, items: [], error, more: false }),
    );
    return () => {
      live = false;
    };
  }, [key, kind, archived, round]);

  const mine = loaded?.key === key ? loaded : null;

  const loadMore = useCallback(async () => {
    const last = mine?.items.at(-1);
    if (!mine || !last || loadingMore) return;
    setLoadingMore(true);
    setMoreError(null);
    try {
      const items = await api.listHistory({
        kind,
        archived,
        before: last.createdAt,
      });
      if (current.current !== key) return;
      setLoaded((l) => {
        if (!l || l.key !== key) return l;
        const seen = new Set(l.items.map((g) => g.id));
        return {
          ...l,
          items: [...l.items, ...items.filter((g) => !seen.has(g.id))],
          more: items.length >= PAGE,
        };
      });
    } catch (err) {
      if (current.current === key) setMoreError(err);
    } finally {
      setLoadingMore(false);
    }
  }, [mine, loadingMore, kind, archived, key]);

  /** Takes one out of this list (it moved to the other view), or puts it back where it was. */
  const remove = useCallback((id: string) => setLoaded((l) => l && { ...l, items: l.items.filter((g) => g.id !== id) }), []);
  const restore = useCallback(
    (g: Generation) =>
      setLoaded((l) => {
        if (!l || l.items.some((x) => x.id === g.id)) return l;
        const items = [...l.items, g].sort((a, b) => (a.createdAt < b.createdAt ? 1 : a.createdAt > b.createdAt ? -1 : 0));
        return { ...l, items };
      }),
    [],
  );

  return {
    items: mine?.items ?? [],
    loading: !mine,
    error: mine?.error ?? null,
    more: mine?.more ?? false,
    loadingMore,
    moreError,
    loadMore,
    reload: () => {
      setLoaded(null);
      setRound((r) => r + 1);
    },
    remove,
    restore,
  };
}
