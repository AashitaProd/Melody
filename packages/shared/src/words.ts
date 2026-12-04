import type { LineWord, LyricLine } from './types.ts';

/**
 * When each word of a line is sung. Songs timed since word timing store it per word (`line.words`,
 * measured from the vocal); for the others it is an estimate: the line's sung time (its notes) is
 * shared out by syllables, and a word starts on a note when one starts close to the estimate.
 */
export interface WordTiming {
  text: string;
  startMs: number;
  endMs: number;
  /** Pitch to show the word at: the note being sung as the word starts (null: the line has no notes). */
  midi: number | null;
}

/** A note start this close to the estimate is taken as the word's start. */
const SNAP_MS = 260;
const MIN_WORD_MS = 80;

/** Rough number of sung syllables: vowel groups in Latin script, letters that carry a vowel in Indic scripts. */
export function syllableCount(word: string): number {
  let n = 0;
  for (const g of word.toLowerCase().normalize('NFD').match(/[aeiouỹ]+/g) ?? []) n += g.length > 3 ? 2 : 1;
  // Consonants and independent vowels; a consonant joined to the next one (virama) has no vowel of its own.
  const indic = word.normalize('NFC').match(/[ऄ-हक़-ॡਅ-ਹਖ਼-ਫ਼](?![़਼]?[्੍])/g) ?? [];
  // A word's last bare consonant is silent ("प्यार" is one long syllable and a light one).
  n += indic.length > 1 && /[क-हक़-य़ਕ-ਹ]$/.test(word.replace(/[^\p{L}\p{M}]/gu, '')) ? indic.length - 1 : indic.length;
  return Math.max(1, n);
}

/** The words of a line with their times, in order: as measured when the line has them, else estimated from its first note to its end. */
export function wordTimings(line: Pick<LyricLine, 'text' | 'startMs' | 'endMs' | 'notes' | 'words'>): WordTiming[] {
  const words = line.text.split(/\s+/).filter(Boolean);
  if (!words.length || line.endMs <= line.startMs) return [];
  const notes = line.notes
    .map((n) => ({ midi: n.midi, a: Math.max(line.startMs, n.startMs), b: Math.min(line.endMs, n.startMs + n.durMs) }))
    .filter((n) => n.b > n.a)
    .sort((x, y) => x.a - y.a);
  const pitchAt = (ms: number) => {
    const under = notes.find((n) => n.b > ms) ?? notes[notes.length - 1];
    return under ? under.midi : null;
  };
  if (line.words?.length === words.length) return measured(words, line.words, line, pitchAt);
  const spans = notes.length ? notes : [{ midi: 0, a: line.startMs, b: Math.max(line.startMs + 1, line.endMs - 200) }];

  // The last syllable of a line is usually held, so it gets more than its share of the time.
  const weights = words.map(syllableCount);
  const HOLD = 0.6;
  weights[weights.length - 1] += HOLD;
  const total = weights.reduce((x, y) => x + y, 0);
  const sung = spans.reduce((s, n) => s + (n.b - n.a), 0);
  const at = (frac: number): number => {
    let left = frac * sung;
    for (const n of spans) {
      if (left < n.b - n.a) return n.a + left;
      left -= n.b - n.a;
    }
    return spans[spans.length - 1].b;
  };

  const starts: number[] = [];
  let acc = 0;
  for (let i = 0; i < words.length; i++) {
    const est = at(acc / total);
    acc += weights[i];
    const prev = starts[i - 1];
    let start = i === 0 ? spans[0].a : est;
    if (i > 0) {
      const near = spans.filter((n) => Math.abs(n.a - est) <= SNAP_MS && n.a > prev + MIN_WORD_MS);
      if (near.length) start = near.reduce((x, y) => (Math.abs(y.a - est) < Math.abs(x.a - est) ? y : x)).a;
      start = Math.max(start, prev + MIN_WORD_MS);
    }
    starts.push(Math.round(start));
  }
  const end = Math.max(starts[starts.length - 1] + MIN_WORD_MS, Math.round(spans[spans.length - 1].b));
  return words.map((text, i) => {
    const startMs = starts[i];
    const endMs = i + 1 < words.length ? starts[i + 1] : end;
    return { text, startMs, endMs, midi: pitchAt(startMs) };
  });
}

/** Measured word times, kept inside the line and in order, each at least MIN_WORD_MS long. */
function measured(words: string[], times: LineWord[], line: Pick<LyricLine, 'startMs' | 'endMs'>, pitchAt: (ms: number) => number | null): WordTiming[] {
  const n = words.length;
  const starts: number[] = [];
  for (let i = 0; i < n; i++) {
    const lo = i ? starts[i - 1] + MIN_WORD_MS : line.startMs;
    const hi = Math.max(lo, line.endMs - (n - i) * MIN_WORD_MS);
    starts.push(Math.round(Math.min(hi, Math.max(lo, times[i].startMs))));
  }
  return words.map((text, i) => {
    const startMs = starts[i];
    const next = i + 1 < n ? starts[i + 1] : line.endMs;
    // A word ends when it is sung out, or when the next begins.
    const endMs = Math.round(Math.max(startMs + Math.min(MIN_WORD_MS, next - startMs), Math.min(next, times[i].endMs)));
    return { text, startMs, endMs, midi: pitchAt(startMs) };
  });
}

/** How far through its words a line is, as [words finished, 0..1 through the current one]. */
export function wordProgress(words: WordTiming[], ms: number): { index: number; frac: number } {
  if (!words.length || ms < words[0].startMs) return { index: -1, frac: 0 };
  let i = words.length - 1;
  while (i > 0 && ms < words[i].startMs) i--;
  const w = words[i];
  return { index: i, frac: Math.max(0, Math.min(1, (ms - w.startMs) / Math.max(1, w.endMs - w.startMs))) };
}
