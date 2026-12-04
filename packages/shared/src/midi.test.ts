import { test } from 'node:test';
import assert from 'node:assert/strict';
import { MidiError, quantize, readMidi, writeMidi } from './midi.ts';

const notes = [
  { midi: 60, startMs: 0, durMs: 500, velocity: 90 },
  { midi: 64, startMs: 0, durMs: 250, velocity: 1 },
  { midi: 60, startMs: 500, durMs: 1000, velocity: 127 },
  { midi: 127, startMs: 123_456, durMs: 40, velocity: 64 },
];
const near = (a: number, b: number) => assert.ok(Math.abs(a - b) <= 2, `${a} vs ${b}`);

test('notes survive writing and reading', () => {
  for (const bpm of [60, 97.3, 120, 200]) {
    const back = readMidi(writeMidi({ bpm, notes }));
    near(back.bpm, bpm);
    assert.deepEqual(back.notes.map((n) => [n.midi, n.velocity]), notes.map((n) => [n.midi, n.velocity]));
    back.notes.forEach((n, i) => {
      near(n.startMs, notes[i].startMs);
      near(n.durMs, notes[i].durMs);
    });
  }
  assert.deepEqual(readMidi(writeMidi({ bpm: 120, notes: [] })).notes, []);
});

test('overlapping notes of one pitch are cut at the next one', () => {
  const back = readMidi(writeMidi({ bpm: 120, notes: [{ midi: 60, startMs: 0, durMs: 1000, velocity: 80 }, { midi: 60, startMs: 400, durMs: 300, velocity: 80 }] }));
  assert.deepEqual(back.notes.map((n) => [n.startMs, n.durMs]), [[0, 400], [400, 300]]);
});

const file = (division: number[], ...tracks: number[][]) =>
  Uint8Array.from([0x4d, 0x54, 0x68, 0x64, 0, 0, 0, 6, 0, 1, 0, tracks.length, ...division, ...tracks.flatMap((t) => [0x4d, 0x54, 0x72, 0x6b, 0, 0, 0, t.length, ...t])]);

test('other programs’ files: tempo changes in another track, running status, note-on 0, drums, sysex', () => {
  const tempoTrack = [0, 0xff, 0x51, 3, 0x07, 0xa1, 0x20, 96, 0xff, 0x51, 3, 0x0f, 0x42, 0x40, 0, 0xff, 0x2f, 0];
  const track = [
    0, 0xf0, 2, 1, 0xf7, // sysex
    0, 0xc0, 5, // program change
    0, 0x99, 36, 100, // a drum
    0, 0x90, 60, 100, 96, 60, 0, // one beat, then off as note-on 0 with running status
    0, 62, 90, 96, 0x80, 62, 0,
    0, 0xff, 0x2f, 0,
  ];
  const d = readMidi(file([0, 96], tempoTrack, track));
  assert.equal(d.bpm, 120);
  assert.deepEqual(d.notes.map((n) => [n.midi, n.startMs, n.durMs]), [[60, 0, 500], [62, 500, 1000]]);
});

test('film-frame timing', () => {
  const d = readMidi(file([256 - 25, 40], [0, 0x90, 60, 100, 0x87, 0x68, 0x80, 60, 0, 0, 0xff, 0x2f, 0]));
  assert.deepEqual(d.notes.map((n) => [n.startMs, n.durMs]), [[0, 1000]]);
});

test('damaged files are refused, never read past the end', () => {
  const good = writeMidi({ bpm: 120, notes });
  assert.throws(() => readMidi(new Uint8Array(0)), MidiError);
  assert.throws(() => readMidi(new TextEncoder().encode('not a midi file at all')), MidiError);
  for (let cut = 1; cut < good.length; cut++) {
    try {
      readMidi(good.slice(0, cut));
    } catch (err) {
      assert.ok(err instanceof MidiError, `cut at ${cut}: ${err}`);
    }
  }
  // Any single broken byte: still notes or a MidiError.
  for (let i = 0; i < good.length; i++) {
    const bad = good.slice();
    bad[i] ^= 0xff;
    try {
      readMidi(bad);
    } catch (err) {
      assert.ok(err instanceof MidiError, `byte ${i}: ${err}`);
    }
  }
});

test('quantize snaps to the grid', () => {
  assert.deepEqual(quantize([{ midi: 60, startMs: 130, durMs: 20, velocity: 80 }], 120, 4), [{ midi: 60, startMs: 125, durMs: 125, velocity: 80 }]);
});

test('saving a file again changes nothing', () => {
  const notes = Array.from({ length: 300 }, (_, i) => ({ midi: 40 + (i % 40), startMs: i * 167 + (i % 7), durMs: 93 + (i % 60), velocity: 80 }));
  for (const bpm of [67, 96, 120, 133.33]) {
    const once = readMidi(writeMidi({ bpm, notes }));
    assert.deepEqual(readMidi(writeMidi(once)).notes, once.notes);
  }
});
