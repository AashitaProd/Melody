import { test } from 'node:test';
import assert from 'node:assert/strict';
import { deviceGuest, draftInput, makeApp } from './helpers.ts';
import type { AiService } from '../src/ai/service.ts';
import { MockAi } from './mock-ai.ts';
import type { Repo } from '../src/repo.ts';

const lyricsAsk = { thoughts: 'Late night drives with you', mood: 'romantic', genre: 'pop', language: 'english', isDuet: false, count: 2 };
const shayariAsk = { thoughts: 'Waiting for her call on a rainy evening', lines: 2, theme: 'missing', style: 'simple', language: 'roman', ghazal: false, penName: '', count: 1 };
const SHAYARI_ID = '7a2c1c1e-3c55-4b0e-9d3a-0a2f3b4c5d6e';
const card = {
  title: 'Intezaar',
  lines: ['Shaam dhali to teri yaad ka diya jala', 'Chai thandi hui aur intezaar chala'],
  thoughts: 'Waiting',
  theme: 'missing',
  style: 'simple',
  language: 'roman',
};

// ---------- generation history ----------

test('each suggestion is recorded in the history and the answer names it', async () => {
  const ctx = makeApp();
  const me = await deviceGuest(ctx);
  const lyrics = await me.call('POST', '/api/songs/suggest', { ...lyricsAsk, songId: 'song-1' });
  assert.equal(lyrics.status, 200);
  assert.match(lyrics.json.generationId, /^[0-9a-f-]{36}$/);
  const shayari = await me.call('POST', '/api/shayari/suggest', shayariAsk);
  assert.equal(shayari.status, 200);
  assert.match(shayari.json.generationId, /^[0-9a-f-]{36}$/);

  const { generations } = (await me.call('GET', '/api/history')).json;
  assert.deepEqual(
    generations.map((g: { id: string }) => g.id),
    [shayari.json.generationId, lyrics.json.generationId],
  );
  const [s, l] = generations;
  assert.equal(s.kind, 'shayari');
  assert.equal(s.songId, null);
  assert.equal(s.archived, false);
  // The prompt is the validated body (defaults filled in); the output is what was answered.
  assert.deepEqual(s.prompt, shayariAsk);
  assert.deepEqual(s.output, { suggestions: shayari.json.suggestions });
  assert.equal(l.kind, 'lyrics');
  assert.equal(l.songId, 'song-1');
  assert.equal(l.prompt.thoughts, lyricsAsk.thoughts);
  assert.deepEqual(l.output, { suggestions: lyrics.json.suggestions });
  assert.ok(!Number.isNaN(Date.parse(l.createdAt)));

  const onlyLyrics = (await me.call('GET', '/api/history?kind=lyrics')).json.generations;
  assert.deepEqual(
    onlyLyrics.map((g: { id: string }) => g.id),
    [lyrics.json.generationId],
  );
});

test('a song made from a lyric suggestion is linked to it in the history', async () => {
  const ctx = makeApp();
  const me = await deviceGuest(ctx);
  const other = await deviceGuest(ctx);
  const { generationId } = (await me.call('POST', '/api/songs/suggest', lyricsAsk)).json;
  // Someone else's id is ignored, and the song is still made.
  const stranger = await other.call('POST', '/api/songs/draft', { ...draftInput, generationId });
  assert.equal(stranger.status, 201);
  const song = await me.call('POST', '/api/songs/draft', { ...draftInput, generationId: generationId.toUpperCase() });
  assert.equal(song.status, 201);
  assert.equal(song.json.generationId, undefined);
  // A second song from the same suggestion keeps the first link.
  await me.call('POST', '/api/songs/draft', { ...draftInput, thoughts: 'Another take', generationId });
  const [g] = (await me.call('GET', '/api/history')).json.generations;
  assert.equal(g.songId, song.json.id);
  assert.equal((await me.call('POST', '/api/songs/draft', { ...draftInput, generationId: 'nope' })).status, 400);
});

test('history is archived and unarchived, filtered by ?archived, and private', async () => {
  const ctx = makeApp();
  const me = await deviceGuest(ctx);
  const other = await deviceGuest(ctx);
  const id = (await me.call('POST', '/api/shayari/suggest', shayariAsk)).json.generationId;
  const keep = (await me.call('POST', '/api/shayari/suggest', shayariAsk)).json.generationId;

  const archived = await me.call('PUT', `/api/history/${id}/archive`, { archived: true });
  assert.equal(archived.status, 200);
  assert.equal(archived.json.id, id);
  assert.equal(archived.json.archived, true);
  const ids = async (q = '') => (await me.call('GET', `/api/history${q}`)).json.generations.map((g: { id: string }) => g.id);
  assert.deepEqual(await ids(), [keep]);
  assert.deepEqual(await ids('?archived=only'), [id]);
  // Both were made in the same millisecond here, so their order is not fixed.
  assert.deepEqual((await ids('?archived=include')).sort(), [keep, id].sort());
  assert.equal((await me.call('PUT', `/api/history/${id}/archive`, { archived: false })).json.archived, false);
  assert.deepEqual((await ids()).sort(), [keep, id].sort());

  // Someone else's id, an unknown id and a bad id.
  assert.equal((await other.call('PUT', `/api/history/${id}/archive`, { archived: true })).status, 404);
  assert.deepEqual((await other.call('GET', '/api/history')).json.generations, []);
  assert.equal((await me.call('PUT', '/api/history/9f2c1c1e-3c55-4b0e-9d3a-0a2f3b4c5d6e/archive', { archived: true })).status, 404);
  assert.equal((await me.call('PUT', '/api/history/nope/archive', { archived: true })).status, 400);
  assert.equal((await me.call('PUT', `/api/history/${id}/archive`, { archived: 'yes' })).status, 400);
  assert.equal((await me.call('GET', '/api/history?kind=songs')).status, 400);
  assert.equal((await me.call('GET', '/api/history?archived=all')).status, 400);
  assert.equal((await me.call('GET', '/api/history?before=yesterday')).status, 400);
});

test('history pages: newest first, 100 at most, then ?before=', async () => {
  let t = Date.UTC(2026, 11, 4, 10, 0, 0);
  const ctx = makeApp({ now: () => new Date((t += 1000)) });
  const me = await deviceGuest(ctx);
  for (let i = 0; i < 103; i++) await me.call('POST', '/api/shayari/suggest', shayariAsk);
  const first = (await me.call('GET', '/api/history')).json.generations;
  assert.equal(first.length, 100);
  assert.ok(first[0].createdAt > first[99].createdAt);
  const rest = (await me.call('GET', `/api/history?before=${encodeURIComponent(first[99].createdAt)}`)).json.generations;
  assert.equal(rest.length, 3);
  assert.ok(rest[0].createdAt < first[99].createdAt);
});

test('the shared guest account gets suggestions but no history', async () => {
  const { call } = makeApp();
  const r = await call('POST', '/api/shayari/suggest', shayariAsk);
  assert.equal(r.status, 200);
  assert.equal(r.json.generationId, null);
  assert.equal((await call('POST', '/api/songs/suggest', lyricsAsk)).json.generationId, null);
  for (const res of [await call('GET', '/api/history'), await call('PUT', `/api/history/${SHAYARI_ID}/archive`, { archived: true })]) {
    assert.equal(res.status, 403);
    assert.equal(res.json.error.code, 'sign_in_required');
  }
});

test('signed-in accounts keep a history too', async () => {
  const { call } = makeApp();
  const token = (await call('POST', '/api/auth/signup', { email: 'h@example.test', password: 'correct horse' })).json.token;
  const headers = { Authorization: `Bearer ${token}` };
  const id = (await call('POST', '/api/shayari/suggest', shayariAsk, headers)).json.generationId;
  assert.ok(id);
  assert.equal((await call('GET', '/api/history', undefined, headers)).json.generations[0].id, id);
});

test('a suggestion still answers when it cannot be recorded', async () => {
  const ctx = makeApp();
  const me = await deviceGuest(ctx);
  (ctx.repo as Repo).addGeneration = async () => {
    throw new Error('disk full');
  };
  const warn = console.warn;
  console.warn = () => {};
  try {
    const r = await me.call('POST', '/api/shayari/suggest', shayariAsk);
    assert.equal(r.status, 200);
    assert.equal(r.json.suggestions.length, 1);
    assert.equal(r.json.generationId, null);
  } finally {
    console.warn = warn;
  }
});

test('a failed suggestion is not recorded', async () => {
  const ai: AiService = Object.assign(new MockAi(), {
    suggestShayari: async () => {
      throw new Error('boom');
    },
  });
  const ctx = makeApp({ ai });
  const me = await deviceGuest(ctx);
  const error = console.error;
  console.error = () => {};
  try {
    assert.equal((await me.call('POST', '/api/shayari/suggest', shayariAsk)).status, 500);
  } finally {
    console.error = error;
  }
  assert.deepEqual((await me.call('GET', '/api/history')).json.generations, []);
});

// ---------- songs: archive and picture ----------

async function withSongs() {
  const ctx = makeApp();
  const me = await deviceGuest(ctx);
  const a = (await me.call('POST', '/api/songs/draft', draftInput)).json;
  const b = (await me.call('POST', '/api/songs/draft', { ...draftInput, thoughts: 'Another song about the sea and the sky' })).json;
  return { ctx, me, a, b };
}

test('songs start unarchived with no picture; archived ones leave the list unless asked for', async () => {
  const { me, a, b } = await withSongs();
  assert.equal(a.archived, false);
  assert.equal(a.picture, null);
  const r = await me.call('PUT', `/api/songs/${a.id}/archive`, { archived: true });
  assert.equal(r.status, 200);
  assert.equal(r.json.id, a.id);
  assert.equal(r.json.archived, true);
  const ids = async (q = '') => (await me.call('GET', `/api/songs${q}`)).json.map((s: { id: string }) => s.id).sort();
  assert.deepEqual(await ids(), [b.id]);
  assert.deepEqual(await ids('?archived=only'), [a.id]);
  assert.deepEqual(await ids('?archived=include'), [a.id, b.id].sort());
  assert.equal((await me.call('GET', '/api/songs?archived=yes')).status, 400);
  // Still readable on its own, and editing it keeps it archived.
  assert.equal((await me.call('GET', `/api/songs/${a.id}`)).json.archived, true);
  assert.equal((await me.call('PUT', `/api/songs/${a.id}`, { title: 'Renamed' })).json.archived, true);
  assert.equal((await me.call('PUT', `/api/songs/${a.id}/archive`, { archived: false })).json.archived, false);
  assert.deepEqual(await ids(), [a.id, b.id].sort());
});

test('a song picture is saved, kept by other edits, cleared, and limited in size', async () => {
  const { me, a } = await withSongs();
  const picture = { layout: 'poster', lines: [0, 1], colors: ['#111', '#eee'], font: 'serif' };
  const r = await me.call('PUT', `/api/songs/${a.id}/picture`, { picture });
  assert.equal(r.status, 200);
  assert.deepEqual(r.json.picture, picture);
  assert.deepEqual((await me.call('GET', `/api/songs/${a.id}`)).json.picture, picture);
  assert.deepEqual((await me.call('PUT', `/api/songs/${a.id}`, { title: 'Renamed' })).json.picture, picture);

  const huge = await me.call('PUT', `/api/songs/${a.id}/picture`, { picture: { note: 'x'.repeat(17_000) } });
  assert.equal(huge.status, 413);
  assert.equal(huge.json.error.code, 'picture_too_large');
  assert.match(huge.json.error.message, /16 KB/);
  assert.equal((await me.call('PUT', `/api/songs/${a.id}/picture`, { picture: 'photo.jpg' })).status, 400);
  assert.equal((await me.call('PUT', `/api/songs/${a.id}/picture`, {})).status, 400);

  assert.equal((await me.call('PUT', `/api/songs/${a.id}/picture`, { picture: null })).json.picture, null);
});

test("someone else's song cannot be archived or pictured; the shared guest cannot either", async () => {
  const { ctx, a } = await withSongs();
  const other = await deviceGuest(ctx);
  assert.equal((await other.call('PUT', `/api/songs/${a.id}/archive`, { archived: true })).status, 404);
  assert.equal((await other.call('PUT', `/api/songs/${a.id}/picture`, { picture: {} })).status, 404);
  for (const r of [await ctx.call('PUT', `/api/songs/${a.id}/archive`, { archived: true }), await ctx.call('PUT', `/api/songs/${a.id}/picture`, { picture: {} })]) {
    assert.equal(r.status, 403);
    assert.equal(r.json.error.code, 'sign_in_required');
  }
});

// ---------- shayari: status, archive, highlights ----------

test('a shayari is final and unarchived unless told otherwise; later saves keep what is stored', async () => {
  const ctx = makeApp();
  const me = await deviceGuest(ctx);
  const first = (await me.call('PUT', `/api/shayari/${SHAYARI_ID}`, card)).json;
  assert.equal(first.status, 'final');
  assert.equal(first.archived, false);
  assert.deepEqual(first.highlights, []);

  const draft = (await me.call('PUT', `/api/shayari/${SHAYARI_ID}`, { ...card, status: 'draft', highlights: ['intezaar'] })).json;
  assert.equal(draft.status, 'draft');
  assert.deepEqual(draft.highlights, ['intezaar']);
  // Left out: kept.
  assert.equal((await me.call('PUT', `/api/shayari/${SHAYARI_ID}`, card)).json.status, 'draft');
  assert.equal((await me.call('PUT', `/api/shayari/${SHAYARI_ID}`, { ...card, archived: true })).json.archived, true);
  const again = (await me.call('PUT', `/api/shayari/${SHAYARI_ID}`, { ...card, status: 'final' })).json;
  assert.equal(again.status, 'final');
  assert.equal(again.archived, true);

  assert.equal((await me.call('PUT', `/api/shayari/${SHAYARI_ID}`, { ...card, status: 'done' })).status, 400);
  assert.equal((await me.call('PUT', `/api/shayari/${SHAYARI_ID}`, { ...card, highlights: ['a', 'b', 'c', 'd'] })).status, 400);
});

test('a shayari is archived on its own; archived ones leave the list unless asked for', async () => {
  const ctx = makeApp();
  const me = await deviceGuest(ctx);
  const other = '8b2c1c1e-3c55-4b0e-9d3a-0a2f3b4c5d6e';
  const saved = (await me.call('PUT', `/api/shayari/${SHAYARI_ID}`, card)).json;
  await me.call('PUT', `/api/shayari/${other}`, { ...card, title: 'Second' });

  const r = await me.call('PUT', `/api/shayari/${SHAYARI_ID}/archive`, { archived: true });
  assert.equal(r.status, 200);
  assert.equal(r.json.archived, true);
  assert.equal(r.json.title, card.title);
  assert.equal(r.json.updatedAt, saved.updatedAt);
  const ids = async (q = '') => (await me.call('GET', `/api/shayari${q}`)).json.map((s: { id: string }) => s.id).sort();
  assert.deepEqual(await ids(), [other]);
  assert.deepEqual(await ids('?archived=only'), [SHAYARI_ID]);
  assert.deepEqual(await ids('?archived=include'), [SHAYARI_ID, other].sort());
  assert.equal((await me.call('PUT', `/api/shayari/${SHAYARI_ID}/archive`, { archived: false })).json.archived, false);
  assert.deepEqual(await ids(), [SHAYARI_ID, other].sort());

  const stranger = await deviceGuest(ctx);
  assert.equal((await stranger.call('PUT', `/api/shayari/${SHAYARI_ID}/archive`, { archived: true })).status, 404);
  assert.equal((await ctx.call('PUT', `/api/shayari/${SHAYARI_ID}/archive`, { archived: true })).status, 403);
});

test('suggested shayari come with highlights taken from their lines', async () => {
  const ctx = makeApp();
  const r = await ctx.call('POST', '/api/shayari/suggest', { ...shayariAsk, lines: 4, count: 3 });
  for (const s of r.json.suggestions) {
    assert.ok(s.highlights.length >= 1 && s.highlights.length <= 3);
    for (const h of s.highlights) assert.ok(s.lines.some((l: string) => l.includes(h)), h);
  }
});
