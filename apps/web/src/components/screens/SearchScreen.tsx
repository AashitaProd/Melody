"use client";

import { Suspense, useEffect, useRef, useState } from "react";
import { usePathname, useSearchParams } from "next/navigation";
import { ArrowRight, CircleX, Plus, Search } from "lucide-react";
import type { CatalogHit, Song } from "@songmate/shared";
import { isApiError } from "@/lib/api";
import { catalogSongFor, useSongs } from "@/lib/data";
import { isCatalog, songSubtitle } from "@/lib/songs";
import { ErrorState } from "@/components/ApiState";
import { CatalogList, CatalogListSkeleton } from "@/components/catalog/CatalogList";
import { checkSearch, rememberQuery, searchCatalog, useSearchState } from "@/components/catalog/session";
import Link from "next/link";
import { EmptyCard } from "@/components/songs/EmptyCard";
import { ListGroup, ListSkeleton, SongRow } from "@/components/songs/SongRows";
import { CreateArt, LyricsArt } from "@/components/site/art";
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
      <PageHeader title="Sing a song" />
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
  const libraryFound = foundSongs(songs.data).map((s) => ({ videoId: s.catalog!.videoId, title: s.title, artist: s.catalog!.artist, durationMs: s.durationMs, thumbnailUrl: s.catalog!.thumbnailUrl }));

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

      <Section title="Existing songs">
        {searchOff ? (
          <>
            {libraryFound.length > 0 && <CatalogList label="Existing songs" rows={libraryFound} />}
            <Hint>{query ? `Searching existing songs isn’t on yet, so “${query}” wasn’t searched.` : "Searching existing songs isn’t on yet."}</Hint>
          </>
        ) : error ? (
          <ErrorState error={error} onRetry={retry} title={isApiError(error, "catalog_unavailable") ? "Search isn't working right now" : undefined} />
        ) : hits ? (
          hits.length ? (
            <CatalogList rows={hits} label="Existing songs found" imported={(id) => catalogSongFor(songs.data, id)?.status === "ready"} />
          ) : (
            <Hint>{`Nothing found for “${settled?.query}”. Try another spelling.`}</Hint>
          )
        ) : loading ? (
          <CatalogListSkeleton label="Searching…" />
        ) : libraryFound.length ? (
          <CatalogList label="Existing songs" rows={libraryFound} />
        ) : (
          <EmptyCard art={<LyricsArt line="Tum Hi Ho" next="Arijit Singh" />} title="Search for a song you know" />
        )}
      </Section>

      {search === "on" && <p className="mt-8 text-center text-[13px] text-faint">Private test: existing songs come from YouTube.</p>}
    </>
  );
}

/** Up to 10 videos found earlier, each once (older servers made a library copy per import try). */
function foundSongs(songs: Song[] | undefined): Song[] {
  const videos = [...new Set((songs ?? []).flatMap((s) => (s.source === "catalog" && s.catalog ? [s.catalog.videoId] : [])))];
  return videos.slice(0, 10).map((v) => catalogSongFor(songs, v)!);
}

function Section({ title, count, children }: { title: string; count?: number; children: React.ReactNode }) {
  return (
    <section className="mb-10" aria-label={title}>
      <h2 className="mb-3 text-xl leading-tight font-bold tracking-[-0.02em]">
        {title}
        {count != null && <span className="ml-2 text-base font-semibold text-faint tabular-nums">{count}</span>}
      </h2>
      {children}
    </section>
  );
}

const Hint = ({ children }: { children: React.ReactNode }) => <p className="rounded-[24px] bg-card px-5 py-4 text-[15px] break-words text-muted">{children}</p>;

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
  const mine = (songs.data ?? []).filter((s) => !isCatalog(s) && s.status === "ready");
  const shown = mine.filter((s) => matches(s, typed));
  return (
    <Section title="Made with AI" count={songs.data ? shown.length : undefined}>
      {songs.error ? (
        <ErrorState error={songs.error} onRetry={songs.reload} title="Couldn't load your songs" />
      ) : songs.loading ? (
        <ListSkeleton rows={3} />
      ) : !mine.length ? (
        // Nothing made yet: the way to make one, as a card like Home's.
        <Link
          href="/app/create"
          className="group flex flex-col overflow-hidden rounded-[24px] bg-card p-5 transition-colors duration-150 hover:bg-card-hover focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent sm:p-6"
        >
          <span className="motion-always flex min-h-24 items-center sm:min-h-28" aria-hidden>
            <span className="w-full">
              <CreateArt />
            </span>
          </span>
          <span className="mt-4 flex items-center justify-between gap-3">
            <span className="text-xl leading-tight font-bold tracking-[-0.02em]">Create a song</span>
            <span className="grid size-11 shrink-0 place-items-center rounded-full bg-accent text-accent-ink transition-transform duration-150 group-hover:translate-x-0.5" aria-hidden>
              <ArrowRight className="size-5" strokeWidth={2.25} />
            </span>
          </span>
        </Link>
      ) : shown.length ? (
        <>
          <ListGroup>
            {shown.map((s) => (
              <SongRow key={s.id} song={s} />
            ))}
          </ListGroup>
          {!typed && (
            <LinkButton href="/app/create" variant="secondary" className="mt-4">
              <Plus className="size-5" aria-hidden /> Create a song
            </LinkButton>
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
        className="h-14 w-full rounded-[24px] bg-card pr-14 pl-12 text-lg font-medium placeholder:text-faint focus-visible:outline-2 focus-visible:outline-offset-0 focus-visible:outline-accent [&::-webkit-search-cancel-button]:hidden"
      />
      {text && onClear && (
        <button type="button" onClick={onClear} aria-label="Clear" className="absolute top-1.5 right-1.5 grid size-11 place-items-center rounded-full text-faint transition-colors duration-150 hover:text-fg">
          <CircleX className="size-5" strokeWidth={1.9} />
        </button>
      )}
    </form>
  );
}
