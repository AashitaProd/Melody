/** Ideas people write on the Create screen: the saved shape, and when a new text is a new idea. */

/** A saved idea. `form` belongs to the client that wrote it; the server only stores it. */
export interface Idea {
  id: string;
  form: Record<string, unknown>;
  /** The song made from it. */
  songId: string | null;
  createdAt: string;
  updatedAt: string;
}

/** Follows the text of one idea while it is edited. */
export interface IdeaTrack {
  id: string;
  /** The text as it is now. */
  text: string;
  /** The fullest text since the last pause: what is kept when the text is wiped. */
  peak: string;
  /** When the text last changed. */
  at: number;
  /** The idea this one was wiped from, so undoing goes back to it. */
  base: { id: string; text: string } | null;
}

/** A text left alone this long is finished: what was deleted before that was meant to go. */
export const IDEA_PAUSE_MS = 3000;
/** Shorter texts only count as wiped when nothing is left of them. */
const SHORT = 12;

export const newTrack = (id: string, text = '', at = 0): IdeaTrack => ({ id, text: text.trim(), peak: text.trim(), at, base: null });

/** True when hardly anything of `from` is left at the start and end of `to`: another text was put in its place. */
function replaced(from: string, to: string): boolean {
  if (from.length < SHORT) return false;
  const max = Math.min(from.length, to.length);
  let a = 0;
  while (a < max && from[a] === to[a]) a++;
  let b = 0;
  while (b < max - a && from[from.length - 1 - b] === to[to.length - 1 - b]) b++;
  return (a + b) * 4 < from.length && !to.includes(from);
}

/**
 * The text changed. Wiping it (or most of it), or pasting another text over it, starts a new idea: `keep` then says what the old one
 * has to be saved as. `leftover` means the text is only a piece of the idea just wiped, so there is
 * nothing new to save yet.
 */
export function trackText(track: IdeaTrack, text: string, at: number, newId: () => string): { track: IdeaTrack; keep?: { id: string; text: string }; leftover: boolean } {
  const t = text.trim();
  if (track.base && t === track.base.text) return { track: newTrack(track.base.id, t, at), leftover: false };
  if (track.base && !track.peak && track.base.text.includes(t)) return { track: { ...track, text: t, peak: '', at }, leftover: true };
  const peak = at - track.at > IDEA_PAUSE_MS ? track.text : track.peak;
  if (peak && t.length * 2 < peak.length && (!t || peak.length >= SHORT)) {
    const keep = { id: track.id, text: peak };
    return { track: { id: newId(), text: t, peak: peak.includes(t) ? '' : t, at, base: keep }, keep, leftover: peak.includes(t) };
  }
  if (peak && t && replaced(track.text, t)) {
    const keep = { id: track.id, text: track.text };
    return { track: { id: newId(), text: t, peak: t, at, base: keep }, keep, leftover: false };
  }
  return { track: { ...track, text: t, peak: t.length >= peak.length ? t : peak, at }, leftover: false };
}
