// A guest per device (POST /api/auth/guest): private to it, kept on sign-up, deleted when unused.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { Accounts, GUEST_KEEP_DAYS } from '../src/accounts.ts';
import { GUEST_USER_ID } from '../src/repo.ts';
import { deviceGuest, draftInput, makeApp, profile } from './helpers.ts';

const audio = new Uint8Array([1, 2, 3, 4]);

test("guests are separate: one guest's songs and voice are not another's", async () => {
  const ctx = makeApp();
  const a = await deviceGuest(ctx);
  const b = await deviceGuest(ctx);
  assert.notEqual(a.id, b.id);
  assert.notEqual(a.id, GUEST_USER_ID);
  const me = (await a.call('GET', '/api/me')).json;
  assert.equal(me.user.isGuest, true);
  assert.equal(me.user.email, null);

  const song = (await a.call('POST', '/api/songs/draft', draftInput)).json;
  assert.equal((await a.call('PUT', '/api/profile/voice', profile)).status, 200);
  assert.equal((await b.call('GET', '/api/songs')).json.length, 0);
  assert.equal((await b.call('GET', `/api/songs/${song.id}`)).status, 404);
  assert.equal((await b.call('GET', '/api/me')).json.voiceProfile, null);
  assert.equal((await ctx.call('GET', '/api/songs')).json.length, 0, 'nor the shared guest’s');
});

test('signing up as a guest keeps everything it made; its old token stops working', async () => {
  const ctx = makeApp();
  const g = await deviceGuest(ctx);
  const song = (await g.call('POST', '/api/songs/draft', draftInput)).json;
  assert.equal((await g.call('PUT', '/api/profile/voice', profile)).status, 200);
  const up = await ctx.app.request('/api/profile/voice/consent-audio', { method: 'PUT', body: audio, headers: { 'Content-Type': 'audio/wav', ...g.headers } });
  assert.equal(up.status, 200);

  const res = await g.call('POST', '/api/auth/signup', { email: 'Kept@Example.com', password: 'password123', displayName: 'Asha' });
  assert.equal(res.status, 201);
  assert.equal(res.json.user.id, g.id);
  assert.equal(res.json.user.isGuest, false);
  assert.equal(res.json.user.displayName, 'Asha');
  assert.equal((await g.call('GET', '/api/me')).status, 401, 'the guest session is gone');

  const auth = { Authorization: `Bearer ${res.json.token}` };
  assert.deepEqual((await ctx.call('GET', '/api/songs', undefined, auth)).json.map((s: { id: string }) => s.id), [song.id]);
  assert.ok((await ctx.call('GET', '/api/me', undefined, auth)).json.voiceProfile.consentAudioUrl);
  const login = await ctx.call('POST', '/api/auth/login', { email: 'kept@example.com', password: 'password123' });
  assert.equal(login.json.user.id, g.id);
});

test('sign-up: a taken email leaves the guest as it was; signed in already is a 409; no token makes a new account', async () => {
  const ctx = makeApp();
  const first = await ctx.call('POST', '/api/auth/signup', { email: 'one@example.com', password: 'password123' });
  assert.equal(first.status, 201);
  const g = await deviceGuest(ctx);
  const taken = await g.call('POST', '/api/auth/signup', { email: 'ONE@example.com', password: 'password123' });
  assert.equal(taken.status, 409);
  assert.equal(taken.json.error.code, 'email_taken');
  assert.equal((await g.call('GET', '/api/me')).json.user.isGuest, true);

  const again = await ctx.call('POST', '/api/auth/signup', { email: 'two@example.com', password: 'password123' }, { Authorization: `Bearer ${first.json.token}` });
  assert.equal(again.status, 409);
  assert.equal(again.json.error.code, 'signed_in');
});

test('new guests are limited per address', async () => {
  const ctx = makeApp();
  const from = (ip: string) => ctx.call('POST', '/api/auth/guest', undefined, { 'X-Forwarded-For': `${ip}, 10.0.0.1` });
  for (let i = 0; i < 30; i++) assert.equal((await from('203.0.113.7')).status, 201);
  const over = await from('203.0.113.7');
  assert.equal(over.status, 429);
  assert.equal(over.json.error.code, 'too_many_guests');
  assert.ok(Number(over.headers.get('Retry-After')) > 0);
  assert.equal((await from('203.0.113.8')).status, 201, 'other addresses are not affected');
});

test('guests unused for long are deleted with their stored audio; used guests, accounts and the shared guest stay', async () => {
  let clock = new Date('2026-01-01T00:00:00Z');
  const ctx = makeApp({ now: () => clock });
  const old = await deviceGuest(ctx);
  const song = (await old.call('POST', '/api/songs/draft', draftInput)).json;
  const take = (await old.call('POST', '/api/takes', { songId: song.id, choice: 'male', samples: [], durationMs: 1000 })).json;
  assert.equal((await ctx.app.request(`/api/takes/${take.id}/audio`, { method: 'PUT', body: audio, headers: { 'Content-Type': 'audio/wav', ...old.headers } })).status, 200);
  assert.equal((await old.call('PUT', '/api/profile/voice', profile)).status, 200);
  assert.equal((await ctx.app.request('/api/profile/voice/consent-audio', { method: 'PUT', body: audio, headers: { 'Content-Type': 'audio/wav', ...old.headers } })).status, 200);
  assert.equal(ctx.storage.objects.size, 2);
  const account = await ctx.call('POST', '/api/auth/signup', { email: 'stay@example.com', password: 'password123' });

  clock = new Date(clock.getTime() + (GUEST_KEEP_DAYS - 1) * 86_400_000);
  const recent = await deviceGuest(ctx);
  clock = new Date(clock.getTime() + 2 * 86_400_000);

  const accounts = new Accounts({ repo: ctx.repo, storage: ctx.storage });
  assert.equal(await accounts.sweepGuests(clock), 1);
  assert.equal(await ctx.repo.getUser(old.id), undefined);
  assert.equal(await ctx.repo.getSongById(song.id), undefined);
  assert.equal(ctx.storage.objects.size, 0, 'take and voice recordings deleted');
  assert.ok(await ctx.repo.getUser(recent.id));
  assert.ok(await ctx.repo.getUser(account.json.user.id));
  assert.ok(await ctx.repo.getUser(GUEST_USER_ID));
  assert.equal(await accounts.sweepGuests(clock), 0);
});
