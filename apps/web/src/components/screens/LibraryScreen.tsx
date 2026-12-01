"use client";

import { useState } from "react";
import Link from "next/link";
import { ChevronRight, Music, Plus } from "lucide-react";
import type { Song } from "@songmate/shared";
import { useHydrated } from "@/lib/store";
import { useSongs, useTakes } from "@/lib/data";
import { ErrorState } from "@/components/ApiState";
import { CHOICE_LABEL, formatDate, GENRE_LABEL, scoreColor, songDuration } from "@/lib/songs";
import { SongCover } from "@/components/brand";
import { Card, EmptyState, LinkButton, PageHeader, Skeleton, cx } from "@/components/ui";

type Filter = "all" | "duets" | "drafts";
const FILTERS: { id: Filter; label: string }[] = [
  { id: "all", label: "All" },
  { id: "duets", label: "Duets" },
  { id: "drafts", label: "Drafts" },
];

function songHref(s: Song) {
  if (s.status === "draft") return `/app/songs/${s.id}/edit`;
  if (s.status === "generating") return `/app/songs/${s.id}/generating`;
  return `/app/songs/${s.id}`;
}

export function LibraryScreen() {
  const songsQ = useSongs();
  const takesQ = useTakes();
  const songs = songsQ.data ?? [];
  const takes = takesQ.data ?? [];
  const hydrated = useHydrated();
  const [filter, setFilter] = useState<Filter>("all");
  const [tab, setTab] = useState<"songs" | "takes">("songs");

  const shown = songs.filter((s) => (filter === "duets" ? s.isDuet : filter === "drafts" ? s.status !== "ready" : true));
  const count = (f: Filter) => songs.filter((s) => (f === "duets" ? s.isDuet : f === "drafts" ? s.status !== "ready" : true)).length;

  return (
    <div className="animate-fade-up">
      <PageHeader
        title="Your music"
        sub="Every song you've written and every take you've sung."
        action={
          <LinkButton href="/app/create">
            <Plus className="size-4" /> New song
          </LinkButton>
        }
      />

      <div className="mb-6 flex flex-wrap items-center justify-between gap-3">
        <div className="flex gap-1 rounded-lg border border-line bg-elevated p-1" role="tablist">
          {(["songs", "takes"] as const).map((t) => (
            <button
              key={t}
              type="button"
              role="tab"
              aria-selected={tab === t}
              onClick={() => setTab(t)}
              className={cx(
                "rounded-md px-4 py-1.5 text-sm font-semibold capitalize transition-colors duration-150",
                tab === t ? "bg-card text-fg shadow-card" : "text-muted hover:text-fg",
              )}
            >
              {t} <span className="ml-1 font-mono text-faint tabular-nums">{t === "songs" ? songs.length : takes.length}</span>
            </button>
          ))}
        </div>
        {tab === "songs" && (
          <div className="flex gap-2">
            {FILTERS.map((f) => (
              <button
                key={f.id}
                type="button"
                onClick={() => setFilter(f.id)}
                aria-pressed={filter === f.id}
                className={cx(
                  "rounded-md border px-3 py-1.5 text-sm font-medium transition-colors duration-150",
                  filter === f.id ? "border-accent text-accent" : "border-line text-muted hover:border-line-strong hover:text-fg",
                )}
              >
                {f.label} <span className="font-mono text-faint tabular-nums">{count(f.id)}</span>
              </button>
            ))}
          </div>
        )}
      </div>

      {tab === "songs" && songsQ.error ? (
        <ErrorState error={songsQ.error} onRetry={songsQ.reload} title="Couldn't load your songs" />
      ) : tab === "takes" && takesQ.error ? (
        <ErrorState error={takesQ.error} onRetry={takesQ.reload} title="Couldn't load your takes" />
      ) : (tab === "songs" ? songsQ.loading : takesQ.loading || songsQ.loading) ? (
        <div className="grid grid-cols-2 gap-4 sm:grid-cols-3 lg:grid-cols-4">
          {[0, 1, 2, 3].map((i) => (
            <Skeleton key={i} className="aspect-square rounded-lg" />
          ))}
        </div>
      ) : tab === "songs" ? (
        shown.length === 0 ? (
          <EmptyState
            icon={<Music className="size-6" />}
            title={filter === "drafts" ? "No drafts" : filter === "duets" ? "No duets yet" : "No songs yet"}
            body="Turn a thought into a song in under a minute."
            action={<LinkButton href="/app/create">Create a song</LinkButton>}
          />
        ) : (
          <div className="grid grid-cols-2 gap-4 sm:grid-cols-3 lg:grid-cols-4">
            {shown.map((s) => (
              <Link key={s.id} href={songHref(s)} className="group">
                <div className="relative aspect-square overflow-hidden rounded-lg border border-line">
                  <SongCover song={s} size="fill" />
                  <div className="absolute top-2 left-2 flex gap-1.5">
                    {s.status !== "ready" && (
                      <span className="rounded-md bg-bg/90 px-1.5 py-0.5 text-[11px] font-medium text-warning">{s.status === "draft" ? "Draft" : "Generating"}</span>
                    )}
                  </div>
                </div>
                <p className="mt-2.5 truncate font-semibold transition-colors group-hover:text-accent">{s.title}</p>
                <p className="truncate text-xs text-muted">
                  {GENRE_LABEL[s.genre]} · <span className="font-mono tabular-nums">{songDuration(s)}</span>
                </p>
              </Link>
            ))}
          </div>
        )
      ) : takes.length === 0 ? (
        <EmptyState icon={<Music className="size-6" />} title="No takes yet" body="Open a song and press Start singing to record your first take." />
      ) : (
        <Card className="divide-y divide-line px-2">
          {takes.map((t) => {
            const s = songs.find((x) => x.id === t.songId);
            const score = t.score?.overall;
            return (
              <Link key={t.id} href={`/app/takes/${t.id}`} className="flex items-center gap-4 px-3 py-3 transition-colors duration-150 hover:bg-card-hover">
                {s ? <SongCover song={s} size="sm" /> : <span className="size-12 rounded-lg bg-elevated" />}
                <div className="min-w-0 flex-1">
                  <p className="truncate font-semibold">{s?.title ?? "Deleted song"}</p>
                  <p className="text-xs text-muted">
                    {CHOICE_LABEL[t.choice]} · {hydrated ? formatDate(t.createdAt) : ""} · <span className="font-mono tabular-nums">{Math.round(t.durationMs / 1000)} s</span>
                  </p>
                </div>
                {score != null && (
                  <span className="font-mono text-xl font-semibold tabular-nums" style={{ color: scoreColor(score) }}>
                    {score}
                  </span>
                )}
                <ChevronRight className="size-4 text-faint" />
              </Link>
            );
          })}
        </Card>
      )}
    </div>
  );
}
