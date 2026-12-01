"use client";

import type { ReactNode } from "react";
import { Music } from "lucide-react";
import type { Song } from "@songmate/shared";
import { isApiError } from "@/lib/api";
import { useSongQuery } from "@/lib/data";
import { ErrorState } from "./ApiState";
import { EmptyState, LinkButton, PageSkeleton } from "./ui";

/** Loads a song from the API, with loading, not-found and error states. */
export function WithSong({ id, children }: { id: string; children: (song: Song) => ReactNode }) {
  const { data: song, error, reload } = useSongQuery(id);
  if (song) return <>{children(song)}</>;
  if (isApiError(error, "not_found"))
    return (
      <EmptyState
        icon={<Music className="size-6" />}
        title="Song not found"
        body="It may have been deleted, or it belongs to another account."
        action={<LinkButton href="/app/library">Go to library</LinkButton>}
      />
    );
  if (error) return <ErrorState error={error} onRetry={reload} title="Couldn't load this song" />;
  return <PageSkeleton />;
}
