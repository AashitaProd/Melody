import { test } from 'node:test';
import assert from 'node:assert/strict';
import { syllableCount, wordProgress, wordTimings } from './words.ts';
import { mockSongs } from './mock.ts';

const note = (midi: number, startMs: number, durMs: number) => ({ midi, startMs, durMs });
const line = (text: string, startMs: number, endMs: number, notes: ReturnType<typeof note>[] = []) => ({ text, startMs, endMs, notes });

test('syllables in Latin script', () => {
  assert.equal(syllableCount('rang'), 1);
  assert.equal(syllableCount('hazaaron'), 3);
  assert.equal(syllableCount('Pehla'), 2);
  // No vowel still takes time to sing.
  assert.equal(syllableCount('hmm'), 1);
  assert.equal(syllableCount('...'), 1);
});

test('syllables in Hindi and Punjabi script', () => {
  assert.equal(syllableCount('दिल'), 1);
  assert.equal(syllableCount('पहला'), 3);
  // A joined consonant has no vowel of its own, and a bare last consonant is silent.
  assert.equal(syllableCount('प्यार'), 1);
  assert.equal(syllableCount('ਦਿਲ'), 1);
});

test('no words or no time gives no timings', () => {
  assert.deepEqual(wordTimings(line('', 0, 1000)), []);
  assert.deepEqual(wordTimings(line('   ', 0, 1000)), []);
  assert.deepEqual(wordTimings(line('hello', 500, 500)), []);
});

test('one note per word: each word starts on its note', () => {
  const w = wordTimings(line('ek do teen', 1000, 2500, [note(60, 1000, 500), note(62, 1500, 500), note(64, 2000, 500)]));
  assert.deepEqual(w.map((x) => x.text), ['ek', 'do', 'teen']);
  assert.deepEqual(w.map((x) => x.startMs), [1000, 1500, 2000]);
  assert.deepEqual(w.map((x) => x.endMs), [1500, 2000, 2500]);
  assert.deepEqual(w.map((x) => x.midi), [60, 62, 64]);
});

test('the first word waits for the first note', () => {
  const w = wordTimings(line('rang ke', 1000, 4000, [note(60, 1800, 600), note(62, 2400, 600)]));
  assert.equal(w[0].startMs, 1800);
  assert.equal(w[1].endMs, 3000);
});

test('notes out of order or past the line are handled', () => {
  const w = wordTimings(line('ek do', 1000, 2000, [note(62, 1500, 900), note(60, 700, 800)]));
  assert.equal(w[0].startMs, 1000);
  assert.equal(w[0].midi, 60);
  assert.equal(w[1].startMs, 1500);
  assert.equal(w[1].endMs, 2000);
});

test('a line without notes shares its time and has no pitch', () => {
  const w = wordTimings(line('ek do teen', 0, 3200));
  assert.equal(w[0].startMs, 0);
  assert.equal(w[2].endMs, 3000);
  assert.ok(w.every((x) => x.midi === null));
  // The last word is held longest.
  assert.ok(w[2].endMs - w[2].startMs > w[0].endMs - w[0].startMs);
});

test('words stay in order, never overlap and keep a readable length', () => {
  // Many words on one short note is the hardest case.
  const crowded = line('a b c d e f g h', 0, 400, [note(60, 0, 300)]);
  const lines = [crowded, ...mockSongs.flatMap((s) => s.lines)];
  for (const l of lines) {
    const w = wordTimings(l);
    assert.equal(w.map((x) => x.text).join(' '), l.text.split(/\s+/).filter(Boolean).join(' '));
    for (const [i, x] of w.entries()) {
      assert.ok(x.endMs - x.startMs >= 80, `${l.text}: "${x.text}" is too short`);
      if (i) assert.equal(x.startMs, w[i - 1].endMs, `${l.text}: gap or overlap before "${x.text}"`);
    }
  }
});

test('progress through a line', () => {
  const w = wordTimings(line('ek do', 1000, 2000, [note(60, 1000, 500), note(62, 1500, 500)]));
  assert.deepEqual(wordProgress([], 0), { index: -1, frac: 0 });
  assert.deepEqual(wordProgress(w, 999), { index: -1, frac: 0 });
  assert.deepEqual(wordProgress(w, 1000), { index: 0, frac: 0 });
  assert.deepEqual(wordProgress(w, 1250), { index: 0, frac: 0.5 });
  assert.deepEqual(wordProgress(w, 1500), { index: 1, frac: 0 });
  assert.deepEqual(wordProgress(w, 9999), { index: 1, frac: 1 });
});

test('measured word times are used as they are', () => {
  const w = wordTimings({ ...line('ek do teen', 1000, 4000, [note(60, 1000, 900), note(64, 2100, 1500)]), words: [{ startMs: 1000, endMs: 1600 }, { startMs: 2100, endMs: 2600 }, { startMs: 2700, endMs: 3500 }] });
  assert.deepEqual(w.map((x) => [x.startMs, x.endMs]), [[1000, 1600], [2100, 2600], [2700, 3500]]);
  // The pitch is still the note being sung as the word starts.
  assert.deepEqual(w.map((x) => x.midi), [60, 64, 64]);
});

test('measured word times stay inside the line, in order', () => {
  const w = wordTimings({ ...line('ek do teen', 1000, 2000), words: [{ startMs: 500, endMs: 1200 }, { startMs: 900, endMs: 5000 }, { startMs: 4000, endMs: 4500 }] });
  assert.equal(w[0].startMs, 1000);
  assert.ok(w[1].startMs >= w[0].startMs + 80 && w[2].startMs >= w[1].startMs + 80);
  assert.ok(w.every((x) => x.endMs > x.startMs && x.endMs <= 2000));
});

test('measured word times that do not fit the words are not used', () => {
  // The line was edited after it was timed: the estimate from the notes is used.
  const plain = wordTimings(line('ek do teen', 1000, 2500, [note(60, 1000, 500), note(62, 1500, 500), note(64, 2000, 500)]));
  const stale = wordTimings({ ...line('ek do teen', 1000, 2500, [note(60, 1000, 500), note(62, 1500, 500), note(64, 2000, 500)]), words: [{ startMs: 1000, endMs: 1100 }] });
  assert.deepEqual(stale, plain);
});
