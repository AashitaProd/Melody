import { test } from 'node:test';
import assert from 'node:assert/strict';
import { computePartGates, gateGainAt } from '../src/duet.ts';
import type { LyricLine, Part } from '../src/shared.ts';

const L = (i: number, part: Part, startMs: number, endMs: number): LyricLine => ({ id: `l${i}`, section: 'verse', text: `line ${i}`, part, startMs, endMs, notes: [] });

test('alternating lines go to their own part, with pre/post roll', () => {
  const lines = [L(0, 'male', 1000, 3000), L(1, 'female', 4000, 6000)];
  const g = computePartGates(lines, 8000);
  assert.deepEqual(g.male.map((x) => [x.startMs, x.endMs, x.lineIds]), [[850, 3250, ['l0']]]);
  assert.deepEqual(g.female.map((x) => [x.startMs, x.endMs, x.lineIds]), [[3850, 6250, ['l1']]]);
});

test('"both" lines open both tracks', () => {
  const lines = [L(0, 'male', 1000, 2000), L(1, 'both', 5000, 7000)];
  const g = computePartGates(lines, 9000);
  assert.ok(g.male.some((x) => x.lineIds.includes('l1')));
  assert.ok(g.female.some((x) => x.lineIds.includes('l1')));
  assert.ok(!g.female.some((x) => x.lineIds.includes('l0')));
});

test('padding never reaches into the other part', () => {
  // Back-to-back lines: male ends exactly when female starts.
  const lines = [L(0, 'male', 1000, 3000), L(1, 'female', 3000, 5000), L(2, 'male', 5050, 7000)];
  const g = computePartGates(lines, 8000);
  assert.equal(g.male[0].endMs, 3000, 'male post-roll stops at the female entry');
  assert.equal(g.female[0].startMs, 3000, 'female pre-roll stops at the male exit');
  assert.equal(g.female[0].endMs, 5050, 'female post-roll stops at the next male entry');
  assert.equal(g.male[1].startMs, 5000, 'male pre-roll stops at the female exit');
  // No moment where a male-only window overlaps a female-only line.
  for (let t = 3000; t < 5000; t += 10) assert.equal(gateGainAt(g.male, t), 0);
});

test('close same-part lines merge; a foreign line in between prevents it', () => {
  const merged = computePartGates([L(0, 'male', 1000, 2000), L(1, 'male', 2400, 3400)], 6000);
  assert.equal(merged.male.length, 1);
  assert.deepEqual(merged.male[0].lineIds, ['l0', 'l1']);

  const split = computePartGates([L(0, 'male', 1000, 2000), L(1, 'female', 2050, 2350), L(2, 'male', 2400, 3400)], 6000);
  assert.equal(split.male.length, 2);
});

test('scales the planned timeline to the real stem and clips to its length', () => {
  const lines = [L(0, 'male', 0, 5000), L(1, 'female', 5000, 10000)];
  const g = computePartGates(lines, 20000, { timelineDurationMs: 10000, preRollMs: 0, postRollMs: 0 });
  assert.deepEqual([g.male[0].startMs, g.male[0].endMs], [0, 10000]);
  assert.deepEqual([g.female[0].startMs, g.female[0].endMs], [10000, 20000]);

  const clipped = computePartGates([L(0, 'female', 7000, 9500)], 9000);
  assert.equal(clipped.female[0].endMs, 9000);
  assert.equal(clipped.male.length, 0);
});

test('fades are applied and never exceed half the window', () => {
  const g = computePartGates([L(0, 'male', 1000, 1020)], 5000, { preRollMs: 0, postRollMs: 0, fadeMs: 30 });
  assert.equal(g.male[0].fadeInMs, 10);
  const wide = computePartGates([L(0, 'male', 1000, 3000)], 5000, { preRollMs: 0, postRollMs: 0 });
  assert.equal(gateGainAt(wide.male, 1000), 0);
  assert.equal(gateGainAt(wide.male, 1015), 0.5);
  assert.equal(gateGainAt(wide.male, 2000), 1);
  assert.equal(gateGainAt(wide.male, 3000), 0);
});

test('solo song (all "both") gives identical tracks; empty or zero-length lines are skipped', () => {
  const g = computePartGates([L(0, 'both', 1000, 2000), L(1, 'both', 3000, 4000), L(2, 'male', 4500, 4500)], 6000);
  assert.deepEqual(g.male, g.female);
  assert.deepEqual(computePartGates([], 1000), { male: [], female: [] });
});
