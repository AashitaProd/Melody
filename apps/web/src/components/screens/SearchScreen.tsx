"use client";

import { Suspense, useEffect, useRef, useState } from "react";
import { usePathname, useSearchParams } from "next/navigation";
import { CircleX, CloudOff, Music, Search, SearchX } from "lucide-react";
import type { CatalogHit, Song } from "@songmate/shared";
import { isApiError } from "@/lib/api";
import { catalogSongFor, useSongs } from "@/lib/data";
import { ErrorState } from "@/components/ApiState";
import { CatalogList, CatalogListSkeleton } from "@/components/catalog/CatalogList";
import { rememberQuery, searchCatalog } from "@/components/catalog/session";
import { EmptyState, PageHeader, cx } from "@/components/ui";

const PATH = "/app/search";
const DEBOUNCE_MS = 400;
const MIN = 2;
const MAX = 120;

/** What the text asks for: "" when it's too short to search. */
function toQuery(text: string) {
  const q = text.trim().slice(0, MAX);
  return q.length < MIN ? "" : q;
}

export function SearchScreen() {
  return (
    <div className="mx-auto max-w-2xl">
      <PageHeader title="Search" sub="Find a song you love and sing it." />
      {/* useSearchParams isn't known while prerendering. */}
      <Suspense fallback={<SearchField text="" disabled />}>
        <SearchBody />
      </Suspense>
    </div>
  );
}

function SearchBody() {
  const urlQ = useSearchParams().get("q") ?? "";
  const pathname = usePathname();
  const songs = useSongs();
  const [text, setText] = useState(urlQ);
  const [query, setQuery] = useState(() => toQuery(urlQ));
  /** The `q` this screen last read from or wrote to the URL. */
  const known = useRef(urlQ);
  const [attempt, setAttempt] = useState(0);
  const [settled, setSettled] = useState<{ query: string; hits?: CatalogHit[]; error?: unknown } | null>(null);
  const input = useRef<HTMLInputElement>(null);

  const commit = (value: string) => {
    const q = toQuery(value);
    setQuery(q);
    if (!q) setSettled(null);
    // A delayed commit must not rewrite the page the user has moved on to.
    if (window.location.pathname !== PATH || q === known.current) return;
    known.current = q;
    window.history.replaceState(null, "", q ? `${PATH}?q=${encodeURIComponent(q)}` : PATH);
  };

  // The URL changed from outside (Back, or the Search tab pressed again): follow it.
  useEffect(() => {
    if (window.location.pathname !== PATH) return;
    const now = new URLSearchParams(window.location.search).get("q") ?? "";
    if (now === known.current) return;
    known.current = now;
    setText(now);
    setQuery(toQuery(now));
  }, [urlQ, pathname]);

  // Search once typing stops. Text too short clears the results right away.
  useEffect(() => {
    if (toQuery(text) === query) return;
    const t = setTimeout(() => commit(text), toQuery(text) ? DEBOUNCE_MS : 0);
    return () => clearTimeout(t);
  }, [text, query]);

  useEffect(() => {
    rememberQuery(query);
    if (!query) return;
    const ctrl = new AbortController();
    searchCatalog(query, ctrl.signal).then(
      (hits) => !ctrl.signal.aborted && setSettled({ query, hits }),
      (error: unknown) => !ctrl.signal.aborted && setSettled({ query, error }),
    );
    return () => ctrl.abort();
  }, [query, attempt]);

  const retry = () => {
    setSettled(null);
    setAttempt((n) => n + 1);
  };

  const loading = query !== "" && settled?.query !== query;
  const hits = query ? settled?.hits : undefined;
  const error = query && !loading ? settled?.error : undefined;

  return (
    <>
      <SearchField
        text={text}
        inputRef={input}
        onChange={setText}
        onSubmit={() => {
          if (toQuery(text) === query && settled?.error) retry();
          else commit(text);
          input.current?.blur();
        }}
        onClear={() => {
          setText("");
          commit("");
          input.current?.focus();
        }}
      />

      <div className="flex h-7 items-start pt-2" aria-hidden>
        <div className={cx("h-0.5 w-full rounded-full", loading && hits && "animate-pulse bg-accent")} />
      </div>
      <p role="status" className="sr-only">
        {loading ? "Searching…" : hits?.length ? `${hits.length} song${hits.length === 1 ? "" : "s"} found` : ""}
      </p>

      {error ? (
        // 503: the server has no song search. Any other failure may pass.
        isApiError(error, "catalog_unavailable") && error.status === 503 ? (
          <EmptyState icon={<CloudOff className="size-6" />} title="Song search isn't available" body="This server doesn't have song search turned on yet." />
        ) : (
          <ErrorState error={error} onRetry={retry} title={isApiError(error, "catalog_unavailable") ? "Search isn't working right now" : undefined} />
        )
      ) : hits ? (
        hits.length ? (
          <CatalogList rows={hits} label="Songs found" imported={(id) => catalogSongFor(songs.data, id)?.status === "ready"} />
        ) : (
          <EmptyState icon={<SearchX className="size-6" />} title="No songs found" body={`Nothing for “${settled?.query}”. Try another spelling or the singer’s name.`} />
        )
      ) : loading || songs.loading ? (
        <CatalogListSkeleton label={loading ? "Searching…" : "Loading"} />
      ) : (
        <Idle found={foundSongs(songs.data)} />
      )}

      <p className="mt-8 text-center text-[13px] text-faint">Private test: songs come from YouTube.</p>
    </>
  );
}

/** Up to 10 videos found earlier, each once (older servers made a library copy per import try). */
function foundSongs(songs: Song[] | undefined): Song[] {
  const videos = [...new Set((songs ?? []).flatMap((s) => (s.source === "catalog" && s.catalog ? [s.catalog.videoId] : [])))];
  return videos.slice(0, 10).map((v) => catalogSongFor(songs, v)!);
}

/** Before a search: the songs found earlier, or a hint. */
function Idle({ found }: { found: Song[] }) {
  if (!found.length) return <EmptyState icon={<Music className="size-6" />} title="Find a song to sing" body="Search by song or singer, like “Tum Hi Ho” or “Arijit Singh”." />;
  return (
    <section>
      <h2 className="mb-3 text-xl font-semibold tracking-tight">Your songs</h2>
      <CatalogList label="Your songs" rows={found.map((s) => ({ videoId: s.catalog!.videoId, title: s.title, artist: s.catalog!.artist, durationMs: s.durationMs, thumbnailUrl: s.catalog!.thumbnailUrl }))} />
    </section>
  );
}

function SearchField({
  text,
  disabled,
  inputRef,
  onChange,
  onSubmit,
  onClear,
}: {
  text: string;
  disabled?: boolean;
  inputRef?: React.Ref<HTMLInputElement>;
  onChange?: (text: string) => void;
  onSubmit?: () => void;
  onClear?: () => void;
}) {
  return (
    <form
      role="search"
      onSubmit={(e) => {
        e.preventDefault();
        onSubmit?.();
      }}
      className="relative"
    >
      <Search className="pointer-events-none absolute top-1/2 left-4 size-[22px] -translate-y-1/2 text-muted" strokeWidth={1.9} aria-hidden />
      <input
        ref={inputRef}
        type="search"
        enterKeyHint="search"
        autoComplete="off"
        autoCorrect="off"
        autoCapitalize="words"
        spellCheck={false}
        maxLength={MAX}
        aria-label="Search songs or singers"
        placeholder="Songs or singers"
        value={text}
        disabled={disabled}
        readOnly={!onChange}
        onChange={(e) => onChange?.(e.target.value)}
        onKeyDown={(e) => {
          if (e.key === "Escape" && text) onClear?.();
        }}
        className="h-14 w-full rounded-[18px] bg-card pr-14 pl-12 text-lg font-medium placeholder:text-faint focus-visible:outline-2 focus-visible:outline-offset-0 focus-visible:outline-accent [&::-webkit-search-cancel-button]:hidden"
      />
      {text && onClear && (
        <button type="button" onClick={onClear} aria-label="Clear" className="absolute top-1.5 right-1.5 grid size-11 place-items-center rounded-xl text-faint transition-colors duration-150 hover:text-fg">
          <CircleX className="size-5" strokeWidth={1.9} />
        </button>
      )}
    </form>
  );
}
