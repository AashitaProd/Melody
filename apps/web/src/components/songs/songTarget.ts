import { isCatalog, songHref, songSubtitle } from "@/lib/songs";
import type { Song } from "@songmate/shared";

/** Where a song in a list opens: a found song to its versions, a draft to its lyrics, a song in the making to its progress. */
export function songTarget(song: Song): string {
  if (isCatalog(song)) return songHref(song);
  if (song.status === "draft") return `/app/songs/${song.id}/edit`;
  if (song.status === "generating") return `/app/songs/${song.id}/generating`;
  return songHref(song);
}

/** "Draft" or "Making…" for a song that can't be sung yet. */
export function statusLabel(song: Song): string | null {
  return song.status === "ready" ? null : song.status === "draft" ? "Draft" : "Making…";
}

/** The muted line under a title in a list: "Filmi ghazal · Duet". */
export function rowSubtitle(song: Song): string {
  return [songSubtitle(song), song.isDuet && "Duet"].filter(Boolean).join(" · ");
}

/** "just now", "5 min ago", "yesterday", "3 days ago", then "4 Nov". Browser only: it depends on the time now. */
export function relativeDate(iso: string): string {
  const d = new Date(iso);
  const min = Math.floor((Date.now() - d.getTime()) / 60_000);
  if (Number.isNaN(min)) return "";
  if (min < 1) return "just now";
  if (min < 60) return `${min}\u00a0min\u00a0ago`;
  const hours = Math.floor(min / 60);
  if (hours < 24) return `${hours}\u00a0h\u00a0ago`;
  const days = Math.floor(hours / 24);
  if (days === 1) return "yesterday";
  if (days < 7) return `${days}\u00a0days\u00a0ago`;
  return d.toLocaleDateString("en-GB", { day: "numeric", month: "short" });
}
