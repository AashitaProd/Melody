import { test } from 'node:test';
import assert from 'node:assert/strict';
import { heardSongMs, outputDelaySec } from './playback.ts';
import { wordProgress, wordTimings } from './words.ts';

test('output delay: base + output latency, where the browser reports them', () => {
  assert.ok(Math.abs(outputDelaySec({ baseLatency: 0.01, outputLatency: 0.2 }) - 0.21) < 1e-9);
  // Safari: no outputLatency.
  assert.equal(outputDelaySec({ baseLatency: 0.005 }), 0.005);
  assert.equal(outputDelaySec({}), 0);
  assert.equal(outputDelaySec({ baseLatency: Number.NaN, outputLatency: -1 }), 0);
  assert.equal(outputDelaySec({ outputLatency: 30 }), 1);
});

test('heard position: the song as it comes out of the speakers, not as it is rendered', () => {
  const at = (nowSec: number, delaySec = 0, tempo = 1) => heardSongMs({ songStartMs: 10_000, startSec: 2, nowSec, delaySec, tempo });
  assert.equal(at(3), 11_000);
  // 200 ms of Bluetooth delay: what is rendered at 3 s is heard at 3.2 s.
  assert.equal(at(3, 0.2), 10_800);
  assert.equal(at(3.2, 0.2), 11_000);
  // Nothing heard yet: the start, never earlier.
  assert.equal(at(2.1, 0.2), 10_000);
  assert.equal(at(1), 10_000);
});

test('heard position at another speed: song time scales by the tempo', () => {
  // Slowed to 0.75: one wall-clock second plays 750 ms of song.
  assert.equal(heardSongMs({ songStartMs: 0, startSec: 0, nowSec: 1, delaySec: 0, tempo: 0.75 }), 750);
  assert.equal(heardSongMs({ songStartMs: 4000, startSec: 1, nowSec: 3, delaySec: 0, tempo: 1.25 }), 6500);
  // The delay is wall-clock time, scaled like the rest.
  assert.equal(heardSongMs({ songStartMs: 0, startSec: 0, nowSec: 1.2, delaySec: 0.2, tempo: 0.75 }), 750);
});

test('slowed down, a measured word lights when its sound is heard', () => {
  const words = wordTimings({ text: 'tum hi ho', startMs: 5000, endMs: 7000, notes: [], words: [{ startMs: 5000, endMs: 5400 }, { startMs: 5600, endMs: 6000 }, { startMs: 6200, endMs: 6900 }] });
  // Played from song 4 s at 0.8× through 150 ms of output delay: "hi" (song 5.6 s) is heard
  // (5600 - 4000) / 0.8 = 2000 ms after the start, plus the delay.
  const pos = (wallSec: number) => heardSongMs({ songStartMs: 4000, startSec: 0, nowSec: wallSec, delaySec: 0.15, tempo: 0.8 });
  assert.equal(wordProgress(words, pos(2.149)).index, 0);
  assert.equal(wordProgress(words, pos(2.15)).index, 1);
});
