import { test } from 'node:test';
import assert from 'node:assert/strict';
import { analyzeVoice, NotEnoughVoiceError } from '../src/voice.ts';
import { midiToHz } from '../src/shared.ts';
import type { PitchSample } from '../src/shared.ts';

/** Builds a sample stream: each entry holds `midi` for `ms` (10 ms per sample), with optional vibrato and silence between. */
function stream(parts: { midi: number | null; ms: number; wobble?: number }[]): PitchSample[] {
  const out: PitchSample[] = [];
  let t = 0;
  for (const p of parts) {
    for (let i = 0; i < p.ms / 10; i++) {
      const m = p.midi == null ? null : p.midi + (p.wobble ?? 0) * Math.sin(i / 3);
      out.push({ tMs: t, hz: m == null ? null : midiToHz(m) });
      t += 10;
    }
  }
  return out;
}

const gap = { midi: null, ms: 200 };

test('finds the stable range of a slide of held notes', () => {
  const notes = [48, 50, 52, 55, 57, 60, 62, 64, 65];
  const a = analyzeVoice(stream(notes.flatMap((m) => [{ midi: m, ms: 600 }, gap])));
  assert.equal(a.lowestMidi, 48);
  assert.equal(a.highestMidi, 65);
  assert.equal(a.rangeSemitones, 17);
  assert.ok(a.comfortLowMidi > 48 && a.comfortHighMidi < 65, 'comfort range is inset');
  assert.ok(a.comfortHighMidi - a.comfortLowMidi >= 12);
  assert.equal(a.heldNotes, notes.length);
  assert.ok(a.stability >= 95, `steady notes should be stable, got ${a.stability}`);
  assert.equal(a.notes.lowest, 'C3');
  assert.ok(['baritone', 'tenor'].includes(a.voiceType));
});

test('ignores short blips, cracks and detector errors', () => {
  const s = stream([
    { midi: 50, ms: 600 },
    { midi: 80, ms: 80 }, // voice crack, too short to count
    { midi: 55, ms: 600 },
    gap,
    { midi: 40, ms: 50 }, // low blip
    { midi: 60, ms: 600 },
  ]);
  s.push({ tMs: 5000, hz: 30 }, { tMs: 5010, hz: 3000 }, { tMs: 5020, hz: Number.NaN }); // out of window
  const a = analyzeVoice(s);
  assert.equal(a.lowestMidi, 50);
  assert.equal(a.highestMidi, 60);
});

test('drops an isolated held outlier (e.g. octave error)', () => {
  const a = analyzeVoice(
    stream([
      { midi: 52, ms: 500 },
      gap,
      { midi: 55, ms: 500 },
      gap,
      { midi: 57, ms: 500 },
      gap,
      { midi: 76, ms: 400 }, // 19 semitones above everything else
    ]),
  );
  assert.equal(a.highestMidi, 57);
  assert.equal(a.heldNotes, 3);
  // A low outlier is trimmed the same way, but notes spaced a fifth apart are kept.
  const b = analyzeVoice(stream([{ midi: 33, ms: 400 }, gap, { midi: 48, ms: 500 }, gap, { midi: 55, ms: 500 }, gap, { midi: 62, ms: 500 }]));
  assert.deepEqual([b.lowestMidi, b.highestMidi, b.heldNotes], [48, 62, 3]);
});

test('wobbly notes lower stability', () => {
  const steady = analyzeVoice(stream([{ midi: 50, ms: 600 }, gap, { midi: 60, ms: 600 }]));
  const wobbly = analyzeVoice(stream([{ midi: 50, ms: 600, wobble: 0.4 }, gap, { midi: 60, ms: 600, wobble: 0.4 }]));
  assert.ok(wobbly.stability < steady.stability - 15, `${wobbly.stability} vs ${steady.stability}`);
});

test('throws NotEnoughVoiceError when nothing is held', () => {
  assert.throws(() => analyzeVoice(stream([{ midi: 50, ms: 100 }, gap, { midi: null, ms: 1000 }])), NotEnoughVoiceError);
  assert.throws(() => analyzeVoice([]), NotEnoughVoiceError);
});

test('unsorted input gives the same result', () => {
  const s = stream([{ midi: 50, ms: 500 }, gap, { midi: 55, ms: 500 }, gap, { midi: 59, ms: 500 }, gap, { midi: 64, ms: 500 }]);
  const shuffled = [...s].sort(() => Math.random() - 0.5);
  assert.deepEqual(analyzeVoice(shuffled), analyzeVoice(s));
});
