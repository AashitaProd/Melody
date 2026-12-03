import { test } from 'node:test';
import assert from 'node:assert/strict';
import { BASE, draftInput, makeApp } from './helpers.ts';
import { GUEST_USER_ID } from '../src/repo.ts';
import { StemSplitClient } from '../src/music/split.ts';
import { variantKey } from '../src/music/variants.ts';
import type { AudioShifter } from '../src/music/variants.ts';
import type { Song } from '../src/shared.ts';

/** Fake shifter: output = input bytes + a tag, so tests can tell which variant they got. */
function fakeShifter(delayMs = 0) {
  const calls: { semitones: number; tempo: number; input: string }[] = [];
  const shifter: AudioShifter = {
    async shift(audio, semitones, tempo) {
      calls.push({ semitones, tempo, input: new TextDecoder().decode(audio) });
      if (delayMs) await new Promise((r) => setTimeout(r, delayMs));
      return new TextEncoder().encode(`${new TextDecoder().decode(audio)}|k${semitones}t${tempo}`);
    },
  };
  return { shifter, calls };
}

/** A ready song whose stems are stored the way the ACE-Step provider stores them. */
async function setup(opts: { shifter?: AudioShifter; duet?: boolean } = {}) {
  const ctx = makeApp({ shifter: opts.shifter });
  const draft: Song = (await ctx.call('POST', '/api/songs/draft', { ...draftInput, isDuet: opts.duet ?? true })).json;
  const prefix = `songs/${draft.id}/`;
  const put = (track: string) => ctx.storage.put(`${prefix}abc-${track}.mp3`, new TextEncoder().encode(track), 'audio/mpeg');
  const audio: Song['audio'] = {
    full: await put('full'),
    instrumental: await put('instrumental'),
    maleVocal: await put(opts.duet === false ? 'vocals' : 'male'),
    ...(opts.duet === false ? {} : { femaleVocal: await put('female') }),
  };
  const song = await ctx.repo.saveSong(GUEST_USER_ID, { ...draft, status: 'ready', audio });
  const variant = (transpose: number, tempo?: number) => ctx.call('POST', `/api/songs/${song.id}/audio/variant`, { transpose, ...(tempo === undefined ? {} : { tempo }) });
  const text = async (url: string) => new TextDecoder().decode((await ctx.storage.get(ctx.storage.keyForUrl(url)!))!.bytes);
  return { ...ctx, song, prefix, variant, text };
}

test('variantKey derives the cache key from the original stem key', () => {
  assert.equal(variantKey('songs/s1/abc-male.mp3', -3, 0.9), 'songs/s1/abc-male.k-3.t90.mp3');
  assert.equal(variantKey('songs/s1/abc-instrumental.mp3', 2, 1.0000001), 'songs/s1/abc-instrumental.k2.t100.mp3');
});

test('original key and speed return the stored stems without shifting', async () => {
  const { shifter, calls } = fakeShifter();
  const { song, variant } = await setup({ shifter });
  const r = await variant(0, 1);
  assert.equal(r.status, 200);
  assert.deepEqual(r.json.audio, { instrumental: song.audio!.instrumental, maleVocal: song.audio!.maleVocal, femaleVocal: song.audio!.femaleVocal });
  assert.equal(calls.length, 0);
});

test('a new key / tempo renders every stem once, stores it, and serves it from storage after that', async () => {
  const { shifter, calls } = fakeShifter();
  const { variant, text, prefix, storage } = await setup({ shifter });
  const r = await variant(-2, 0.9);
  assert.equal(r.status, 200);
  assert.equal(r.json.transpose, -2);
  assert.equal(r.json.tempo, 0.9);
  assert.deepEqual(Object.keys(r.json.audio).sort(), ['femaleVocal', 'instrumental', 'maleVocal']);
  assert.equal(r.json.audio.instrumental, `${BASE}/api/media/${prefix}abc-instrumental.k-2.t90.mp3`);
  assert.equal(await text(r.json.audio.maleVocal), 'male|k-2t0.9');
  assert.equal(await text(r.json.audio.femaleVocal), 'female|k-2t0.9');
  assert.deepEqual(calls.map((c) => c.input).sort(), ['female', 'instrumental', 'male'], 'the full mix is not shifted');

  const again = await variant(-2, 0.9);
  assert.deepEqual(again.json.audio, r.json.audio);
  assert.equal(calls.length, 3, 'cached variants are not rendered again');
  assert.ok(storage.objects.has(`${prefix}variants.json`));
});

test('concurrent requests for the same variant share one render', async () => {
  const { shifter, calls } = fakeShifter(30);
  const { variant } = await setup({ shifter });
  const [a, b] = await Promise.all([variant(3, 1.1), variant(3, 1.1)]);
  assert.equal(a.status, 200);
  assert.deepEqual(a.json.audio, b.json.audio);
  assert.equal(calls.length, 3);
});

test('solo songs shift the one vocal they have', async () => {
  const { shifter } = fakeShifter();
  const { variant, text } = await setup({ shifter, duet: false });
  const r = await variant(1);
  assert.equal(r.status, 200);
  assert.equal(r.json.tempo, 1);
  assert.deepEqual(Object.keys(r.json.audio).sort(), ['instrumental', 'maleVocal']);
  assert.equal(await text(r.json.audio.maleVocal), 'vocals|k1t1');
});

test('deleting the song deletes its variants and their index', async () => {
  const { shifter } = fakeShifter();
  const { song, variant, call, storage, prefix } = await setup({ shifter });
  await variant(2, 0.8);
  await variant(-1);
  assert.ok([...storage.objects.keys()].some((k) => k.includes('.k2.t80.')));
  assert.equal((await call('DELETE', `/api/songs/${song.id}`)).status, 204);
  assert.deepEqual([...storage.objects.keys()].filter((k) => k.startsWith(prefix)), []);
});

test('variant errors: validation, no stems in storage, no shifter, shifter failure, unknown song', async () => {
  const { shifter } = fakeShifter();
  const { variant, song, repo, call } = await setup({ shifter });
  assert.equal((await variant(20)).status, 400);
  assert.equal((await variant(1, 3)).status, 400);
  assert.equal((await variant(1.5)).status, 400);
  assert.equal((await call('POST', '/api/songs/nope/audio/variant', { transpose: 1 })).status, 404);

  // Audio from somewhere else isn't in storage.
  await repo.saveSong(GUEST_USER_ID, { ...song, audio: { instrumental: 'https://example.com/instrumental.mp3' } });
  const mock = await variant(1);
  assert.equal(mock.status, 409);
  assert.equal(mock.json.error.code, 'no_stored_audio');

  await repo.saveSong(GUEST_USER_ID, { ...song, status: 'draft', audio: undefined });
  assert.equal((await variant(1)).status, 409);

  const noShift = await setup();
  const r = await noShift.variant(1);
  assert.equal(r.status, 503);
  assert.equal(r.json.error.code, 'variants_unavailable');

  const failing = await setup({ shifter: { shift: async () => Promise.reject(new Error('GPU box down')) } });
  const f = await failing.variant(2);
  assert.equal(f.status, 502);
  assert.equal(f.json.error.code, 'variant_failed');
  // Nothing half-made is stored, so the next request renders again.
  assert.ok(![...failing.storage.objects.keys()].some((k) => k.includes('.k2.')));
});

test('sample music changes key and speed without a shifter, and can be sought', async () => {
  const { song, variant, repo, call, app } = await setup();
  const url = `${BASE}/api/audio/mock/${song.id}/instrumental.wav`;
  await repo.saveSong(GUEST_USER_ID, { ...song, audio: { instrumental: url, full: url } });
  assert.equal((await variant(0, 1)).json.audio.instrumental, url);
  const v = await variant(-3, 0.8);
  assert.equal(v.status, 200);
  assert.equal(v.json.audio.instrumental, `${url}?k=-3&t=80`);

  const path = `/api/audio/mock/${song.id}/full.wav`;
  const get = async (q = '', range?: string) => {
    const res = await app.request(path + q, { headers: range ? { Range: range } : {} });
    return { res, bytes: new Uint8Array(await res.arrayBuffer()) };
  };
  const full = await get();
  assert.equal(full.res.headers.get('accept-ranges'), 'bytes');
  const higher = await get('?k=2');
  assert.equal(higher.bytes.length, full.bytes.length);
  assert.notDeepEqual(higher.bytes, full.bytes);
  const slower = await get('?t=50');
  assert.ok(Math.abs((slower.bytes.length - 44) / (full.bytes.length - 44) - 2) < 0.01);
  for (const bad of ['?k=13', '?k=x', '?k=1.5', '?t=10', '?t=900']) assert.equal((await get(bad)).res.status, 400, bad);

  // iPhone Safari asks for the first two bytes before it plays anything.
  const probe = await get('', 'bytes=0-1');
  assert.equal(probe.res.status, 206);
  assert.equal(probe.res.headers.get('content-range'), `bytes 0-1/${full.bytes.length}`);
  assert.deepEqual(probe.bytes, full.bytes.slice(0, 2));
  const tail = await get('?k=2', 'bytes=1000-');
  assert.deepEqual(tail.bytes, higher.bytes.slice(1000));
  assert.equal((await get('', `bytes=${full.bytes.length}-`)).res.status, 416);
  assert.equal((await call('POST', `/api/songs/${song.id}/audio/variant`, { transpose: 20 })).status, 400);
});

test('StemSplitClient.shift posts the track with semitones/tempo and returns the MP3', async () => {
  const seen: { url: string; init: RequestInit }[] = [];
  const f = (async (url: string, init: RequestInit) => {
    seen.push({ url: String(url), init });
    if (String(url).includes('semitones=9')) return new Response(JSON.stringify({ error: 'semitones must be between -12 and 12' }), { status: 400 });
    return new Response(new Uint8Array([1, 2, 3]), { status: 200, headers: { 'content-type': 'audio/mpeg' } });
  }) as unknown as typeof fetch;
  const client = new StemSplitClient({ baseUrl: 'http://gpu:8002/', apiKey: 'k', fetch: f });
  const out = await client.shift(new Uint8Array([9, 9]), -3, 0.85);
  assert.deepEqual([...out], [1, 2, 3]);
  assert.equal(seen[0].url, 'http://gpu:8002/shift?semitones=-3&tempo=0.85');
  assert.equal(seen[0].init.method, 'POST');
  assert.equal((seen[0].init.headers as Record<string, string>).authorization, 'Bearer k');
  assert.deepEqual([...(seen[0].init.body as Uint8Array)], [9, 9]);
  await assert.rejects(client.shift(new Uint8Array([1]), 9, 1), /HTTP 400.*between -12 and 12/);
});
