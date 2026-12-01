import { test } from 'node:test';
import assert from 'node:assert/strict';
import { draftInput, makeApp, sleep } from './helpers.ts';
import { MockAi } from '../src/ai/service.ts';
import type { Song } from '../src/shared.ts';
import { setBillingEnabled } from '../src/billing.ts';

setBillingEnabled(true);

const auth = (token: string, extra: Record<string, string> = {}) => ({ Authorization: `Bearer ${token}`, ...extra });

/** An app with a movable clock and a signed-up user. */
async function setup(opts: Parameters<typeof makeApp>[0] = {}) {
  let clock = new Date('2026-12-01T10:00:00Z');
  const app = makeApp({ ...opts, now: () => clock });
  const r = await app.call('POST', '/api/auth/signup', { email: 'bill@example.test', password: 'correct horse' });
  assert.equal(r.status, 201);
  const token = r.json.token as string;
  const draft = (headers: Record<string, string> = {}) => app.call('POST', '/api/songs/draft', draftInput, auth(token, headers));
  const billing = async () => (await app.call('GET', '/api/billing', undefined, auth(token))).json;
  return { ...app, token, userId: r.json.user.id as string, draft, billing, setClock: (iso: string) => (clock = new Date(iso)) };
}

test('a new user has 3 credits; each drafted song spends one; then 402 out_of_credits', async () => {
  const { call, token, draft, billing } = await setup();
  const me = await call('GET', '/api/me', undefined, auth(token));
  assert.equal(me.json.user.songCredits, 3);
  assert.equal('creditsDay' in me.json.user, false, 'internal field stays internal');
  assert.deepEqual(me.json.billing, {
    plan: 'free',
    enabled: true,
    songCredits: 3,
    unlimited: false,
    songCost: 1,
    canCreateSong: true,
    dailyFreeCredits: 3,
    creditsResetAt: '2026-12-02T00:00:00.000Z',
  });

  for (const left of [2, 1, 0]) {
    assert.equal((await draft()).status, 201);
    assert.equal((await billing()).songCredits, left);
  }
  const no = await draft();
  assert.equal(no.status, 402);
  assert.equal(no.json.error.code, 'out_of_credits');
  assert.equal(no.json.error.details.songCredits, 0);
  assert.equal(no.json.error.details.canCreateSong, false);
  assert.equal(no.json.error.details.creditsResetAt, '2026-12-02T00:00:00.000Z');
  assert.equal((await call('GET', '/api/songs', undefined, auth(token))).json.length, 3, 'nothing saved on 402');
  assert.equal((await call('GET', '/api/me', undefined, auth(token))).json.user.songCredits, 0);
});

test('editing, section rewrites and (re)generating music never spend a credit', async () => {
  const { call, token, draft, billing } = await setup();
  const song = (await draft()).json as Song;
  assert.equal((await billing()).songCredits, 2);

  assert.equal((await call('POST', `/api/songs/${song.id}/regenerate-section`, { section: 'chorus' }, auth(token))).status, 200);
  const g1 = await call('POST', `/api/songs/${song.id}/generate`, undefined, auth(token));
  assert.equal(g1.status, 202);
  assert.equal((await call('POST', `/api/songs/${song.id}/generate`, undefined, auth(token))).json.existing, true);
  await sleep(250);
  assert.equal((await call('GET', `/api/songs/${song.id}`, undefined, auth(token))).json.status, 'ready');
  // Edit the lyrics (back to draft) and generate the music again.
  const lines = song.lines.map((l) => ({ section: l.section, text: `${l.text}!`, part: l.part }));
  assert.equal((await call('PUT', `/api/songs/${song.id}`, { lines }, auth(token))).json.status, 'draft');
  assert.equal((await call('POST', `/api/songs/${song.id}/generate`, undefined, auth(token))).status, 202);
  await sleep(250);
  assert.equal((await billing()).songCredits, 2);
});

test('a song can still be generated and edited at 0 credits; deleting a song refunds nothing', async () => {
  const { call, token, draft, billing } = await setup();
  const songs = [(await draft()).json, (await draft()).json, (await draft()).json] as Song[];
  assert.equal((await billing()).songCredits, 0);
  assert.equal((await call('POST', `/api/songs/${songs[0].id}/generate`, undefined, auth(token))).status, 202);
  assert.equal((await call('POST', `/api/songs/${songs[1].id}/regenerate-section`, { section: 'verse' }, auth(token))).status, 200);
  assert.equal((await call('DELETE', `/api/songs/${songs[2].id}`, undefined, auth(token))).status, 204);
  assert.equal((await billing()).songCredits, 0);
  await sleep(250);
});

test('Idempotency-Key: a retried draft returns the same song and spends once', async () => {
  const { call, token, draft, billing } = await setup();
  const first = await draft({ 'Idempotency-Key': 'create-1' });
  assert.equal(first.status, 201);
  const again = await draft({ 'Idempotency-Key': 'create-1' });
  assert.equal(again.status, 200);
  assert.equal(again.headers.get('idempotent-replayed'), 'true');
  assert.equal(again.json.id, first.json.id);
  assert.equal((await billing()).songCredits, 2);
  assert.equal((await call('GET', '/api/songs', undefined, auth(token))).json.length, 1);

  // A new key is a new song.
  assert.notEqual((await draft({ 'Idempotency-Key': 'create-2' })).json.id, first.json.id);
  await draft({ 'Idempotency-Key': 'create-3' });
  assert.equal((await billing()).songCredits, 0);
  // Replays still work at 0 credits (nothing new is bought).
  assert.equal((await draft({ 'Idempotency-Key': 'create-1' })).status, 200);
  assert.equal((await draft({ 'Idempotency-Key': 'create-4' })).status, 402);

  // Once that song is deleted, the key can't silently create (and charge for) another one.
  await call('DELETE', `/api/songs/${first.json.id}`, undefined, auth(token));
  const gone = await draft({ 'Idempotency-Key': 'create-1' });
  assert.equal(gone.status, 409);
  assert.equal(gone.json.error.code, 'idempotency_key_used');

  const bad = await draft({ 'Idempotency-Key': 'has spaces' });
  assert.equal(bad.status, 400);
  assert.equal(bad.json.error.details[0].path, 'Idempotency-Key');

  // Keys are per user: the guest's "create-1" is a different request.
  assert.equal((await call('POST', '/api/songs/draft', draftInput, { 'Idempotency-Key': 'create-1' })).status, 201);
});

test('concurrent drafts never spend more credits than the user has', async () => {
  const { call, token, draft, billing } = await setup();
  const results = await Promise.all([1, 2, 3, 4, 5].map(() => draft()));
  assert.deepEqual(results.map((r) => r.status).sort(), [201, 201, 201, 402, 402]);
  assert.equal((await billing()).songCredits, 0);
  assert.equal((await call('GET', '/api/songs', undefined, auth(token))).json.length, 3);

  // The same key sent three times at once: one song, one credit.
  const { draft: draft2, billing: billing2 } = await setup();
  const same = await Promise.all([1, 2, 3].map(() => draft2({ 'Idempotency-Key': 'tap-tap-tap' })));
  assert.deepEqual(same.map((r) => r.status).sort(), [200, 200, 201]);
  assert.equal(new Set(same.map((r) => r.json.id)).size, 1);
  assert.equal((await billing2()).songCredits, 2);
});

test('free credits top up to 3 at 00:00 UTC (no rollover)', async () => {
  const { draft, billing, setClock } = await setup();
  await draft();
  await draft();
  await draft();
  assert.equal((await draft()).status, 402);
  setClock('2026-12-01T23:59:59Z');
  assert.equal((await billing()).songCredits, 0);
  setClock('2026-12-02T00:00:00Z');
  const b = await billing();
  assert.equal(b.songCredits, 3);
  assert.equal(b.creditsResetAt, '2026-12-03T00:00:00.000Z');
  assert.equal((await draft()).status, 201);
  assert.equal((await billing()).songCredits, 2);
  // Unused credits don't pile up.
  setClock('2026-12-05T08:00:00Z');
  assert.equal((await billing()).songCredits, 3);
});

test('Pro: drafting spends no credits and is never blocked; back on Free the balance is unchanged', async () => {
  const { repo, draft, billing, userId } = await setup();
  await draft();
  await repo.setPlan(userId, 'pro');
  const b = await billing();
  assert.equal(b.plan, 'pro');
  assert.equal(b.unlimited, true);
  assert.equal(b.songCost, 0);
  for (let i = 0; i < 5; i++) assert.equal((await draft()).status, 201);
  assert.equal((await billing()).songCredits, 2);
  await repo.setPlan(userId, 'free');
  assert.deepEqual([(await billing()).plan, (await billing()).songCredits], ['free', 2]);
});

test('a failed AI draft spends nothing; the guest has credits like any free user', async () => {
  class FailingAi extends MockAi {
    override async writeSong(): Promise<never> {
      throw new Error('model down');
    }
  }
  const { draft, billing } = await setup({ ai: new FailingAi() });
  assert.equal((await draft()).status, 500);
  assert.equal((await billing()).songCredits, 3);

  const { call } = makeApp();
  assert.equal((await call('GET', '/api/billing')).json.songCredits, 3);
  assert.equal((await call('POST', '/api/songs/draft', draftInput)).status, 201);
  assert.equal((await call('GET', '/api/me')).json.billing.songCredits, 2);
});

test('signup and login responses show the effective balance', async () => {
  const { call, draft, setClock } = await setup();
  await draft();
  setClock('2026-12-02T09:00:00Z');
  const login = await call('POST', '/api/auth/login', { email: 'bill@example.test', password: 'correct horse' });
  assert.equal(login.json.user.songCredits, 3);
  assert.equal('creditsDay' in login.json.user, false);
});

test('CORS allows the Idempotency-Key header', async () => {
  const { app } = makeApp();
  const res = await app.request('/api/songs/draft', {
    method: 'OPTIONS',
    headers: { Origin: 'http://localhost:3001', 'Access-Control-Request-Method': 'POST', 'Access-Control-Request-Headers': 'idempotency-key' },
  });
  assert.match(res.headers.get('access-control-allow-headers') ?? '', /Idempotency-Key/i);
});

test('billing off (the default): songs are free, nobody is blocked, nothing is spent', async () => {
  setBillingEnabled(false);
  try {
    const { draft, billing } = await setup();
    for (let i = 0; i < 5; i++) assert.equal((await draft()).status, 201);
    const b = await billing();
    assert.equal(b.enabled, false);
    assert.equal(b.unlimited, true);
    assert.equal(b.songCost, 0);
    assert.equal(b.canCreateSong, true);
    assert.equal(b.songCredits, 3);
  } finally {
    setBillingEnabled(true);
  }
});
