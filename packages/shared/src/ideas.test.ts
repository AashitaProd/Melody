import { test } from 'node:test';
import assert from 'node:assert/strict';
import { newTrack, trackText, type IdeaTrack } from './ideas.ts';

/** Plays texts one after another (100 ms apart, or [text, ms after the previous]). */
function play(texts: (string | [string, number])[]) {
  let n = 0;
  let at = 0;
  let track: IdeaTrack = newTrack('a');
  const kept: { id: string; text: string }[] = [];
  let leftover = false;
  for (const x of texts) {
    const [text, gap] = typeof x === 'string' ? [x, 100] : x;
    at += gap;
    const r = trackText(track, text, at, () => `new${++n}`);
    track = r.track;
    leftover = r.leftover;
    if (r.keep) kept.push(r.keep);
  }
  return { track, kept, leftover };
}
const typed = (s: string) => Array.from({ length: s.length }, (_, i) => s.slice(0, i + 1));
const erased = (s: string, to = 0) => Array.from({ length: s.length - to }, (_, i) => s.slice(0, s.length - i - 1));
const STORY = 'We met on a rainy evening in Mumbai';

test('typing and small corrections stay one idea', () => {
  const r = play([...typed(STORY), ...erased(STORY, 25), ...typed(STORY).slice(25)]);
  assert.deepEqual([r.track.id, r.kept, r.leftover], ['a', [], false]);
});

test('typing a name and fixing it does not leave a copy behind', () => {
  assert.deepEqual(play([...typed('kirtika'), 'kirt', 'kir', 'kirti']).kept, []);
});

test('clearing the box keeps the idea as it was, once', () => {
  for (const wipe of [[''], erased(STORY)]) {
    const r = play([...typed(STORY), ...wipe]);
    assert.deepEqual(r.kept, [{ id: 'a', text: STORY }]);
    assert.equal(r.track.id, 'new1');
    assert.equal(r.leftover, true);
  }
  assert.deepEqual(play([...typed('kirtika'), '']).kept, [{ id: 'a', text: 'kirtika' }]);
});

test('selecting everything and typing over it starts a new idea', () => {
  const r = play([...typed(STORY), ...typed('Chai')]);
  assert.deepEqual(r.kept, [{ id: 'a', text: STORY }]);
  assert.deepEqual([r.track.id, r.track.text, r.leftover], ['new1', 'Chai', false]);
});

test('undoing a wipe goes back to the same idea', () => {
  const r = play([...typed(STORY), '', STORY]);
  assert.deepEqual([r.track.id, r.leftover], ['a', false]);
});

test('text deleted before a pause was meant to go', () => {
  const r = play([...typed(STORY), STORY.slice(0, 20), ['', 5000]]);
  assert.deepEqual(r.kept, [{ id: 'a', text: STORY.slice(0, 20).trim() }]);
});

test('a new idea after a wipe is kept too when it is wiped', () => {
  const r = play([...typed(STORY), '', ...typed('A long drive home'), '']);
  assert.deepEqual(r.kept, [{ id: 'a', text: STORY }, { id: 'new1', text: 'A long drive home' }]);
  assert.equal(r.track.id, 'new2');
});

test('pasting another text over the idea keeps the old one', () => {
  const other = 'Late-night drives with you and old songs on the radio';
  const r = play([...typed(STORY), other]);
  assert.deepEqual(r.kept, [{ id: 'a', text: STORY }]);
  assert.deepEqual([r.track.id, r.track.text, r.leftover], ['new1', other, false]);
  assert.equal(play([...typed(STORY), other, STORY]).track.id, 'a'); // undo
  assert.deepEqual(play([...typed(STORY), `Before. ${STORY} After.`]).kept, []);
  assert.deepEqual(play([...typed(STORY), STORY.replace('rainy', 'sunny and warm')]).kept, []);
});
