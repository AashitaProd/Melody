import type { VoiceType } from './types.ts';

const NOTE_NAMES = ['C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'];

export const A4_HZ = 440;
export const A4_MIDI = 69;

export function hzToMidi(hz: number): number {
  return A4_MIDI + 12 * Math.log2(hz / A4_HZ);
}

export function midiToHz(midi: number): number {
  return A4_HZ * Math.pow(2, (midi - A4_MIDI) / 12);
}

/** e.g. 60 -> "C4" */
export function midiToName(midi: number): string {
  const m = Math.round(midi);
  return `${NOTE_NAMES[((m % 12) + 12) % 12]}${Math.floor(m / 12) - 1}`;
}

export function hzToName(hz: number): string {
  return midiToName(hzToMidi(hz));
}

/** Cents between a sung frequency and a target midi note (+ = sharp). */
export function centsOff(hz: number, targetMidi: number): number {
  return Math.round((hzToMidi(hz) - targetMidi) * 100);
}

/** Typical comfortable ranges (midi) for each voice type. */
export const VOICE_TYPE_RANGES: Record<VoiceType, { low: number; high: number; label: string }> = {
  bass: { low: 40, high: 64, label: 'Bass' }, // E2–E4
  baritone: { low: 45, high: 67, label: 'Baritone' }, // A2–G4
  tenor: { low: 48, high: 72, label: 'Tenor' }, // C3–C5
  alto: { low: 53, high: 77, label: 'Alto' }, // F3–F5
  mezzo: { low: 57, high: 81, label: 'Mezzo-soprano' }, // A3–A5
  soprano: { low: 60, high: 84, label: 'Soprano' }, // C4–C6
};

/** Picks the voice type whose range best overlaps the measured range. */
export function classifyVoice(lowMidi: number, highMidi: number): VoiceType {
  let best: VoiceType = 'tenor';
  let bestScore = -Infinity;
  for (const [type, r] of Object.entries(VOICE_TYPE_RANGES) as [VoiceType, { low: number; high: number }][]) {
    const overlap = Math.min(highMidi, r.high) - Math.max(lowMidi, r.low);
    const centreDist = Math.abs((lowMidi + highMidi) / 2 - (r.low + r.high) / 2);
    const score = overlap - centreDist * 0.5;
    if (score > bestScore) {
      bestScore = score;
      best = type;
    }
  }
  return best;
}

export function rangeOf(midis: number[]): { low: number; high: number } {
  return { low: Math.min(...midis), high: Math.max(...midis) };
}

/**
 * How many semitones to transpose a melody so it sits inside the singer's
 * comfortable range. Returns a value in [-12, 12]; 0 if already fine.
 */
export function bestTranspose(
  melodyLow: number,
  melodyHigh: number,
  comfortLow: number,
  comfortHigh: number,
): number {
  const melodyCentre = (melodyLow + melodyHigh) / 2;
  const comfortCentre = (comfortLow + comfortHigh) / 2;
  const shift = Math.round(comfortCentre - melodyCentre);
  return Math.max(-12, Math.min(12, shift));
}

/** Transposes a key name like "G major" by n semitones. */
export function transposeKey(key: string, semitones: number): string {
  const [root, ...rest] = key.split(' ');
  const idx = NOTE_NAMES.indexOf(root);
  if (idx < 0) return key;
  const next = NOTE_NAMES[(((idx + semitones) % 12) + 12) % 12];
  return [next, ...rest].join(' ');
}

export function formatMs(ms: number): string {
  const s = Math.max(0, Math.floor(ms / 1000));
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
}
