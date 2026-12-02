import type { SingChoice, Song } from "@songmate/shared";

/** Furthest the studio moves the key, in semitones. */
export const MAX_SHIFT = 6;

/** `?transpose=` as a whole number of semitones, or undefined when it is missing or not a key we offer. */
export function parseShift(raw: string | undefined): number | undefined {
  if (!raw || !/^[+-]?\d+$/.test(raw.trim())) return undefined;
  const n = Number(raw);
  return Math.abs(n) <= MAX_SHIFT ? n + 0 : undefined;
}

/** Duets are sung as male, female or both; a solo song only as a whole. */
export function choicesFor(song: Pick<Song, "isDuet">): SingChoice[] {
  return song.isDuet ? ["male", "female", "both"] : ["solo"];
}

/** `?part=` for this song, or undefined to use the default. "solo" on a duet means every line. */
export function parseChoice(song: Pick<Song, "isDuet">, raw: string | undefined): SingChoice | undefined {
  if (!song.isDuet) return "solo";
  return raw === "male" || raw === "female" || raw === "both" ? raw : raw === "solo" ? "both" : undefined;
}

/** Lines that have a place in time. Lyrics without timing can be read, but not followed or looped. */
export const isTimed = (l: { startMs: number; endMs: number }) => l.endMs > l.startMs;

/** Never 0, so progress bars and the player always have an end. */
export function songLength(song: Pick<Song, "durationMs" | "lines">): number {
  return song.durationMs > 0 ? song.durationMs : song.lines.reduce((m, l) => Math.max(m, l.endMs), 0) || 5 * 60_000;
}

/** Sing again / practise: the same part in the same key as `take`. */
export function practiseQuery(lineId: string, tempo = 0.85) {
  return `&line=${encodeURIComponent(lineId)}&tempo=${tempo}`;
}

/** A take's key as a link parameter (takes from elsewhere may go further than the studio does). */
export function shiftInRange(n: number | undefined): number | undefined {
  return n === undefined ? undefined : Math.max(-MAX_SHIFT, Math.min(MAX_SHIFT, Math.round(n)));
}
