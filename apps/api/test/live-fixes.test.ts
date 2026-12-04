import { after, before, test } from 'node:test';
import assert from 'node:assert/strict';
import pg from 'pg';
import { createServerlessApp } from '../src/serverless.ts';
import { migrate } from '../src/db/migrate.ts';
import { PgRepo } from '../src/db/pg-repo.ts';
import { JobRunner } from '../src/jobs.ts';
import type { Job } from '../src/jobs.ts';
import { MockMusicProvider, mockAudioUrls } from '../src/music/mock.ts';
import { renderMockTrack } from '../src/music/synth.ts';
import { PgStorage } from '../src/storage/pg.ts';
import { StorageFullError } from '../src/storage/storage.ts';
import { GUEST_USER_ID, JobFinishedError, MemoryRepo } from '../src/repo.ts';
import type { Repo } from '../src/repo.ts';
import { mockSongs } from '../src/shared.ts';
import type { Song } from '../src/shared.ts';
import { safeNext } from '../../web/src/lib/safeNext.ts';
import { BASE, draftInput, makeApp, profile } from './helpers.ts';

const privateGuests = { demoSongs: mockSongs, audioFor: (s: Song) => mockAudioUrls(BASE, s) };
const bearer = (token: string) => ({ Authorization: `Bearer ${token}` });

/** Own database next to TEST_DATABASE_URL's (other test files wipe theirs while running). Wiped. */
const base = process.env.TEST_DATABASE_URL;
const opts = { skip: base ? false : 'TEST_DATABASE_URL not set' };
let pool: pg.Pool;
let url: string;
before(async () => {
  if (!base) return;
  const u = new URL(base);
  const name = `${u.pathname.slice(1)}_fixes`;
  const admin = new pg.Pool({ connectionString: base });
  if (!(await admin.query('select 1 from pg_database where datname = $1', [name])).rowCount) await admin.query(`create database "${name}"`);
  await admin.end();
  u.pathname = `/${name}`;
  url = u.href;
  pool = new pg.Pool({ connectionString: url });
  await pool.query('drop schema public cascade; create schema public;');
  await Promise.all([migrate(pool, () => {}).catch((e) => e), migrate(pool, () => {}).catch((e) => e)]);
  await migrate(pool, () => {});
});
after(() => pool?.end());

// ---------- storage limits ----------

test('PgStorage: per-user and total limits, replacing, owner goes → recordings go', opts, async () => {
  const repo = new PgRepo(pool);
  const [a, b, d] = [await repo.createGuest(), await repo.createGuest(), await repo.createGuest()];
  const s = new PgStorage(pool, `${BASE}/api/media`, { guestBytes: 100, totalBytes: 250, guestsTotalBytes: 250 });
  const put = (key: string, n: number, userId: string, replaces?: string) => s.put(key, new Uint8Array(n), 'audio/webm', { userId, replaces });
  const full = (scope: string) => (e: unknown) => e instanceof StorageFullError && e.scope === scope;
  await put('takes/a1.webm', 60, a.id);
  await assert.rejects(put('takes/a2.webm', 60, a.id), full('user'));
  await put('takes/a2.webm', 90, a.id, 'takes/a1.webm');
  await s.delete('takes/a1.webm');
  await put('takes/a2.webm', 100, a.id); // same key: overwritten, not added
  await put('takes/b1.webm', 100, b.id);
  await assert.rejects(put('takes/d1.webm', 60, d.id), full('total'));
  await put('takes/d1.webm', 50, d.id);
  // Parallel uploads can't pass the limit together.
  await s.delete('takes/b1.webm');
  const rs = await Promise.allSettled([1, 2, 3, 4].map((i) => put(`takes/p${i}.webm`, 40, b.id)));
  assert.equal(rs.filter((r) => r.status === 'fulfilled').length, 2);
  // Parts are read like the whole thing.
  const bytes = Uint8Array.from({ length: 50 }, (_, i) => i);
  await s.put('takes/d1.webm', bytes, 'audio/webm', { userId: d.id });
  assert.deepEqual(await s.head('takes/d1.webm'), { size: 50, contentType: 'audio/webm' });
  assert.deepEqual(await s.getPart('takes/d1.webm', 10, 19), bytes.slice(10, 20));
  assert.equal(await s.head('takes/none.webm'), undefined);
  // A day's uploads are limited even when each takes the place of the last, and refused ones don't count.
  const small = new PgStorage(pool, `${BASE}/api/media`, { userDayBytes: 400 });
  await pool.query('delete from usage_counters');
  for (let i = 0; i < 4; i++) await small.put('takes/d1.webm', new Uint8Array(100), 'audio/webm', { userId: d.id });
  for (let i = 0; i < 2; i++) await assert.rejects(small.put('takes/d1.webm', new Uint8Array(100), 'audio/webm', { userId: d.id }), full('day'));
  assert.equal(Number((await pool.query('select used from usage_counters where key = $1', [`upload:${d.id}`])).rows[0].used), 400);
  await assert.rejects(new PgStorage(pool, BASE, { databaseBytes: 1000 }).put('takes/z.webm', new Uint8Array(1), 'audio/webm'), full('total'));
  await assert.rejects(new PgStorage(pool, BASE, { guestsTotalBytes: 200 }).put('takes/z.webm', new Uint8Array(101), 'audio/webm', { userId: a.id }), full('total'));
  await pool.query('delete from users where id = any($1)', [[a.id, b.id, d.id]]);
  assert.equal((await pool.query('select 1 from stored_audio')).rowCount, 0);
});

test('PgStorage: a recording is recognised on every address of the site', () => {
  const s = new PgStorage(undefined as never, 'https://a.test/api/media');
  assert.equal(s.keyForUrl('https://b.test/api/media/takes/x-1.webm?v=1'), 'takes/x-1.webm');
  assert.equal(s.keyForUrl('https://b.test/other/takes/x-1.webm'), undefined);
  assert.equal(s.keyForUrl('https://b.test/api/media/../x'), undefined);
  assert.equal(s.keyForUrl('nope'), undefined);
});

test('a full storage is a clear error', async () => {
  const { app, call, storage } = makeApp({ songs: [mockSongs[0]] });
  const take = (await call('POST', '/api/takes', { songId: mockSongs[0].id, choice: 'solo', samples: [{ tMs: 0, hz: 220 }] })).json;
  const upload = () => app.request(`/api/takes/${take.id}/audio`, { method: 'PUT', headers: { 'Content-Type': 'audio/webm' }, body: new Uint8Array(4) });
  for (const [scope, status] of [['user', 413], ['total', 507], ['day', 429]] as const) {
    storage.put = () => Promise.reject(new StorageFullError(scope, 20 * 1024 * 1024));
    const r = await upload();
    assert.equal(r.status, status);
    assert.equal(((await r.json()) as any).error.code, scope === 'day' ? 'upload_limit' : 'storage_full');
  }
});

test('a recording whose take is deleted during the upload is not left behind', async () => {
  const { app, call, storage } = makeApp({ songs: [mockSongs[0]] });
  const take = (await call('POST', '/api/takes', { songId: mockSongs[0].id, choice: 'solo', samples: [{ tMs: 0, hz: 220 }] })).json;
  const put = storage.put.bind(storage);
  storage.put = async (...a) => {
    const u = await put(...a);
    await call('DELETE', `/api/songs/${mockSongs[0].id}`);
    return u;
  };
  const r = await app.request(`/api/takes/${take.id}/audio`, { method: 'PUT', headers: { 'Content-Type': 'audio/webm' }, body: new Uint8Array(4) });
  assert.equal(r.status, 404);
  assert.equal(storage.objects.size, 0);
});

// ---------- stuck songs ----------

async function stuckSong(repo: Repo, userId: string, age: (jobId: string) => Promise<void>) {
  const song: Song = { ...mockSongs[0], id: `song-${Math.random()}`, status: 'generating', lines: [] };
  delete song.audio;
  await repo.saveSong(userId, song);
  const old = new Date(Date.now() - 180_000).toISOString();
  const job: Job = { id: `job-${song.id}`, kind: 'generate_song', userId, songId: song.id, status: 'running', progress: 45, step: 'composing', createdAt: old, updatedAt: old };
  await repo.saveJob(job);
  await age(job.id);
  return { song, job };
}

async function checkStuck(repo: Repo, userId: string, age: (jobId: string) => Promise<void>) {
  const runner = () => new JobRunner(repo, new MockMusicProvider(BASE, 30), undefined, 120_000);
  // Seen through the job
  const one = await stuckSong(repo, userId, age);
  const view = await runner().view(userId, one.job.id);
  assert.equal(view?.status, 'failed');
  assert.match(view?.error ?? '', /too long/);
  assert.equal((await repo.getSong(userId, one.song.id))?.status, 'draft');
  await assert.rejects(repo.saveJob({ ...one.job, status: 'running' }), JobFinishedError);
  // Seen through the song, then started again
  const two = await stuckSong(repo, userId, age);
  const work: Promise<unknown>[] = [];
  const r = new JobRunner(repo, new MockMusicProvider(BASE, 30), (p) => work.push(p), 120_000);
  assert.equal((await r.refresh(userId, two.song)).status, 'draft');
  const again = await r.startGeneration(userId, (await repo.getSong(userId, two.song.id))!);
  assert.equal(again.existing, false);
  await Promise.all(work);
  assert.equal((await repo.getSong(userId, two.song.id))?.status, 'ready');
  // Its song was saved, only the job's last write is missing: that is not a failure.
  const four = await stuckSong(repo, userId, age);
  await repo.saveSong(userId, { ...four.song, status: 'ready' });
  assert.equal((await runner().view(userId, four.job.id))?.status, 'done');
  // A running one is left alone
  const three = await stuckSong(repo, userId, async () => {});
  await repo.recoverStuckSong(three.song.id, 3_600_000, 'x');
  assert.equal((await repo.getSong(userId, three.song.id))?.status, 'generating');
}

test('stuck songs are freed (memory)', async () => {
  const repo = new MemoryRepo();
  await checkStuck(repo, GUEST_USER_ID, async () => {});
});

test('stuck songs are freed (postgres)', opts, async () => {
  const repo = new PgRepo(pool);
  const age = async (id: string) => {
    await pool.query('alter table jobs disable trigger jobs_touch');
    await pool.query("update jobs set updated_at = now() - interval '3 minutes' where id = $1", [id]);
    await pool.query('alter table jobs enable trigger jobs_touch');
  };
  await checkStuck(repo, (await repo.createGuest()).id, age);
});

test('a job whose last write fails keeps its song ready; one given up leaves the song alone', async () => {
  const repo = new MemoryRepo();
  const work: Promise<unknown>[] = [];
  const save = repo.saveJob.bind(repo);
  let broken = true;
  repo.saveJob = async (j) => {
    if (j.status === 'done' && broken) {
      broken = false;
      throw new Error('blip');
    }
    return save(j);
  };
  const song: Song = { ...mockSongs[0], status: 'draft' };
  delete song.audio;
  await repo.saveSong(GUEST_USER_ID, song);
  const { job } = await new JobRunner(repo, new MockMusicProvider(BASE, 5), (p) => work.push(p)).startGeneration(GUEST_USER_ID, song);
  await Promise.all(work);
  assert.equal((await repo.getSong(GUEST_USER_ID, song.id))?.status, 'ready');
  assert.equal((await repo.getJob(job.id))?.status, 'done');

  const fails: ((e: Error) => void)[] = [];
  const slow = { name: 'slow', generate: () => new Promise<never>((_, rej) => fails.push(rej)) };
  const r = new JobRunner(repo, slow as never, (p) => work.push(p), 120_000);
  const old = (await r.startGeneration(GUEST_USER_ID, song)).job;
  await new Promise((res) => setTimeout(res, 20));
  await repo.recoverStuckSong(song.id, -1, 'x');
  await r.startGeneration(GUEST_USER_ID, (await repo.getSong(GUEST_USER_ID, song.id))!);
  fails[0](new Error('late'));
  await new Promise((res) => setTimeout(res, 20));
  assert.equal((await repo.getJob(old.id))?.status, 'failed');
  assert.equal((await repo.getSong(GUEST_USER_ID, song.id))?.status, 'generating');
});

test('generating twice at once gives one job', opts, async () => {
  const work: Promise<unknown>[] = [];
  const app = createServerlessApp({ databaseUrl: url, publicBaseUrl: BASE, background: (p) => work.push(p) });
  const call = async (path: string, body: unknown, token?: string) => {
    const r = await app.request(path, { method: 'POST', headers: { 'Content-Type': 'application/json', ...(token ? bearer(token) : {}) }, body: JSON.stringify(body) });
    return { status: r.status, json: (await r.json()) as any };
  };
  const token = (await call('/api/auth/guest', {})).json.token;
  // The serverless app has AI off by design, so the words are typed.
  const song = (await call('/api/songs/draft', { ...draftInput, lyrics: { title: 'Typed', lines: [{ section: 'verse', part: 'both', text: 'Words I typed myself' }] } }, token)).json;
  const rs = await Promise.all([1, 2, 3, 4, 5].map(() => call(`/api/songs/${song.id}/generate`, {}, token)));
  assert.deepEqual(rs.map((r) => r.status), [202, 202, 202, 202, 202]);
  assert.equal(new Set(rs.map((r) => r.json.jobId)).size, 1);
  await Promise.all(work);
});

// ---------- guests ----------

test('signing up keeps the guest’s songs, takes and voice, and ends the guest session', async () => {
  const { call } = makeApp({ privateGuests });
  const g = (await call('POST', '/api/auth/guest')).json;
  const draft = (await call('POST', '/api/songs/draft', draftInput, bearer(g.token))).json;
  await call('PUT', '/api/profile/voice', profile, bearer(g.token));
  const up = await call('POST', '/api/auth/signup', { email: 'k@example.test', password: 'long-enough-1' }, bearer(g.token));
  assert.equal(up.status, 201);
  assert.equal(up.json.user.id, g.user.id);
  assert.equal(up.json.user.isGuest, false);
  const songs = (await call('GET', '/api/songs', undefined, bearer(up.json.token))).json;
  assert.ok(songs.some((s: Song) => s.id === draft.id));
  assert.ok((await call('GET', '/api/me', undefined, bearer(up.json.token))).json.voiceProfile);
  assert.equal((await call('GET', '/api/me', undefined, bearer(g.token))).status, 401);
  // Later sign-in works; signing up again while signed in to a real account is refused (merged
  // design: sign out first), while signing up with a dead session works.
  assert.equal((await call('POST', '/api/auth/login', { email: 'k@example.test', password: 'long-enough-1' })).json.user.id, g.user.id);
  const other = await call('POST', '/api/auth/signup', { email: 'l@example.test', password: 'long-enough-1' }, bearer(up.json.token));
  assert.equal(other.status, 409);
  assert.equal(other.json.error.code, 'signed_in');
  assert.equal((await call('POST', '/api/auth/signup', { email: 'm@example.test', password: 'long-enough-1' }, bearer(g.token))).status, 201);
  // A taken email leaves the guest as it was.
  const h = (await call('POST', '/api/auth/guest')).json;
  assert.equal((await call('POST', '/api/auth/signup', { email: 'K@example.test', password: 'long-enough-1' }, bearer(h.token))).status, 409);
  assert.equal((await call('GET', '/api/me', undefined, bearer(h.token))).json.user.isGuest, true);
});

test('the shared guest is never upgraded or deleted', async () => {
  const repo = new MemoryRepo({ songs: [mockSongs[0]] });
  assert.equal(await repo.upgradeGuest(GUEST_USER_ID, { email: 'x@example.test', passwordHash: 'h', displayName: 'X' }), undefined);
  await repo.deleteExpiredGuests();
  assert.ok(await repo.getUser(GUEST_USER_ID));
});

test('guests nobody can sign in as are deleted (postgres)', opts, async () => {
  const repo = new PgRepo(pool);
  const [expired, active, fresh, account] = [await repo.createGuest(), await repo.createGuest(), await repo.createGuest(), await repo.createGuest()];
  await repo.createSession(`e-${expired.id}`, expired.id, new Date(Date.now() - 1000));
  await repo.createSession(`a-${active.id}`, active.id, new Date(Date.now() + 60_000));
  await repo.createSession(`x-${account.id}`, account.id, new Date(Date.now() + 60_000));
  const up = await repo.upgradeGuest(account.id, { email: `u-${account.id}@example.test`, passwordHash: 'h', displayName: 'U' });
  assert.equal(up?.id, account.id);
  assert.equal(await repo.userIdForSession(`x-${account.id}`), undefined);
  assert.equal(await repo.upgradeGuest(account.id, { email: 'again@example.test', passwordHash: 'h', displayName: 'U' }), undefined);
  assert.equal(await repo.upgradeGuest(GUEST_USER_ID, { email: 'again@example.test', passwordHash: 'h', displayName: 'U' }), undefined);
  await pool.query("update users set created_at = now() - interval '40 days' where id = any($1)", [[expired.id, active.id, account.id, GUEST_USER_ID]]);
  await repo.saveSong(expired.id, { ...mockSongs[0], id: `song-${expired.id}`, lines: [] });
  await repo.deleteExpiredGuests();
  assert.equal(await repo.getUser(expired.id), undefined);
  for (const id of [active.id, fresh.id, account.id, GUEST_USER_ID]) assert.ok(await repo.getUser(id));
  assert.equal(await repo.getSongById(`song-${expired.id}`), undefined);
});

test('using a session keeps it going', opts, async () => {
  const repo = new PgRepo(pool);
  const g = await repo.createGuest();
  await repo.createSession(`s-${g.id}`, g.id, new Date(Date.now() + 86_400_000));
  assert.equal(await repo.userIdForSession(`s-${g.id}`), g.id);
  const until = (await pool.query('select expires_at from sessions where user_id = $1', [g.id])).rows[0].expires_at;
  assert.ok(until.getTime() > Date.now() + 29 * 86_400_000);
});

// ---------- limits ----------

test('sign-ins, sign-ups and new guests are limited per address', opts, async () => {
  const app = createServerlessApp({ databaseUrl: url, publicBaseUrl: BASE, background: () => {} });
  const post = (path: string, body: unknown, ip: string) =>
    app.request(path, { method: 'POST', headers: { 'Content-Type': 'application/json', 'x-real-ip': ip }, body: JSON.stringify(body) });
  const login = (ip: string) => post('/api/auth/login', { email: 'no@example.test', password: 'wrong-password' }, ip);
  for (let i = 0; i < 60; i++) assert.equal((await login('2001:db8:1:2::1')).status, 401);
  const r = await login('2001:db8:1:2:ffff::9');
  assert.equal(r.status, 429);
  assert.equal(((await r.json()) as any).error.code, 'too_many_requests');
  assert.equal((await login('192.0.2.1')).status, 401);
  assert.equal((await post('/api/auth/guest', {}, '2001:db8:1:2::1')).status, 201);
  // Characters the database can't store are the client's mistake.
  assert.equal((await post('/api/auth/login', { email: 'a\u0000b@example.test', password: 'x' }, '192.0.2.1')).status, 400);
});

test('songs and takes per user are limited', async () => {
  const { app: _, ...made } = makeApp({ songs: [mockSongs[0]], maxPerUser: { songs: 2, takes: 1 } });
  assert.equal((await made.call('POST', '/api/songs/draft', draftInput)).status, 201);
  const r = await made.call('POST', '/api/songs/draft', draftInput);
  assert.equal(r.status, 409);
  assert.equal(r.json.error.code, 'too_many_songs');
  const take = { songId: mockSongs[0].id, choice: 'solo', samples: [{ tMs: 0, hz: 220 }] };
  assert.equal((await made.call('POST', '/api/takes', take)).status, 201);
  assert.equal((await made.call('POST', '/api/takes', take)).json.error.code, 'too_many_takes');
});

// ---------- input limits ----------

test('POST /api/coach/plan refuses large bodies', async () => {
  const { call } = makeApp();
  assert.equal((await call('POST', '/api/coach/plan', { profile })).status, 200);
  assert.equal((await call('POST', '/api/coach/plan', { profile, recentTakes: [], pad: 'x'.repeat(600_000) })).status, 413);
});

test('over-long fields are refused', async () => {
  const { call } = makeApp({ songs: [mockSongs[0]] });
  const id = mockSongs[0].id;
  assert.equal((await call('PUT', `/api/songs/${id}`, { coverGradient: ['x'.repeat(101), '#000'] })).status, 400);
  const take = { songId: id, choice: 'solo', samples: [] };
  assert.equal((await call('POST', '/api/takes', { ...take, audioUrl: `https://a.test/${'x'.repeat(2048)}` })).status, 400);
  assert.equal((await call('POST', '/api/takes', { ...take, durationMs: 3_000_000_000 })).status, 400);
});

test('sample music stays under the 4.5 MB response limit', () => {
  assert.ok(renderMockTrack({ ...mockSongs[0], durationMs: 3_600_000 }, 'instrumental').byteLength < 4 * 1024 * 1024);
});

test('safeNext only allows paths on this site', () => {
  for (const bad of [undefined, '', 'https://evil.com', '//evil.com', '/\\evil.com', '/\t/evil.com', '/.//evil.com', '/x/..//evil.com', '\\\\evil.com', 'javascript:alert(1)', '/\\\\evil.com', '/%2e//evil.com'])
    assert.equal(safeNext(bad), '/app', String(bad));
  assert.equal(safeNext('/app/songs/1?x=2#y'), '/app/songs/1?x=2#y');
});
