import { test } from 'node:test';
import assert from 'node:assert/strict';
import { draftInput, makeApp, profile, sleep } from './helpers.ts';
import { mockSongs } from '../src/shared.ts';

const auth = (token: string) => ({ Authorization: `Bearer ${token}` });

async function signUp(call: ReturnType<typeof makeApp>['call'], email = 'a@example.test') {
  const r = await call('POST', '/api/auth/signup', { email, password: 'correct horse' });
  assert.equal(r.status, 201);
  return r.json.token as string;
}

test('signup, login, me, logout', async () => {
  const { call } = makeApp();
  assert.equal((await call('POST', '/api/auth/signup', { email: 'x@example.test', password: 'short' })).status, 400);
  const token = await signUp(call, 'Mixed@Example.test');
  assert.equal((await call('POST', '/api/auth/signup', { email: 'mixed@example.test', password: 'whatever12' })).json.error.code, 'email_taken');

  const bad = await call('POST', '/api/auth/login', { email: 'mixed@example.test', password: 'wrong pass' });
  assert.equal(bad.status, 401);
  assert.equal(bad.json.error.code, 'invalid_credentials');
  const login = await call('POST', '/api/auth/login', { email: 'MIXED@example.test', password: 'correct horse' });
  assert.equal(login.status, 200);
  assert.notEqual(login.json.token, token);

  const me = await call('GET', '/api/me', undefined, auth(login.json.token));
  assert.equal(me.json.user.email, 'mixed@example.test');
  assert.equal(me.json.user.displayName, 'mixed');
  assert.equal(me.json.user.isGuest, false);
  assert.equal(me.json.voiceProfile, null);
  assert.equal('passwordHash' in me.json.user, false);

  assert.equal((await call('POST', '/api/auth/logout', undefined, auth(token))).status, 204);
  assert.equal((await call('GET', '/api/me', undefined, auth(token))).json.error.code, 'invalid_token');
  assert.equal((await call('GET', '/api/me', undefined, auth(login.json.token))).status, 200);
});

test('no token acts as the guest; an unknown token is a 401', async () => {
  const { call } = makeApp({ songs: mockSongs });
  const me = await call('GET', '/api/me');
  assert.equal(me.json.user.isGuest, true);
  assert.equal((await call('GET', '/api/songs')).json.length, mockSongs.length);
  assert.equal((await call('GET', '/api/songs', undefined, auth('nope'))).status, 401);
});

test('users only see their own songs, takes and jobs', async () => {
  const { call } = makeApp({ songs: mockSongs });
  const a = await signUp(call, 'a@example.test');
  const b = await signUp(call, 'b@example.test');
  assert.equal((await call('GET', '/api/songs', undefined, auth(a))).json.length, 0);
  assert.equal((await call('GET', `/api/songs/${mockSongs[0].id}`, undefined, auth(a))).status, 404);

  const song = (await call('POST', '/api/songs/draft', draftInput, auth(a))).json;
  assert.equal((await call('GET', `/api/songs/${song.id}`, undefined, auth(b))).status, 404);
  assert.equal((await call('PUT', `/api/songs/${song.id}`, { title: 'x' }, auth(b))).status, 404);
  assert.equal((await call('DELETE', `/api/songs/${song.id}`, undefined, auth(b))).status, 404);

  const gen = await call('POST', `/api/songs/${song.id}/generate`, undefined, auth(a));
  assert.equal((await call('GET', `/api/jobs/${gen.json.jobId}`, undefined, auth(b))).status, 404);
  assert.equal((await call('GET', `/api/jobs/${gen.json.jobId}`, undefined, auth(a))).status, 200);

  const take = (await call('POST', '/api/takes', { songId: song.id, choice: 'male', transpose: 1, samples: [{ tMs: 0, hz: 220 }] }, auth(a))).json;
  assert.equal((await call('GET', `/api/takes/${take.id}`, undefined, auth(b))).status, 404);
  const mine = await call('GET', `/api/takes/${take.id}`, undefined, auth(a));
  assert.equal(mine.json.transpose, 1);
  assert.equal((await call('GET', '/api/takes', undefined, auth(b))).json.length, 0);
});

test('deleting a song removes its takes; a running job does not bring it back', async () => {
  const { call } = makeApp();
  const t = await signUp(call);
  const song = (await call('POST', '/api/songs/draft', draftInput, auth(t))).json;
  await call('POST', '/api/takes', { songId: song.id, choice: 'female', samples: [] }, auth(t));
  await call('POST', `/api/songs/${song.id}/generate`, undefined, auth(t));
  assert.equal((await call('DELETE', `/api/songs/${song.id}`, undefined, auth(t))).status, 204);
  await sleep(300); // mock generation (120 ms in tests) finishes after the delete
  assert.equal((await call('GET', `/api/songs/${song.id}`, undefined, auth(t))).status, 404);
  assert.equal((await call('GET', '/api/takes', undefined, auth(t))).json.length, 0);
});

test('voice profile: save, read, used by draft, delete', async () => {
  const { call } = makeApp();
  const t = await signUp(call);
  const { userId: _, updatedAt: __, ...fields } = profile;
  const saved = await call('PUT', '/api/profile/voice', { ...fields, userId: 'spoofed' }, auth(t));
  assert.equal(saved.status, 200);
  const me = (await call('GET', '/api/me', undefined, auth(t))).json;
  assert.equal(saved.json.userId, me.user.id);
  assert.equal(me.voiceProfile.voiceType, 'baritone');
  assert.equal((await call('PUT', '/api/profile/voice', { ...fields, lowestMidi: 80, highestMidi: 60 }, auth(t))).status, 400);
  assert.equal((await call('DELETE', '/api/profile/voice', undefined, auth(t))).status, 204);
  assert.equal((await call('GET', '/api/me', undefined, auth(t))).json.voiceProfile, null);
});

test('coach plan is stored per day, can be refreshed, and exercises can be ticked off', async () => {
  const { call } = makeApp();
  const t = await signUp(call);
  assert.equal((await call('GET', '/api/coach/plan', undefined, auth(t))).json.error.code, 'no_voice_profile');
  const { userId: _, updatedAt: __, ...fields } = profile;
  await call('PUT', '/api/profile/voice', fields, auth(t));

  const plan = (await call('GET', '/api/coach/plan', undefined, auth(t))).json;
  assert.ok(plan.length >= 3);
  assert.ok(plan.every((e: { done: boolean }) => e.done === false));
  const again = (await call('GET', '/api/coach/plan', undefined, auth(t))).json;
  assert.deepEqual(again.map((e: { id: string }) => e.id), plan.map((e: { id: string }) => e.id));

  const done = await call('PATCH', `/api/exercises/${plan[0].id}`, { done: true }, auth(t));
  assert.equal(done.json.done, true);
  assert.equal((await call('PATCH', `/api/exercises/${plan[0].id}`, { done: true })).status, 404); // guest can't touch it

  const fresh = (await call('GET', '/api/coach/plan?refresh=1', undefined, auth(t))).json;
  assert.notEqual(fresh[0].id, plan[0].id);
});

test('progress groups takes by day', async () => {
  const { call } = makeApp();
  const t = await signUp(call);
  assert.deepEqual((await call('GET', '/api/progress', undefined, auth(t))).json, []);
  const song = (await call('POST', '/api/songs/draft', draftInput, auth(t))).json;
  await call('POST', '/api/takes', { songId: song.id, choice: 'male', samples: [], durationMs: 90_000 }, auth(t));
  await call('POST', '/api/takes', { songId: song.id, choice: 'male', samples: [], durationMs: 30_000 }, auth(t));
  const p = (await call('GET', '/api/progress?days=7', undefined, auth(t))).json;
  assert.equal(p.length, 1);
  assert.equal(p[0].minutes, 2);
  assert.match(p[0].date, /^\d{4}-\d{2}-\d{2}$/);
});
