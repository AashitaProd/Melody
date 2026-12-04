import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createECDH, randomBytes } from 'node:crypto';
import webpush from 'web-push';
import { isPushEndpoint, messages } from '../src/notify.ts';
import type { Notifier, PushMessage } from '../src/notify.ts';
import { PushNotifier, vapidSubject } from '../src/push.ts';
import type { PushSend } from '../src/push.ts';
import { GUEST_USER_ID, MAX_PUSH_SUBSCRIPTIONS, MemoryRepo } from '../src/repo.ts';
import { JobRunner } from '../src/jobs.ts';
import { MockMusicProvider } from '../src/music/mock.ts';
import type { MusicProvider } from '../src/music/provider.ts';
import { mockSongs } from '../src/shared.ts';
import type { Song } from '../src/shared.ts';
import { BASE, makeApp, sleep } from './helpers.ts';

const FCM = 'https://fcm.googleapis.com/fcm/send/abc:def';
const APPLE = 'https://web.push.apple.com/QGx2';

/** Keys like a real browser's, so web-push can encrypt for them. */
function browserKeys() {
  const ecdh = createECDH('prime256v1');
  ecdh.generateKeys();
  return { p256dh: ecdh.getPublicKey().toString('base64url'), auth: randomBytes(16).toString('base64url') };
}

/** A Notifier that records what it was asked to send. */
function recorder() {
  const sent: { userId: string; message: PushMessage }[] = [];
  const push: Notifier = {
    publicKey: 'BPublicKeyForTests',
    async send(userId, message) {
      sent.push({ userId, message });
      return 1;
    },
  };
  return { push, sent };
}

const bearer = (token: string) => ({ Authorization: `Bearer ${token}` });
const privateGuests = { demoSongs: [], audioFor: () => undefined };

test('only real push services are accepted as endpoints', () => {
  for (const ok of [
    FCM,
    'https://android.googleapis.com/gcm/send/x',
    'https://updates.push.services.mozilla.com/wpush/v2/x',
    APPLE,
    'https://wns2-par02p.notify.windows.com/w/?token=x',
  ]) {
    assert.ok(isPushEndpoint(ok), ok);
  }
  for (const bad of [
    'http://fcm.googleapis.com/fcm/send/x',
    'https://fcm.googleapis.com:8443/x',
    'https://fcm.googleapis.com.evil.test/x',
    'https://evilfcm.googleapis.com.test/x',
    'https://user:pw@fcm.googleapis.com/x',
    'https://localhost/x',
    'https://127.0.0.1/x',
    'https://169.254.169.254/latest',
    'https://storage.googleapis.com/x',
    'not a url',
  ]) {
    assert.ok(!isPushEndpoint(bad), bad);
  }
});

test('the VAPID subject is never localhost', () => {
  assert.equal(vapidSubject({}), 'https://melody.aashita.ai');
  assert.equal(vapidSubject({ PUBLIC_BASE_URL: 'http://localhost:8787' }), 'https://melody.aashita.ai');
  assert.equal(vapidSubject({ PUBLIC_BASE_URL: 'https://localhost:8787' }), 'https://melody.aashita.ai');
  assert.equal(vapidSubject({ PUBLIC_BASE_URL: 'https://melody.example.test/' }), 'https://melody.example.test');
  assert.equal(vapidSubject({ VAPID_SUBJECT: 'mailto:team@example.test', PUBLIC_BASE_URL: 'https://x.test' }), 'mailto:team@example.test');
});

test('keys are made once and kept; usable env keys win, broken ones are ignored', async () => {
  const repo = new MemoryRepo();
  const a = await PushNotifier.open(repo, { env: {} });
  const b = await PushNotifier.open(repo, { env: {} });
  assert.equal(a.publicKey, b.publicKey, 'the same key after a restart');
  assert.match(a.publicKey, /^[A-Za-z0-9_-]{87}$/);

  const own = webpush.generateVAPIDKeys();
  const fromEnv = await PushNotifier.open(repo, { env: { VAPID_PUBLIC_KEY: own.publicKey, VAPID_PRIVATE_KEY: own.privateKey } });
  assert.equal(fromEnv.publicKey, own.publicKey);

  const broken = await PushNotifier.open(repo, { env: { VAPID_PUBLIC_KEY: own.publicKey } });
  assert.equal(broken.publicKey, a.publicKey, 'half a pair falls back to the stored keys');
});

test('a message is encrypted and signed for every browser of the user, and dead browsers are removed', async () => {
  const repo = new MemoryRepo();
  const user = await repo.createGuest();
  const other = await repo.createGuest();
  const phone = { endpoint: APPLE, ...browserKeys() };
  const laptop = { endpoint: FCM, ...browserKeys() };
  const gone = { endpoint: 'https://fcm.googleapis.com/fcm/send/gone', ...browserKeys() };
  const flaky = { endpoint: 'https://updates.push.services.mozilla.com/wpush/v2/flaky', ...browserKeys() };
  for (const s of [phone, laptop, gone, flaky]) await repo.savePushSubscription(user.id, s);
  await repo.savePushSubscription(other.id, { endpoint: 'https://fcm.googleapis.com/fcm/send/other', ...browserKeys() });

  const requests: ReturnType<typeof webpush.generateRequestDetails>[] = [];
  const send: PushSend = async (sub, payload, options) => {
    if (sub.endpoint === gone.endpoint) throw Object.assign(new Error('Gone'), { statusCode: 410 });
    if (sub.endpoint === flaky.endpoint) throw Object.assign(new Error('Busy'), { statusCode: 503 });
    // What web-push would post: this throws on a key or subject it can't use.
    requests.push(webpush.generateRequestDetails(sub, payload, options));
  };
  const push = await PushNotifier.open(repo, { env: { PUBLIC_BASE_URL: 'https://melody.example.test' }, send });
  const sent = await push.send(user.id, messages.test());

  assert.equal(sent, 2);
  assert.deepEqual(requests.map((r) => r.endpoint).sort(), [APPLE, FCM].sort());
  for (const r of requests) {
    assert.ok(Buffer.isBuffer(r.body) && r.body.length > 0, 'the payload is encrypted');
    assert.ok(!r.body.toString().includes('Notifications are on'), 'and not readable on the way');
    assert.equal(r.headers['Content-Encoding'], 'aes128gcm');
    assert.equal(r.headers.TTL, 86400);
    assert.equal(r.headers.Urgency, 'high');
    const jwt = /^vapid t=([^,]+), k=(.+)$/.exec(r.headers.Authorization)!;
    assert.equal(jwt[2], push.publicKey);
    const claims = JSON.parse(Buffer.from(jwt[1].split('.')[1], 'base64url').toString());
    assert.equal(claims.sub, 'https://melody.example.test');
    assert.equal(claims.aud, new URL(r.endpoint).origin);
  }
  const left = (await repo.listPushSubscriptions(user.id)).map((s) => s.endpoint);
  assert.ok(!left.includes(gone.endpoint), 'a 410 removes the browser');
  assert.ok(left.includes(flaky.endpoint), 'a busy push service does not');
  assert.equal((await repo.listPushSubscriptions(other.id)).length, 1, 'other users are left alone');
});

test('a browser moves to whoever signs in there, and each user keeps only the newest ones', async () => {
  const repo = new MemoryRepo();
  const a = await repo.createGuest();
  const b = await repo.createGuest();
  const keys = browserKeys();
  await repo.savePushSubscription(a.id, { endpoint: FCM, ...keys });
  await repo.savePushSubscription(b.id, { endpoint: FCM, ...keys });
  assert.equal((await repo.listPushSubscriptions(a.id)).length, 0);
  assert.equal((await repo.listPushSubscriptions(b.id)).length, 1);

  for (let i = 0; i < MAX_PUSH_SUBSCRIPTIONS + 3; i++) await repo.savePushSubscription(b.id, { endpoint: `${FCM}-${i}`, ...keys });
  const mine = await repo.listPushSubscriptions(b.id);
  assert.equal(mine.length, MAX_PUSH_SUBSCRIPTIONS);
  assert.equal(mine[0].endpoint, `${FCM}-${MAX_PUSH_SUBSCRIPTIONS + 2}`, 'newest first');

  await repo.deletePushSubscription(mine[0].endpoint, a.id);
  assert.equal((await repo.listPushSubscriptions(b.id)).length, MAX_PUSH_SUBSCRIPTIONS, 'someone else cannot remove it');
  await repo.deletePushSubscription(mine[0].endpoint, b.id);
  assert.equal((await repo.listPushSubscriptions(b.id)).length, MAX_PUSH_SUBSCRIPTIONS - 1);
});

test('push routes: key, subscribe, unsubscribe and a test message', async () => {
  const { push, sent } = recorder();
  const { call, repo } = makeApp({ privateGuests, push });
  const guest = (await call('POST', '/api/auth/guest')).json;
  const auth = bearer(guest.token);
  const sub = { endpoint: FCM, keys: browserKeys(), expirationTime: null };

  assert.deepEqual((await call('GET', '/api/push/key', undefined, auth)).json, { publicKey: 'BPublicKeyForTests' });
  assert.equal((await call('POST', '/api/push/subscriptions', sub, auth)).status, 204);
  assert.equal((await call('POST', '/api/push/subscriptions', sub, auth)).status, 204, 'saving again is fine');
  assert.deepEqual(await repo.listPushSubscriptions(guest.user.id), [{ endpoint: FCM, ...sub.keys }]);

  const local = await call('POST', '/api/push/subscriptions', { ...sub, endpoint: 'https://127.0.0.1:8040/api/admin' }, auth);
  assert.equal(local.status, 400);
  assert.equal(local.json.error.code, 'validation_error');
  assert.equal((await call('POST', '/api/push/subscriptions', { ...sub, keys: { p256dh: 'not base64!', auth: 'x' } }, auth)).status, 400);
  assert.equal((await call('POST', '/api/push/subscriptions', sub)).status, 401, 'needs a session');

  const t = await call('POST', '/api/push/test', undefined, auth);
  assert.deepEqual(t.json, { sent: 1 });
  assert.deepEqual(sent, [{ userId: guest.user.id, message: messages.test() }]);

  assert.equal((await call('DELETE', '/api/push/subscriptions', { endpoint: FCM }, auth)).status, 204);
  assert.equal((await call('DELETE', '/api/push/subscriptions', { endpoint: FCM }, auth)).status, 204, 'already gone is fine');
  assert.deepEqual(await repo.listPushSubscriptions(guest.user.id), []);
});

test('the shared guest gets no notifications, and servers without push say so', async () => {
  const { push } = recorder();
  const shared = makeApp({ push });
  const r = await shared.call('POST', '/api/push/subscriptions', { endpoint: FCM, keys: browserKeys() });
  assert.equal(r.status, 403);
  assert.equal(r.json.error.code, 'sign_in_required');
  assert.equal((await shared.repo.listPushSubscriptions(GUEST_USER_ID)).length, 0);

  const none = makeApp();
  assert.equal((await none.call('GET', '/api/push/key')).status, 503);
  assert.equal((await none.call('GET', '/api/push/key')).json.error.code, 'push_unavailable');
});

test('test messages are limited per user', async () => {
  const { push } = recorder();
  const { call } = makeApp({ privateGuests, push });
  const auth = bearer((await call('POST', '/api/auth/guest')).json.token);
  for (let i = 0; i < 10; i++) assert.equal((await call('POST', '/api/push/test', undefined, auth)).status, 200);
  assert.equal((await call('POST', '/api/push/test', undefined, auth)).status, 429);
});

/** A user with a draft song of their own, and a runner that reports to `push`. */
async function setupJob(provider: MusicProvider) {
  const { push, sent } = recorder();
  const repo = new MemoryRepo();
  const user = await repo.createGuest();
  const song: Song = { ...structuredClone(mockSongs[0]), id: 'song-push', title: 'Saath Chalein', status: 'draft' };
  delete song.audio;
  await repo.saveSong(user.id, song);
  const jobs = new JobRunner(repo, provider, undefined, undefined, push);
  return { repo, user, song, jobs, sent };
}

async function waitFor<T>(check: () => T | undefined): Promise<T> {
  for (let i = 0; i < 300; i++) {
    const v = check();
    if (v) return v;
    await sleep(10);
  }
  throw new Error('timed out');
}

test('the owner is told when their song is ready', async () => {
  const { user, song, jobs, sent } = await setupJob(new MockMusicProvider(BASE, 30));
  await jobs.startGeneration(user.id, song);
  const n = await waitFor(() => sent[0]);
  assert.equal(n.userId, user.id);
  assert.deepEqual(n.message, { title: 'Your song is ready', body: '“Saath Chalein” is ready to sing.', url: '/app/songs/song-push', tag: 'song-push' });
  await sleep(30);
  assert.equal(sent.length, 1, 'once');
});

test('the owner is told when making the song fails', async () => {
  const broken: MusicProvider = {
    name: 'broken',
    async generate() {
      throw new Error('GPU went away');
    },
  };
  const { user, song, jobs, sent } = await setupJob(broken);
  await jobs.startGeneration(user.id, song);
  const n = await waitFor(() => sent[0]);
  assert.equal(n.message.title, 'Your song could not be made');
  assert.equal(n.message.url, '/app/songs/song-push/generating');
  assert.ok(!n.message.body.includes('GPU'), 'no internal errors on the lock screen');
});

test('a notification that cannot be sent does not change how the job ended', async () => {
  const { repo, user, song } = await setupJob(new MockMusicProvider(BASE, 30));
  const angry: Notifier = {
    publicKey: 'k',
    async send() {
      throw new Error('push is down');
    },
  };
  const jobs = new JobRunner(repo, new MockMusicProvider(BASE, 30), undefined, undefined, angry);
  const { job } = await jobs.startGeneration(user.id, song);
  for (let i = 0; i < 100 && (await repo.getJob(job.id))?.status !== 'done'; i++) await sleep(10);
  assert.equal((await repo.getJob(job.id))?.status, 'done');
  assert.equal((await repo.getSong(user.id, song.id))?.status, 'ready');
});

test('imports tell the owner too, with the reason when they fail', async () => {
  const ok = await setupJob(new MockMusicProvider(BASE, 30));
  const catalogSong: Song = { ...ok.song, source: 'catalog', catalog: { videoId: 'abcdefghijk' } as Song['catalog'], status: 'generating' };
  await ok.repo.saveSong(ok.user.id, catalogSong);
  await ok.jobs.startImport(ok.user.id, catalogSong, async () => ({ patch: {}, discard: async () => {} }));
  const done = await waitFor(() => ok.sent[0]);
  assert.equal(done.message.title, 'Your song is ready');
  assert.equal(done.message.url, '/app/catalog/abcdefghijk');

  const bad = await setupJob(new MockMusicProvider(BASE, 30));
  await bad.repo.saveSong(bad.user.id, catalogSong);
  await bad.jobs.startImport(bad.user.id, catalogSong, async () => {
    throw new Error('No lyrics were found for this song.');
  });
  const failed = await waitFor(() => bad.sent[0]);
  assert.equal(failed.message.title, 'Your song could not be downloaded');
  assert.equal(failed.message.body, '“Saath Chalein”: No lyrics were found for this song.');
});
