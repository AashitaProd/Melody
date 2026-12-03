import { test } from 'node:test';
import assert from 'node:assert/strict';
import { makeApp } from './helpers.ts';

const ID = '6f1c1c1e-3c55-4b0e-9d3a-0a2f3b4c5d6e';
const T = (s: number) => new Date(Date.UTC(2026, 11, 3, 12, 0, s)).toISOString();
const save = (text: string, at: number, base: number | null, more = {}) => ({
  form: { thoughts: text },
  songId: null,
  createdAt: T(0),
  updatedAt: T(at),
  baseUpdatedAt: base === null ? null : T(base),
  ...more,
});

async function setup() {
  const { call } = makeApp();
  const signUp = async (email: string) => {
    const headers = { Authorization: `Bearer ${(await call('POST', '/api/auth/signup', { email, password: 'correct horse' })).json.token}` };
    return {
      put: (body: unknown, id = ID) => call('PUT', `/api/ideas/${id}`, body, headers),
      list: async () => (await call('GET', '/api/ideas', undefined, headers)).json,
      del: (id = ID) => call('DELETE', `/api/ideas/${id}`, undefined, headers),
    };
  };
  return { call, signUp };
}

test('guests are refused on every idea route', async () => {
  const { call } = await setup();
  for (const r of [await call('GET', '/api/ideas'), await call('PUT', `/api/ideas/${ID}`, save('x', 1, null)), await call('DELETE', `/api/ideas/${ID}`)]) {
    assert.equal(r.status, 403);
    assert.equal(r.json.error.code, 'sign_in_required');
  }
});

test('an idea is saved, edited, listed newest first and deleted', async () => {
  const { signUp } = await setup();
  const a = await signUp('a@example.test');
  const first = await a.put(save('Rain', 1, null));
  assert.equal(first.status, 200);
  assert.deepEqual(first.json, { id: ID, form: { thoughts: 'Rain' }, songId: null, createdAt: T(0), updatedAt: T(1) });

  const other = ID.replace('6f', '7f');
  await a.put(save('Chai', 2, null), other);
  assert.deepEqual((await a.list()).map((i: any) => i.form.thoughts), ['Chai', 'Rain']);

  // The first createdAt stays; the song link and the form are replaced.
  const edited = await a.put(save('Rain in Mumbai', 3, 1, { songId: 'song-1', createdAt: T(3) }));
  assert.deepEqual(edited.json, { id: ID, form: { thoughts: 'Rain in Mumbai' }, songId: 'song-1', createdAt: T(0), updatedAt: T(3) });
  assert.deepEqual((await a.list()).map((i: any) => i.form.thoughts), ['Rain in Mumbai', 'Chai']);

  assert.equal((await a.del()).status, 204);
  assert.equal((await a.del()).status, 204);
  assert.deepEqual((await a.list()).map((i: any) => i.id), [other]);
});

test('a save over a version the client has not seen is refused and changes nothing', async () => {
  const { signUp } = await setup();
  const a = await signUp('a@example.test');
  await a.put(save('Rain', 1, null));
  await a.put(save('Rain, phone', 2, 1));

  for (const stale of [save('Rain, laptop', 3, 1), save('Rain, laptop', 3, null), save('Rain, laptop', 2, 1)]) {
    const r = await a.put(stale);
    assert.equal(r.status, 409);
    assert.equal(r.json.error.code, 'idea_changed');
    assert.equal(r.json.error.details.current.form.thoughts, 'Rain, phone');
  }
  assert.equal((await a.list())[0].form.thoughts, 'Rain, phone');
});

test('repeating a save whose answer was lost is fine', async () => {
  const { signUp } = await setup();
  const a = await signUp('a@example.test');
  for (const s of [save('Rain', 1, null), save('Rain', 1, null), save('Rain 2', 2, 1), save('Rain 2', 2, 1)]) assert.equal((await a.put(s)).status, 200);
  assert.equal((await a.list()).length, 1);
});

test('an idea deleted elsewhere does not come back', async () => {
  const { signUp } = await setup();
  const a = await signUp('a@example.test');
  await a.put(save('Rain', 1, null));
  await a.del();
  const r = await a.put(save('Rain 2', 2, 1));
  assert.equal(r.status, 409);
  assert.equal(r.json.error.details.current, null);
  assert.deepEqual(await a.list(), []);
});

test('users never see, change or delete each other’s ideas', async () => {
  const { signUp } = await setup();
  const a = await signUp('a@example.test');
  const b = await signUp('b@example.test');
  await a.put(save('A', 1, null));
  assert.deepEqual(await b.list(), []);
  assert.equal((await b.put(save('B', 5, 1))).json.error.details.current, null);
  assert.equal((await b.put(save('B', 5, null))).status, 200); // the same id is another idea
  await b.del();
  assert.equal((await a.list())[0].form.thoughts, 'A');
});

test('times are compared as instants, whatever offset they are written in', async () => {
  const { signUp } = await setup();
  const a = await signUp('a@example.test');
  assert.equal((await a.put(save('Rain', 1, null, { updatedAt: '2026-12-03T17:30:01+05:30' }))).json.updatedAt, T(1));
  assert.equal((await a.put(save('Rain 2', 2, 1))).status, 200);
});

test('bad input is refused', async () => {
  const { signUp } = await setup();
  const a = await signUp('a@example.test');
  const { songId: _, ...noSong } = save('x', 1, null);
  for (const bad of [save('x', 1, 1), save('x', 1, 2), save('x', 1, null, { form: 'x' }), save('x', 1, null, { form: [] }), save('x', 1, null, { updatedAt: 'now' }), save('x', 1, null, { songId: 'a\u0000b' }), noSong]) {
    assert.equal((await a.put(bad)).json.error.code, 'validation_error');
  }
  assert.equal((await a.put(save('x', 1, null), 'not-a-uuid')).status, 400);
  assert.equal((await a.del('not-a-uuid')).status, 400);
  // Counted in bytes: Hindi takes three per letter.
  assert.equal((await a.put(save('क'.repeat(80_000), 1, null))).status, 200);
  const big = await a.put(save('क'.repeat(90_000), 2, 1));
  assert.deepEqual([big.status, big.json.error.code], [413, 'idea_too_large']);
});
