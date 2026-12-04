/**
 * PgRepo against a real Postgres. Skipped unless TEST_DATABASE_URL is set; the database is
 * wiped (public schema dropped) first, so never point it at data you want to keep.
 *   createdb songmate_test && TEST_DATABASE_URL=postgres://localhost:5432/songmate_test npm test -w api
 */
import { after, before, test } from 'node:test';
import assert from 'node:assert/strict';
import pg from 'pg';
import { migrate } from '../src/db/migrate.ts';
import { PgRepo } from '../src/db/pg-repo.ts';
import { EmailTakenError, GUEST_USER_ID, MAX_PUSH_SUBSCRIPTIONS, practiceDay } from '../src/repo.ts';
import { OutOfCreditsError, setBillingEnabled } from '../src/billing.ts';

setBillingEnabled(true);
import { mockSongs } from '../src/shared.ts';
import type { Exercise, Song } from '../src/shared.ts';
import { profile } from './helpers.ts';

const url = process.env.TEST_DATABASE_URL;
const opts = { skip: url ? false : 'TEST_DATABASE_URL not set' };
let pool: pg.Pool;
let repo: PgRepo;

before(async () => {
  if (!url) return;
  pool = new pg.Pool({ connectionString: url });
  await pool.query('drop schema public cascade; create schema public;');
  await migrate(pool, () => {});
  repo = new PgRepo(pool);
});
after(async () => {
  await pool?.end();
});

test('migrations are idempotent', opts, async () => {
  assert.deepEqual(await migrate(pool, () => {}), []);
});

test('users and sessions', opts, async () => {
  const u = await repo.createUser({ email: 'A@Example.test', passwordHash: 'h', displayName: 'A' });
  await assert.rejects(repo.createUser({ email: 'a@example.test', passwordHash: 'h', displayName: 'B' }), EmailTakenError);
  assert.equal((await repo.getUserByEmail('a@EXAMPLE.test'))?.id, u.id);
  assert.equal((await repo.getUser(GUEST_USER_ID))?.isGuest, true);
  await repo.createSession('t1', u.id, new Date(Date.now() + 60_000));
  await repo.createSession('t2', u.id, new Date(Date.now() - 1000));
  assert.equal(await repo.userIdForSession('t1'), u.id);
  assert.equal(await repo.userIdForSession('t2'), undefined);
  await repo.deleteSession('t1');
  assert.equal(await repo.userIdForSession('t1'), undefined);
});

test('songs round-trip exactly, are scoped by user, and cascade on delete', opts, async () => {
  const u = await repo.createUser({ email: 's@example.test', passwordHash: 'h', displayName: 'S' });
  const song: Song = { ...structuredClone(mockSongs[0]), audio: { full: 'http://x/full.wav', maleVocal: 'http://x/m.wav' } };
  // Word times on one line, none on the others.
  const first = song.lines[0];
  first.words = first.text.split(/\s+/).map((_, i) => ({ startMs: first.startMs + i * 300, endMs: first.startMs + i * 300 + 250 }));
  const saved = await repo.saveSong(u.id, song);
  assert.deepEqual(saved, { ...song, createdAt: new Date(song.createdAt).toISOString() });
  assert.equal(await repo.getSong(GUEST_USER_ID, song.id), undefined);
  assert.equal((await repo.getSongById(song.id))?.id, song.id);
  await assert.rejects(repo.saveSong(GUEST_USER_ID, song)); // can't take over another user's song

  const fewer = { ...saved, lines: saved.lines.slice(0, 2), status: 'draft' as const };
  delete fewer.audio;
  const edited = await repo.saveSong(u.id, fewer);
  assert.equal(edited.lines.length, 2);
  assert.equal(edited.audio, undefined);

  await repo.saveTake(u.id, { id: 'take-1', songId: song.id, choice: 'male', createdAt: new Date().toISOString(), durationMs: 1000, transpose: -2 });
  assert.equal((await repo.getTake(u.id, 'take-1'))?.transpose, -2);
  assert.equal(await repo.deleteSong(GUEST_USER_ID, song.id), false);
  assert.equal(await repo.deleteSong(u.id, song.id), true);
  assert.equal(await repo.getTake(u.id, 'take-1'), undefined);
});

test('ideas: kept exactly as sent, guarded by version, scoped by user', opts, async () => {
  const u = await repo.createUser({ email: 'i@example.test', passwordHash: 'h', displayName: 'I' });
  const id = '6f1c1c1e-3c55-4b0e-9d3a-0a2f3b4c5d6e';
  const at = (ms: number) => new Date(Date.UTC(2026, 11, 3) + ms).toISOString();
  // Half an emoji and a NUL: jsonb would refuse both.
  const idea = { id, form: { z: 'बारिश \ud83d \u0000', a: [1, { b: null }] }, songId: null, createdAt: at(0), updatedAt: at(1) };
  assert.deepEqual(await repo.saveIdea(u.id, idea, null), { status: 'saved', idea });
  assert.deepEqual(await repo.listIdeas(u.id), [idea]);
  assert.deepEqual(await repo.listIdeas(GUEST_USER_ID), []);

  // A repeat changes nothing; an unseen version is refused; the first createdAt stays.
  assert.deepEqual(await repo.saveIdea(u.id, idea, null), { status: 'saved', idea });
  assert.deepEqual(await repo.saveIdea(u.id, { ...idea, form: {}, updatedAt: at(2) }, null), { status: 'conflict', current: idea });
  const next = { ...idea, form: { a: 2 }, songId: 'song-x', updatedAt: at(2) };
  assert.deepEqual(await repo.saveIdea(u.id, { ...next, createdAt: at(9) }, at(1)), { status: 'saved', idea: next });

  // Two devices save from the same version at once: one wins. The same for a first save.
  const race = async (ideaId: string, base: string | null) =>
    (await Promise.all([3, 4, 5, 6].map((n) => repo.saveIdea(u.id, { ...next, id: ideaId, form: { n }, updatedAt: at(n) }, base)))).filter((r) => r.status === 'saved').length;
  assert.equal(await race(id, at(2)), 1);
  assert.equal(await race(id.replace('6f', '7f'), null), 1);

  await repo.deleteIdea(GUEST_USER_ID, id);
  assert.equal((await repo.listIdeas(u.id)).length, 2);
  await repo.deleteIdea(u.id, id);
  assert.deepEqual(await repo.saveIdea(u.id, { ...next, updatedAt: at(9) }, at(2)), { status: 'conflict', current: null });
  assert.equal((await repo.listIdeas(u.id)).length, 1);
});

test('voice profile upsert and exercises', opts, async () => {
  const u = await repo.createUser({ email: 'v@example.test', passwordHash: 'h', displayName: 'V' });
  await repo.saveVoiceProfile(u.id, { ...profile, userId: 'ignored' });
  const p = await repo.saveVoiceProfile(u.id, { ...profile, accuracy: 81.6 });
  assert.equal(p.userId, u.id);
  assert.equal(p.accuracy, 82);
  assert.equal(p.consentAudioUrl, undefined);
  const withConsent = await repo.saveVoiceProfile(u.id, { ...profile, consentAudioUrl: 'http://x.test/api/media/consent/a.wav' });
  assert.equal(withConsent.consentAudioUrl, 'http://x.test/api/media/consent/a.wav');
  assert.equal((await repo.getVoiceProfile(u.id))?.consentAudioUrl, 'http://x.test/api/media/consent/a.wav');
  assert.equal((await repo.saveVoiceProfile(u.id, profile)).consentAudioUrl, undefined);

  const ex: Exercise[] = [
    { id: 'ex-a', kind: 'warmup', title: 'W', description: 'd', minutes: 2, notes: [{ midi: 60, startMs: 0, durMs: 500 }] },
    { id: 'ex-b', kind: 'breath', title: 'B', description: 'd', minutes: 3 },
  ];
  const stored = await repo.replaceExercises(u.id, '2026-12-01', ex);
  assert.deepEqual(stored.map((e) => [e.id, e.done]), [['ex-a', false], ['ex-b', false]]);
  assert.deepEqual(stored[0].notes, ex[0].notes);
  assert.equal((await repo.setExerciseDone(u.id, 'ex-b', true))?.done, true);
  assert.equal(await repo.setExerciseDone(GUEST_USER_ID, 'ex-b', true), undefined);
  assert.equal((await repo.listExercises(u.id, '2026-11-30')).length, 0);
});

test('day streak counts the days in a row with a take or a finished exercise', opts, async () => {
  const guest = await repo.createGuest();
  const song = { ...structuredClone(mockSongs[1]), id: 'song-streak', lines: [] };
  await repo.saveSong(guest.id, song);
  const at = (daysAgo: number) => {
    const d = new Date();
    d.setDate(d.getDate() - daysAgo);
    return d;
  };
  const sing = (id: string, daysAgo: number) => repo.saveTake(guest.id, { id, songId: song.id, choice: 'solo', createdAt: at(daysAgo).toISOString(), durationMs: 1000 });
  const streak = async () => (await repo.getUser(guest.id))!.streakDays;
  assert.equal(await streak(), 0);
  await sing('take-s1', 0);
  await sing('take-s2', 0);
  assert.equal(await streak(), 1);
  await sing('take-s3', 1);
  await sing('take-s4', 4);
  assert.equal(await streak(), 2);
  // Day 2: only an exercise, and only once it is done. Day 3 is missing.
  const day = practiceDay(at(2));
  await repo.replaceExercises(guest.id, day, [{ id: 'ex-streak', kind: 'warmup', title: 'T', description: 'D', minutes: 2 }]);
  assert.equal(await streak(), 2);
  await repo.setExerciseDone(guest.id, 'ex-streak', true);
  assert.equal(await streak(), 3);
  // The same in every place a user comes from.
  assert.equal((await repo.upgradeGuest(guest.id, { email: 'streak@example.test', passwordHash: 'h', displayName: 'S' }))?.streakDays, 3);
  assert.equal((await repo.getUserByEmail('streak@example.test'))?.streakDays, 3);
  assert.equal((await repo.setPlan(guest.id, 'pro'))?.streakDays, 3);
});

test('one active job per song', opts, async () => {
  const u = await repo.createUser({ email: 'j@example.test', passwordHash: 'h', displayName: 'J' });
  await repo.saveSong(u.id, { ...structuredClone(mockSongs[1]), id: 'song-job' });
  const now = new Date().toISOString();
  const job = { id: 'job-1', kind: 'generate_song' as const, userId: u.id, songId: 'song-job', status: 'running' as const, progress: 10, step: 'composing' as const, createdAt: now, updatedAt: now };
  await repo.saveJob(job);
  assert.equal((await repo.activeJobForSong('song-job'))?.id, 'job-1');
  await assert.rejects(repo.saveJob({ ...job, id: 'job-2' }));
  await repo.saveJob({ ...job, status: 'done', progress: 100, step: 'done' });
  assert.equal(await repo.activeJobForSong('song-job'), undefined);
});

test('createDraftSong: spends atomically, tops up daily, replays idempotency keys, Pro spends nothing', opts, async () => {
  const u = await repo.createUser({ email: 'b@example.test', passwordHash: 'h', displayName: 'B' });
  const day = (await repo.getUser(u.id))!.creditsDay;
  const song = (id: string): Song => ({ ...structuredClone(mockSongs[1]), id, lines: mockSongs[1].lines.map((l, i) => ({ ...l, id: `${id}-l${i}` })) });

  // Five concurrent drafts against 3 credits: exactly 3 succeed.
  const results = await Promise.allSettled([1, 2, 3, 4, 5].map((i) => repo.createDraftSong(u.id, song(`song-c${i}`), { day })));
  assert.equal(results.filter((r) => r.status === 'fulfilled').length, 3);
  for (const r of results) if (r.status === 'rejected') assert.ok(r.reason instanceof OutOfCreditsError);
  assert.equal((await repo.getUser(u.id))?.songCredits, 0);
  assert.equal((await repo.listSongs(u.id)).length, 3);

  // Next day: topped up to 3; the same key twice (concurrently) creates and charges once.
  const next = new Date(Date.parse(day) + 86_400_000).toISOString().slice(0, 10);
  const [a, b] = await Promise.all([
    repo.createDraftSong(u.id, song('song-k1'), { day: next, idempotencyKey: 'k' }),
    repo.createDraftSong(u.id, song('song-k2'), { day: next, idempotencyKey: 'k' }),
  ]);
  assert.deepEqual([a.status, b.status].sort(), ['created', 'replayed']);
  const user = (await repo.getUser(u.id))!;
  assert.equal(user.songCredits, 2);
  assert.equal(user.creditsDay, next);
  const created = a.status === 'created' ? a.song.id : (b as { song: Song }).song.id;
  assert.deepEqual(await repo.songForIdempotencyKey(u.id, 'k'), { songId: created });
  assert.equal(await repo.songForIdempotencyKey(GUEST_USER_ID, 'k'), undefined);
  // The charge outlives the song (no refund) and the key stays used.
  assert.equal(await repo.deleteSong(u.id, created), true);
  assert.deepEqual(await repo.songForIdempotencyKey(u.id, 'k'), { songId: null });
  assert.equal((await repo.getUser(u.id))?.songCredits, 2);

  // Pro spends nothing, but the song is still logged.
  assert.equal((await repo.setPlan(u.id, 'pro'))?.plan, 'pro');
  await repo.createDraftSong(u.id, song('song-pro'), { day: next });
  assert.equal((await repo.getUser(u.id))?.songCredits, 2);
  const { rows } = await pool.query('select delta from credit_events where user_id = $1 order by id', [u.id]);
  assert.deepEqual(rows.map((r) => r.delta), [-1, -1, -1, -1, 0]);
});

test('tool runs round-trip, are scoped by user, and survive their song', opts, async () => {
  const u = await repo.createUser({ email: 'tools@example.test', passwordHash: 'h', displayName: 'T' });
  const song: Song = { ...structuredClone(mockSongs[0]), id: 'song-tools' };
  await repo.saveSong(u.id, song);
  const at = '2026-12-03T10:00:00.000Z';
  const run = { id: 'run-1', userId: u.id, tool: 'master' as const, source: { kind: 'song' as const, songId: song.id, name: 'half \ud83d emoji' }, params: { preset: 'warm' }, status: 'running' as const, progress: 10, step: 'Measuring', outputs: [], createdAt: at, updatedAt: at };
  await repo.createToolRun(run);
  assert.deepEqual(await repo.getToolRun(u.id, 'run-1'), run);
  assert.equal(await repo.getToolRun(GUEST_USER_ID, 'run-1'), undefined);
  const done = { ...run, status: 'done' as const, progress: 100, outputs: [{ id: 'master', label: 'Mastered', kind: 'audio' as const, url: 'http://x/a.flac' }], info: { after: { lufs: -14 } }, songId: song.id, updatedAt: '2026-12-03T10:01:00.000Z' };
  assert.equal(await repo.updateToolRun(done), true);
  assert.deepEqual(await repo.listToolRuns(u.id), [done]);
  await repo.deleteSong(u.id, song.id);
  assert.equal((await repo.getToolRun(u.id, 'run-1'))!.songId, undefined);
  await repo.deleteToolRun(GUEST_USER_ID, 'run-1');
  assert.equal((await repo.listToolRuns(u.id)).length, 1);
  await repo.deleteToolRun(u.id, 'run-1');
  assert.equal(await repo.updateToolRun(done), false);
  assert.deepEqual(await repo.listToolRuns(u.id), []);
});

test('push subscriptions move between users, stay capped, and go with their user', opts, async () => {
  const a = await repo.createUser({ email: 'push-a@example.test', passwordHash: 'h', displayName: 'A' });
  const guest = await repo.createGuest();
  const sub = { endpoint: 'https://fcm.googleapis.com/fcm/send/one', p256dh: 'BKey', auth: 'Auth' };
  await repo.savePushSubscription(guest.id, sub);
  await repo.savePushSubscription(a.id, { ...sub, auth: 'Auth2' });
  assert.deepEqual(await repo.listPushSubscriptions(guest.id), []);
  assert.deepEqual(await repo.listPushSubscriptions(a.id), [{ ...sub, auth: 'Auth2' }]);

  for (let i = 0; i < MAX_PUSH_SUBSCRIPTIONS + 2; i++) await repo.savePushSubscription(a.id, { ...sub, endpoint: `${sub.endpoint}-${i}` });
  assert.equal((await repo.listPushSubscriptions(a.id)).length, MAX_PUSH_SUBSCRIPTIONS);

  await repo.deletePushSubscription(`${sub.endpoint}-${MAX_PUSH_SUBSCRIPTIONS + 1}`, guest.id);
  assert.equal((await repo.listPushSubscriptions(a.id)).length, MAX_PUSH_SUBSCRIPTIONS, 'only its owner can remove it');
  await repo.deletePushSubscription(`${sub.endpoint}-${MAX_PUSH_SUBSCRIPTIONS + 1}`);
  assert.equal((await repo.listPushSubscriptions(a.id)).length, MAX_PUSH_SUBSCRIPTIONS - 1);

  const g2 = await repo.createGuest();
  await repo.savePushSubscription(g2.id, { ...sub, endpoint: 'https://fcm.googleapis.com/fcm/send/guest' });
  await pool.query('delete from users where id = $1', [g2.id]);
  assert.deepEqual(await repo.listPushSubscriptions(g2.id), []);
});

test('settings are made once', opts, async () => {
  assert.equal(await repo.getSetting('vapid_keys_test'), undefined);
  assert.deepEqual(await repo.initSetting('vapid_keys_test', { publicKey: 'a', privateKey: 'b' }), { publicKey: 'a', privateKey: 'b' });
  assert.deepEqual(await repo.initSetting('vapid_keys_test', { publicKey: 'c', privateKey: 'd' }), { publicKey: 'a', privateKey: 'b' });
  assert.deepEqual(await repo.getSetting('vapid_keys_test'), { publicKey: 'a', privateKey: 'b' });
});
