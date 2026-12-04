"use client";

import { Suspense, useEffect, useRef, useState } from "react";
import { usePathname, useSearchParams } from "next/navigation";
import { CircleX, Disc3, Plus, Search, Sparkles } from "lucide-react";
import type { CatalogHit, Song } from "@songmate/shared";
import { isApiError } from "@/lib/api";
import { catalogSongFor, useSongs } from "@/lib/data";
import { isCatalog, songSubtitle } from "@/lib/songs";
import { ErrorState } from "@/components/ApiState";
import { CatalogList, CatalogListSkeleton } from "@/components/catalog/CatalogList";
import { checkSearch, rememberQuery, searchCatalog, useSearchState } from "@/components/catalog/session";
import { ListGroup, ListSkeleton, SongRow } from "@/components/songs/SongRows";
import { LinkButton, PageHeader, cx } from "@/components/ui";

const PATH = "/app/search";
const DEBOUNCE_MS = 400;
const MIN = 2;
const MAX = 120;

/** What the text asks for: "" when it's too short to search. */
function toQuery(text: string) {
  const q = text.trim().slice(0, MAX);
  return q.length < MIN ? "" : q;
}

/**
 * The Sing tab: one search box over two clearly separate lists, the songs made with AI here and
 * existing songs (found by search; only where the server has song search on).
 */
export function SearchScreen() {
  return (
    <div className="mx-auto max-w-2xl">
      <PageHeader title="Sing a song" sub="Sing a song you made with AI, or find one you know." />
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
  const search = useSearchState();
  const searchOff = search === "off";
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

  useEffect(checkSearch, []);

  useEffect(() => {
    rememberQuery(query);
    if (!query || searchOff) return;
    const ctrl = new AbortController();
    searchCatalog(query, ctrl.signal).then(
      (hits) => !ctrl.signal.aborted && setSettled({ query, hits }),
      (error: unknown) => !ctrl.signal.aborted && setSettled({ query, error }),
    );
    return () => ctrl.abort();
  }, [query, attempt, searchOff]);

  const retry = () => {
    setSettled(null);
    setAttempt((n) => n + 1);
  };

  const loading = query !== "" && !searchOff && settled?.query !== query;
  const hits = query ? settled?.hits : undefined;
  const error = query && !loading ? settled?.error : undefined;
  const libraryFound = (songs.data ?? [])
    .filter((s) => s.catalog)
    .slice(0, 10)
    .map((s) => ({ videoId: s.catalog!.videoId, title: s.title, artist: s.catalog!.artist, durationMs: s.durationMs, thumbnailUrl: s.catalog!.thumbnailUrl }));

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

      <MadeWithAi songs={songs} text={text} />

      <Section icon={<Disc3 className="size-5" aria-hidden />} title="Existing songs" sub="Songs by other singers, found by search">
        {searchOff ? (
          <>
            {libraryFound.length > 0 && <CatalogList label="Existing songs" rows={libraryFound} />}
            <Hint>{query ? `Searching existing songs isn’t switched on yet, so nothing was searched for “${query}”.` : "Searching existing songs isn’t switched on yet."}</Hint>
          </>
        ) : error ? (
          <ErrorState error={error} onRetry={retry} title={isApiError(error, "catalog_unavailable") ? "Search isn't working right now" : undefined} />
        ) : hits ? (
          hits.length ? (
            <CatalogList rows={hits} label="Existing songs found" imported={(id) => catalogSongFor(songs.data, id)?.status === "ready"} />
          ) : (
            <Hint>{`No existing songs found for “${settled?.query}”. Try another spelling or the singer’s name.`}</Hint>
          )
        ) : loading ? (
          <CatalogListSkeleton label="Searching…" />
        ) : libraryFound.length ? (
          <CatalogList label="Existing songs" rows={libraryFound} />
        ) : (
          <Hint>Search above for a song you know, like “Tum Hi Ho” or “Arijit Singh”.</Hint>
        )}
      </Section>

      {search === "on" && <p className="mt-8 text-center text-[13px] text-faint">Private test: existing songs come from YouTube.</p>}
    </>
  );
}

function Section({ icon, title, sub, count, children }: { icon: React.ReactNode; title: string; sub: string; count?: number; children: React.ReactNode }) {
  return (
    <section className="mb-9" aria-label={title}>
      <div className="mb-3 flex items-center gap-3">
        <span className="grid size-9 shrink-0 place-items-center rounded-full bg-fg/[0.07] text-muted">{icon}</span>
        <div className="min-w-0">
          <h2 className="text-xl leading-tight font-semibold tracking-tight">
            {title}
            {count != null && <span className="ml-2 text-base font-medium text-faint tabular-nums">{count}</span>}
          </h2>
          <p className="text-[13px] text-muted">{sub}</p>
        </div>
      </div>
      {children}
    </section>
  );
}

const Hint = ({ children }: { children: React.ReactNode }) => <p className="rounded-[18px] bg-card px-5 py-4 text-[15px] text-muted">{children}</p>;

/** Whether a song made here matches the words typed: title, style, the thought it came from, or its lyrics. */
function matches(song: Song, text: string): boolean {
  const words = text.toLowerCase().split(/\s+/).filter(Boolean);
  if (!words.length) return true;
  const hay = [song.title, songSubtitle(song), song.mood, song.thoughts, ...song.lines.map((l) => l.text)].join(" ").toLowerCase();
  return words.every((w) => hay.includes(w));
}

/** The songs made with AI that can be sung now, filtered as the user types. */
function MadeWithAi({ songs, text }: { songs: ReturnType<typeof useSongs>; text: string }) {
  const typed = text.trim();
  const create = (primary: boolean) => (
    <LinkButton href="/app/create" variant={primary ? "primary" : "secondary"}>
      <Plus className="size-5" aria-hidden /> Create a song
    </LinkButton>
  );
  const mine = (songs.data ?? []).filter((s) => !isCatalog(s) && s.status === "ready");
  const shown = mine.filter((s) => matches(s, typed));
  return (
    <Section icon={<Sparkles className="size-5" aria-hidden />} title="Made with AI" sub="Songs you made in SongMate" count={songs.data ? shown.length : undefined}>
      {songs.error ? (
        <ErrorState error={songs.error} onRetry={songs.reload} title="Couldn't load your songs" />
      ) : songs.loading ? (
        <ListSkeleton rows={3} />
      ) : !mine.length ? (
        <div className="flex flex-wrap items-center justify-between gap-3 rounded-[18px] bg-card px-5 py-4">
          <p className="text-[15px] text-muted">No songs made yet. A sentence is enough to make one.</p>
          {create(true)}
        </div>
      ) : shown.length ? (
        <>
          <ListGroup>
            {shown.map((s) => (
              <SongRow key={s.id} song={s} />
            ))}
          </ListGroup>
          {!typed && (
            <div className="mt-4 flex flex-wrap items-center justify-between gap-3">
              <p className="text-muted">Want something new?</p>
              {create(false)}
            </div>
          )}
        </>
      ) : (
        <Hint>{`None of your songs match “${typed}”.`}</Hint>
      )}
    </Section>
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
        placeholder="Search songs or singers"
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
