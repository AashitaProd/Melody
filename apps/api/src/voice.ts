import { classifyVoice, hzToMidi, midiToName } from './shared.ts';
import type { PitchSample, VoiceType } from './shared.ts';

export interface VoiceAnalysis {
  lowestMidi: number;
  highestMidi: number;
  comfortLowMidi: number;
  comfortHighMidi: number;
  voiceType: VoiceType;
  /** 0..100, how steady the held notes were (100 = no wobble). */
  stability: number;
  rangeSemitones: number;
  /** Note names for display, e.g. "A2". */
  notes: { lowest: string; highest: string; comfortLow: string; comfortHigh: string };
  /** How many held notes (stable segments) were used. */
  heldNotes: number;
  voicedMs: number;
}

export interface AnalyzeOptions {
  /** A note must be held at least this long to count (ignores blips, cracks, scoops). */
  minHoldMs?: number;
  /** Max pitch deviation from the segment's mean, in semitones, before a new segment starts. */
  toleranceSemitones?: number;
  /** The highest/lowest held note is dropped as an outlier when it is further than this (semitones) from the next one. Default 9 (octave errors are 12). */
  outlierGapSemitones?: number;
}

/** Frequencies outside this window are detector errors, not singing. */
const MIN_HZ = 60;
const MAX_HZ = 1400;

interface Segment {
  startMs: number;
  endMs: number;
  midis: number[];
}

const median = (xs: number[]) => {
  const s = [...xs].sort((a, b) => a - b);
  const m = s.length >> 1;
  return s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2;
};

export class NotEnoughVoiceError extends Error {}

/**
 * Turns raw pitch samples from the voice test into a range.
 * 1. Keep voiced samples within a human singing window.
 * 2. Split into "held notes": runs where pitch stays within ±tolerance of the run's mean and samples are contiguous.
 * 3. Drop runs shorter than minHoldMs (blips, cracks, slides).
 * 4. Drop an isolated top/bottom held note far from the rest (octave errors, coughs).
 * 5. Range = min/max of held-note medians; comfort range is inset a little (more at the top, where strain starts).
 */
export function analyzeVoice(samples: PitchSample[], opts: AnalyzeOptions = {}): VoiceAnalysis {
  const minHoldMs = opts.minHoldMs ?? 200;
  const tol = opts.toleranceSemitones ?? 0.75;
  const outlierGap = opts.outlierGapSemitones ?? 9;

  const sorted = [...samples].sort((a, b) => a.tMs - b.tMs);
  const dts: number[] = [];
  for (let i = 1; i < sorted.length; i++) dts.push(sorted[i].tMs - sorted[i - 1].tMs);
  const step = dts.length ? Math.max(1, median(dts)) : 10;
  const maxGap = Math.max(step * 3, 60);

  const segments: Segment[] = [];
  let cur: Segment | null = null;
  let curSum = 0;
  let voicedMs = 0;
  let prevT = -Infinity;

  for (const s of sorted) {
    const ok = s.hz != null && Number.isFinite(s.hz) && s.hz >= MIN_HZ && s.hz <= MAX_HZ;
    if (!ok) {
      cur = null;
      continue;
    }
    voicedMs += step;
    const m = hzToMidi(s.hz as number);
    if (cur && s.tMs - prevT <= maxGap && Math.abs(m - curSum / cur.midis.length) <= tol) {
      cur.midis.push(m);
      cur.endMs = s.tMs;
      curSum += m;
    } else {
      cur = { startMs: s.tMs, endMs: s.tMs, midis: [m] };
      curSum = m;
      segments.push(cur);
    }
    prevT = s.tMs;
  }

  // A segment's duration includes the last sample's own length.
  const held = segments.filter((g) => g.endMs - g.startMs + step >= minHoldMs);
  const pitches = held.map((g) => median(g.midis));

  // Trim isolated extremes (octave errors, coughs): only the top/bottom held note can be an
  // outlier, only when it's far from the next one, and never below two held notes.
  let keep = held.map((g, i) => ({ g, p: pitches[i] })).sort((a, b) => a.p - b.p);
  while (keep.length >= 3) {
    if (keep[keep.length - 1].p - keep[keep.length - 2].p > outlierGap) keep = keep.slice(0, -1);
    else if (keep[1].p - keep[0].p > outlierGap) keep = keep.slice(1);
    else break;
  }

  if (keep.length < 2) {
    throw new NotEnoughVoiceError(
      'Not enough steady singing was detected. Hold each note for at least half a second, from your lowest to your highest.',
    );
  }

  const lowestMidi = Math.round(Math.min(...keep.map((k) => k.p)));
  const highestMidi = Math.round(Math.max(...keep.map((k) => k.p)));
  const span = highestMidi - lowestMidi;
  const lowInset = span >= 6 ? Math.max(1, Math.round(span * 0.08)) : 0;
  const highInset = span >= 6 ? Math.max(1, Math.round(span * 0.12)) : 0;
  const comfortLowMidi = lowestMidi + lowInset;
  const comfortHighMidi = highestMidi - highInset;

  // Stability: average wobble (std-dev in cents) inside each held note.
  const wobble = keep.map(({ g }) => {
    const mean = g.midis.reduce((a, b) => a + b, 0) / g.midis.length;
    return Math.sqrt(g.midis.reduce((a, b) => a + (b - mean) ** 2, 0) / g.midis.length) * 100;
  });
  const stability = Math.round(Math.max(0, Math.min(100, 100 - wobble.reduce((a, b) => a + b, 0) / wobble.length)));

  return {
    lowestMidi,
    highestMidi,
    comfortLowMidi,
    comfortHighMidi,
    voiceType: classifyVoice(lowestMidi, highestMidi),
    stability,
    rangeSemitones: span,
    notes: {
      lowest: midiToName(lowestMidi),
      highest: midiToName(highestMidi),
      comfortLow: midiToName(comfortLowMidi),
      comfortHigh: midiToName(comfortHighMidi),
    },
    heldNotes: keep.length,
    voicedMs: Math.round(voicedMs),
  };
}
