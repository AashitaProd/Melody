"use client";

import { useState, type ReactNode } from "react";
import Link from "next/link";
import { ChevronRight, Feather, History } from "lucide-react";
import type { Song } from "@songmate/shared";
import { useSongs, useTakes } from "@/lib/data";
import { ErrorState } from "@/components/ApiState";
import { useSearchOff } from "@/components/catalog/session";
import { EmptyCard } from "@/components/songs/EmptyCard";
import { ListGroup, ListSkeleton, SongRow, TakeRow } from "@/components/songs/SongRows";
import { DuetArt, PitchLaneArt } from "@/components/site/art";
import { MusicScene } from "@/components/site/MusicScene";
import { Chip, LinkButton, PageHeader, Segmented } from "@/components/ui";

type Filter = "all" | "duets" | "drafts";
const FILTERS: { id: Filter; label: string; match: (s: Song) => boolean }[] = [
  { id: "all", label: "All", match: () => true },
  { id: "duets", label: "Duets", match: (s) => s.isDuet },
  { id: "drafts", label: "Drafts", match: (s) => s.status !== "ready" },
];

/** Each empty list: a few words and a fitting animation. */
const EMPTY: Record<Filter, { title: string; art: ReactNode }> = {
  all: { title: "No songs yet", art: <MusicScene height={112} disc="sm" notes /> },
  duets: { title: "No duets yet", art: <DuetArt /> },
  drafts: { title: "No drafts", art: <MusicScene height={112} disc="sm" /> },
};

export function LibraryScreen() {
  const searchOff = useSearchOff();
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

      <div className="mb-5 grid gap-3 sm:grid-cols-2">
        <Link
          href="/app/shayari"
          className="flex min-h-15 items-center gap-3.5 rounded-[18px] bg-card px-4 py-3 transition-colors duration-150 hover:bg-card-hover focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent"
        >
          <Feather className="size-5 shrink-0 text-accent" aria-hidden />
          <span className="min-w-0 flex-1">
            <span className="block text-[15px] font-semibold">My shayari</span>
            <span className="block text-[13px] text-muted">Your poems and cards</span>
          </span>
          <ChevronRight className="size-5 text-faint" aria-hidden />
        </Link>

        <Link
          href="/app/history"
          className="flex min-h-15 items-center gap-3.5 rounded-[18px] bg-card px-4 py-3 transition-colors duration-150 hover:bg-card-hover focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent"
        >
          <History className="size-5 shrink-0 text-accent" aria-hidden />
          <span className="min-w-0 flex-1">
            <span className="block text-[15px] font-semibold">History</span>
            <span className="block text-[13px] text-muted">Prompts, results and archived</span>
          </span>
          <ChevronRight className="size-5 text-faint" aria-hidden />
        </Link>
      </div>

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
                <EmptyCard
                  art={EMPTY[filter].art}
                  title={EMPTY[filter].title}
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
            <EmptyCard art={<PitchLaneArt />} title="No takes yet" />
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
