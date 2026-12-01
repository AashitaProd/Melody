import type { LyricLine, Part } from './shared.ts';

/** A time window during which one part's vocal track is open (audible). */
export interface Gate {
  startMs: number;
  endMs: number;
  /** Fade lengths to apply at the window edges so cuts don't click. */
  fadeInMs: number;
  fadeOutMs: number;
  /** Lyric lines covered by this window. */
  lineIds: string[];
}

export interface PartGates {
  male: Gate[];
  female: Gate[];
}

export interface GateOptions {
  /**
   * Length of the timeline the line timings refer to. When the vocal stem is
   * longer/shorter than that (e.g. our planned timings vs. the rendered song),
   * line times are scaled to the stem. Defaults to the stem duration (no scaling).
   */
  timelineDurationMs?: number;
  /** Open the gate a little before the line for the breath/pickup. */
  preRollMs?: number;
  /** Keep it open a little after the line for the note's decay. */
  postRollMs?: number;
  /** Same-part windows closer than this are merged into one (avoids choppy gating). */
  mergeGapMs?: number;
  fadeMs?: number;
}

const belongsTo = (part: Part, track: 'male' | 'female') => part === track || part === 'both';

/**
 * Per-part vocal split (PLAN.md §5 "How the duet split works", step 4).
 * Duet parts mostly alternate, so gating the single vocal stem by each line's time
 * window gives a usable male track and female track. "both" lines go to both tracks.
 *
 * Padding never reaches into a line that belongs only to the other part, so the
 * other singer doesn't bleed into the track. Result windows are sorted, non-overlapping
 * and clipped to [0, vocalDurationMs].
 */
export function computePartGates(lines: LyricLine[], vocalDurationMs: number, opts: GateOptions = {}): PartGates {
  const timeline = opts.timelineDurationMs ?? vocalDurationMs;
  const scale = timeline > 0 ? vocalDurationMs / timeline : 1;
  const pre = opts.preRollMs ?? 150;
  const post = opts.postRollMs ?? 250;
  const mergeGap = opts.mergeGapMs ?? 300;
  const fade = opts.fadeMs ?? 30;

  const timed = [...lines]
    .map((l) => ({ id: l.id, part: l.part, start: l.startMs * scale, end: l.endMs * scale }))
    .filter((l) => l.end > l.start)
    .sort((a, b) => a.start - b.start);

  const build = (track: 'male' | 'female'): Gate[] => {
    const foreign = timed.filter((l) => !belongsTo(l.part, track));
    const raw: Gate[] = [];
    for (const l of timed) {
      if (!belongsTo(l.part, track)) continue;
      const prevForeignEnd = Math.max(0, ...foreign.filter((f) => f.end <= l.start).map((f) => f.end));
      const nextForeignStart = Math.min(vocalDurationMs, ...foreign.filter((f) => f.start >= l.end).map((f) => f.start));
      const start = Math.max(0, prevForeignEnd, l.start - pre);
      const end = Math.min(vocalDurationMs, nextForeignStart, l.end + post);
      if (end <= start) continue;
      raw.push({ startMs: start, endMs: end, fadeInMs: fade, fadeOutMs: fade, lineIds: [l.id] });
    }
    const merged: Gate[] = [];
    for (const g of raw) {
      const last = merged.at(-1);
      // Merge only when no foreign line sits in the gap between the two windows.
      const foreignBetween = last && foreign.some((f) => f.start < g.startMs && f.end > last.endMs);
      if (last && g.startMs - last.endMs <= mergeGap && !foreignBetween) {
        last.endMs = Math.max(last.endMs, g.endMs);
        last.lineIds.push(...g.lineIds);
      } else {
        merged.push({ ...g, lineIds: [...g.lineIds] });
      }
    }
    return merged.map((g) => {
      const startMs = Math.round(g.startMs);
      const endMs = Math.round(g.endMs);
      const f = Math.min(fade, Math.floor((endMs - startMs) / 2));
      return { ...g, startMs, endMs, fadeInMs: f, fadeOutMs: f };
    });
  };

  return { male: build('male'), female: build('female') };
}

/** Gain (0..1) of a gated track at time t, including fades. Used by the mock renderer and handy for clients. */
export function gateGainAt(gates: Gate[], tMs: number): number {
  for (const g of gates) {
    if (tMs < g.startMs || tMs >= g.endMs) continue;
    if (g.fadeInMs > 0 && tMs < g.startMs + g.fadeInMs) return (tMs - g.startMs) / g.fadeInMs;
    if (g.fadeOutMs > 0 && tMs > g.endMs - g.fadeOutMs) return (g.endMs - tMs) / g.fadeOutMs;
    return 1;
  }
  return 0;
}
