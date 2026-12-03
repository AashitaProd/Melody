"use client";

import { Music, Plus } from "lucide-react";
import { useSongs } from "@/lib/data";
import { ErrorState } from "@/components/ApiState";
import { ListGroup, ListSkeleton, SongRow } from "@/components/songs/SongRows";
import { EmptyState, LinkButton } from "@/components/ui";

/** Where song search is off: the songs in the library that can be sung now, and a way to make one. */
export function SongsToSing() {
  const songs = useSongs();
  if (songs.error) return <ErrorState error={songs.error} onRetry={songs.reload} title="Couldn't load your songs" />;
  if (songs.loading) return <ListSkeleton />;

  const ready = (songs.data ?? []).filter((s) => s.status === "ready");
  const create = (
    <LinkButton href="/app/create" variant={ready.length ? "secondary" : "primary"}>
      <Plus className="size-5" aria-hidden /> Create a song
    </LinkButton>
  );
  if (!ready.length) return <EmptyState icon={<Music className="size-6" />} title="No songs to sing yet" body="Make one from a thought or a feeling. A sentence is enough." action={create} />;
  return (
    <section>
      <h2 className="mb-3 text-xl font-semibold tracking-tight">Ready to sing</h2>
      <ListGroup>
        {ready.map((s) => (
          <SongRow key={s.id} song={s} />
        ))}
      </ListGroup>
      <div className="mt-5 flex flex-wrap items-center justify-between gap-3">
        <p className="text-muted">Want something else?</p>
        {create}
      </div>
    </section>
  );
}
