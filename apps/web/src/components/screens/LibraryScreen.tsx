"use client";

import { useState } from "react";
import { Mic, Music } from "lucide-react";
import type { Song } from "@songmate/shared";
import { useSongs, useTakes } from "@/lib/data";
import { ErrorState } from "@/components/ApiState";
import { useSearchOff } from "@/components/catalog/session";
import { ListGroup, ListSkeleton, SongRow, TakeRow } from "@/components/songs/SongRows";
import { Chip, EmptyState, LinkButton, PageHeader, Segmented } from "@/components/ui";

type Filter = "all" | "duets" | "drafts";
const FILTERS: { id: Filter; label: string; match: (s: Song) => boolean }[] = [
  { id: "all", label: "All", match: () => true },
  { id: "duets", label: "Duets", match: (s) => s.isDuet },
  { id: "drafts", label: "Drafts", match: (s) => s.status !== "ready" },
];

const EMPTY: Record<Filter, { title: string; body: string }> = {
  all: { title: "No songs yet", body: "Songs you make or find will show up here." },
  duets: { title: "No duets yet", body: "Find a duet to sing, or make one." },
  drafts: { title: "No drafts", body: "Songs you haven't finished show up here." },
};

/** Where song search is off, songs can be made but not found. */
const EMPTY_WITHOUT_SEARCH: typeof EMPTY = {
  ...EMPTY,
  all: { title: "No songs yet", body: "Songs you make will show up here." },
  duets: { title: "No duets yet", body: "Make one to sing with someone." },
};

export function LibraryScreen() {
  const searchOff = useSearchOff();
  const empty = searchOff ? EMPTY_WITHOUT_SEARCH : EMPTY;
  const songsQ = useSongs();
  const takesQ = useTakes();
  const songs = songsQ.data ?? [];
  const takes = takesQ.data ?? [];
  const [filter, setFilter] = useState<Filter>("all");
  const [tab, setTab] = useState<"songs" | "takes">("songs");
  const shown = songs.filter(FILTERS.find((f) => f.id === filter)!.match);

  return (
    <div className="animate-fade-up mx-auto max-w-3xl">
      <PageHeader title="Library" />

      <Segmented
        label="What to show"
        value={tab}
        onChange={setTab}
        options={[
          { value: "songs", label: songsQ.data ? `Songs ${songs.length}` : "Songs" },
          { value: "takes", label: takesQ.data ? `Takes ${takes.length}` : "Takes" },
        ]}
      />

      {tab === "songs" ? (
        <div className="mt-5">
          {songsQ.error ? (
            <ErrorState error={songsQ.error} onRetry={songsQ.reload} title="Couldn't load your songs" />
          ) : songsQ.loading ? (
            <ListSkeleton />
          ) : (
            <>
              {songs.length > 0 && (
                <div className="mb-5 flex flex-wrap gap-2" role="group" aria-label="Filter songs">
                  {FILTERS.map((f) => (
                    <Chip key={f.id} active={filter === f.id} onClick={() => setFilter(f.id)} className="!h-11">
                      {f.label} <span className="tabular-nums opacity-60">{songs.filter(f.match).length}</span>
                    </Chip>
                  ))}
                </div>
              )}
              {shown.length === 0 ? (
                <EmptyState
                  icon={<Music className="size-6" />}
                  title={empty[filter].title}
                  body={empty[filter].body}
                  action={
                    <div className="flex flex-wrap gap-2.5">
                      {!searchOff && <LinkButton href="/app/search">Find a song</LinkButton>}
                      <LinkButton href="/app/create" variant={searchOff ? "primary" : "secondary"}>
                        Create a song
                      </LinkButton>
                    </div>
                  }
                />
              ) : (
                <ListGroup>
                  {shown.map((s) => (
                    <SongRow key={s.id} song={s} />
                  ))}
                </ListGroup>
              )}
            </>
          )}
        </div>
      ) : (
        <div className="mt-5">
          {takesQ.error ? (
            <ErrorState error={takesQ.error} onRetry={takesQ.reload} title="Couldn't load your takes" />
          ) : takesQ.loading || songsQ.loading ? (
            <ListSkeleton />
          ) : takes.length === 0 ? (
            <EmptyState icon={<Mic className="size-6" />} title="No takes yet" body="Open a song and press Start singing to record your first take." />
          ) : (
            <ListGroup>
              {takes.map((t) => (
                <TakeRow key={t.id} take={t} title={songs.find((s) => s.id === t.songId)?.title ?? (songsQ.error ? "Song" : "Deleted song")} />
              ))}
            </ListGroup>
          )}
        </div>
      )}
    </div>
  );
}
