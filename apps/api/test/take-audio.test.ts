import { test } from 'node:test';
import assert from 'node:assert/strict';
import { BASE, deviceGuest, draftInput, makeApp, profile } from './helpers.ts';

async function setup(opts: { maxAudioBytes?: number } = {}) {
  const ctx = makeApp(opts);
  const song = (await ctx.call('POST', '/api/songs/draft', draftInput)).json;
  const take = (await ctx.call('POST', '/api/takes', { songId: song.id, choice: 'male', samples: [], durationMs: 1000 })).json;
  const upload = (body: BodyInit, contentType?: string, headers: Record<string, string> = {}, method = 'PUT', id = take.id) =>
    ctx.app.request(`/api/takes/${id}/audio`, { method, body, headers: { ...(contentType ? { 'Content-Type': contentType } : {}), ...headers } });
  return { ...ctx, song, take, upload };
}

const audio = new Uint8Array(Array.from({ length: 100 }, (_, i) => i));

test('PUT raw audio stores it, sets audioUrl, and the media route serves it with ranges', async () => {
  const { take, upload, call, app, storage } = await setup();
  const res = await upload(audio, 'audio/webm;codecs=opus');
  assert.equal(res.status, 200);
  const saved = await res.json();
  assert.equal(saved.id, take.id);
  assert.match(saved.audioUrl, new RegExp(`^${BASE}/api/media/takes/${take.id}-[a-z0-9]+\\.webm$`));
  assert.equal((await call('GET', `/api/takes/${take.id}`)).json.audioUrl, saved.audioUrl);
  assert.equal(storage.objects.size, 1);

  const path = new URL(saved.audioUrl).pathname;
  const full = await app.request(path);
  assert.equal(full.status, 200);
  assert.equal(full.headers.get('content-type'), 'audio/webm');
  assert.equal(full.headers.get('accept-ranges'), 'bytes');
  assert.deepEqual(new Uint8Array(await full.arrayBuffer()), audio);

  const part = await app.request(path, { headers: { Range: 'bytes=10-19' } });
  assert.equal(part.status, 206);
  assert.equal(part.headers.get('content-range'), 'bytes 10-19/100');
  assert.deepEqual([...new Uint8Array(await part.arrayBuffer())], [10, 11, 12, 13, 14, 15, 16, 17, 18, 19]);
  const tail = await app.request(path, { headers: { Range: 'bytes=-5' } });
  assert.equal(tail.headers.get('content-range'), 'bytes 95-99/100');
  assert.equal((await app.request(path, { headers: { Range: 'bytes=200-' } })).status, 416);
  assert.equal((await app.request('/api/media/takes/nope.webm')).status, 404);
  assert.equal((await app.request('/api/media/..%2Fsecret')).status, 404);
});

test('multipart upload (POST, "audio" field) works and replacing deletes the old object', async () => {
  const { take, upload, storage } = await setup();
  const first = await (await upload(audio, 'audio/wav')).json();
  const form = new FormData();
  form.append('audio', new Blob([audio], { type: 'audio/mp4' }), 'take.m4a');
  const res = await upload(form, undefined, {}, 'POST');
  assert.equal(res.status, 200);
  const second = await res.json();
  assert.match(second.audioUrl, /\.m4a$/);
  assert.notEqual(second.audioUrl, first.audioUrl);
  assert.deepEqual([...storage.objects.keys()], [new URL(second.audioUrl).pathname.replace('/api/media/', '')]);
  assert.equal(storage.objects.get([...storage.objects.keys()][0])!.contentType, 'audio/mp4');
  assert.equal(second.id, take.id);
});

test('rejects non-audio types, empty bodies, missing form field and oversize uploads', async () => {
  const { upload, storage } = await setup();
  let res = await upload('<html>', 'text/html');
  assert.equal(res.status, 415);
  assert.equal((await res.json()).error.code, 'unsupported_media_type');
  assert.equal((await upload(audio.slice(0, 10))).status, 415); // no content type
  res = await upload(new Uint8Array(0), 'audio/webm');
  assert.equal((await res.json()).error.code, 'empty_audio');
  const form = new FormData();
  form.append('other', 'x');
  assert.equal((await upload(form)).status, 400);
  assert.equal(storage.objects.size, 0);

  const small = await setup({ maxAudioBytes: 64 });
  res = await small.upload(audio, 'audio/webm'); // 100 bytes > 64
  assert.equal(res.status, 413);
  assert.equal((await res.json()).error.code, 'payload_too_large');
  assert.equal(small.storage.objects.size, 0);
});

test("can't upload to another user's take or an unknown take", async () => {
  const { upload, call } = await setup();
  const { token } = (await call('POST', '/api/auth/signup', { email: 'audio@example.com', password: 'password123' })).json;
  const res = await upload(audio, 'audio/webm', { Authorization: `Bearer ${token}` });
  assert.equal(res.status, 404);
  assert.equal((await upload(audio, 'audio/webm', {}, 'PUT', 'take-missing')).status, 404);
});

test('JSON routes keep the 5 MB limit; deleting a song removes its take audio', async () => {
  const { song, upload, call, storage } = await setup();
  await upload(audio, 'audio/ogg');
  assert.equal(storage.objects.size, 1);
  assert.equal((await call('POST', '/api/takes', 'x'.repeat(5 * 1024 * 1024 + 10))).status, 413);
  assert.equal((await call('DELETE', `/api/songs/${song.id}`)).status, 204);
  assert.equal(storage.objects.size, 0);
});

// ---------- voice-test consent recording (PUT/POST /api/profile/voice/consent-audio) ----------

/** As a device guest; `anon` calls without its token (the shared guest, or signing up someone else). */
async function consentSetup(opts: { maxAudioBytes?: number; withProfile?: boolean } = {}) {
  const ctx = makeApp(opts);
  const guest = await deviceGuest(ctx);
  if (opts.withProfile !== false) assert.equal((await guest.call('PUT', '/api/profile/voice', profile)).status, 200);
  const upload = (body: BodyInit, contentType?: string, method = 'PUT', headers: Record<string, string> = {}) =>
    ctx.app.request('/api/profile/voice/consent-audio', { method, body, headers: { ...(contentType ? { 'Content-Type': contentType } : {}), ...guest.headers, ...headers } });
  return { ...ctx, anon: ctx.call, call: guest.call, guestId: guest.id, upload };
}

test('consent audio: the shared guest (no token) cannot store a voice recording', async () => {
  const { anon, app } = await consentSetup();
  assert.equal((await anon('PUT', '/api/profile/voice', profile)).status, 200);
  const res = await app.request('/api/profile/voice/consent-audio', { method: 'PUT', body: audio, headers: { 'Content-Type': 'audio/wav' } });
  assert.equal(res.status, 403);
  assert.equal((await res.json()).error.code, 'sign_in_required');
});

test('consent audio: upload sets consentAudioUrl on the profile and the media route serves it', async () => {
  const { upload, call, app, storage, guestId } = await consentSetup();
  const res = await upload(audio, 'audio/wav');
  assert.equal(res.status, 200);
  const saved = await res.json();
  assert.equal(saved.userId, guestId);
  assert.equal(saved.voiceType, profile.voiceType);
  assert.match(saved.consentAudioUrl, new RegExp(`^${BASE}/api/media/consent/${guestId}-[a-z0-9]+\\.wav$`));
  assert.equal((await call('GET', '/api/me')).json.voiceProfile.consentAudioUrl, saved.consentAudioUrl);
  assert.equal(storage.objects.size, 1);

  const media = await app.request(new URL(saved.consentAudioUrl).pathname);
  assert.equal(media.status, 200);
  assert.equal(media.headers.get('content-type'), 'audio/wav');
  assert.deepEqual(new Uint8Array(await media.arrayBuffer()), audio);
});

test('consent audio: re-upload (POST multipart) replaces and deletes the old file; re-saving the profile keeps it', async () => {
  const { upload, call, storage } = await consentSetup();
  const first = await (await upload(audio, 'audio/webm')).json();
  const form = new FormData();
  form.append('file', new Blob([audio], { type: 'audio/mp4' }), 'consent.m4a');
  const res = await upload(form, undefined, 'POST');
  assert.equal(res.status, 200);
  const second = await res.json();
  assert.match(second.consentAudioUrl, /\.m4a$/);
  assert.notEqual(second.consentAudioUrl, first.consentAudioUrl);
  assert.deepEqual([...storage.objects.keys()], [new URL(second.consentAudioUrl).pathname.replace('/api/media/', '')]);

  // A re-test saves the profile without the URL: it is kept (null counts as not sent).
  const resaved = await call('PUT', '/api/profile/voice', { ...profile, highestMidi: 70, consentAudioUrl: null });
  assert.equal(resaved.status, 200);
  assert.equal(resaved.json.highestMidi, 70);
  assert.equal(resaved.json.consentAudioUrl, second.consentAudioUrl);
  // Saving a take updates accuracy without dropping it either.
  const song = (await call('POST', '/api/songs/draft', draftInput)).json;
  await call('POST', '/api/takes', { songId: song.id, choice: 'male', samples: [], durationMs: 1000, voiceProfile: profile });
  assert.equal((await call('GET', '/api/me')).json.voiceProfile.consentAudioUrl, second.consentAudioUrl);
  assert.equal(storage.objects.size, 1);
});

test('consent audio: 409 no_voice_profile without a saved profile', async () => {
  const { upload, storage } = await consentSetup({ withProfile: false });
  const res = await upload(audio, 'audio/wav');
  assert.equal(res.status, 409);
  assert.equal((await res.json()).error.code, 'no_voice_profile');
  assert.equal(storage.objects.size, 0);
});

test('consent audio: 415 for non-audio, 400 empty_audio, 413 over the audio limit', async () => {
  const { upload, storage } = await consentSetup();
  let res = await upload('{"a":1}', 'application/json');
  assert.equal(res.status, 415);
  assert.equal((await res.json()).error.code, 'unsupported_media_type');
  res = await upload(new Uint8Array(0), 'audio/wav');
  assert.equal(res.status, 400);
  assert.equal((await res.json()).error.code, 'empty_audio');
  assert.equal(storage.objects.size, 0);

  const small = await consentSetup({ maxAudioBytes: 64 });
  res = await small.upload(audio, 'audio/wav'); // 100 bytes > 64
  assert.equal(res.status, 413);
  assert.equal((await res.json()).error.code, 'payload_too_large');
  assert.equal(small.storage.objects.size, 0);

  // The audio limit (not the 5 MB JSON limit) applies to this route.
  const big = await consentSetup();
  res = await big.upload(new Uint8Array(6 * 1024 * 1024), 'audio/wav');
  assert.equal(res.status, 200);
});

test('consent audio: deleting the voice profile deletes the recording', async () => {
  const { upload, call, app, storage } = await consentSetup();
  const saved = await (await upload(audio, 'audio/ogg')).json();
  assert.equal(storage.objects.size, 1);
  assert.equal((await call('DELETE', '/api/profile/voice')).status, 204);
  assert.equal(storage.objects.size, 0);
  assert.equal((await app.request(new URL(saved.consentAudioUrl).pathname)).status, 404);
  assert.equal((await call('GET', '/api/me')).json.voiceProfile, null);
});

test("consent audio: another user's URL sent in a profile is never deleted", async () => {
  const { upload, anon: call, storage } = await consentSetup();
  const guest = await (await upload(audio, 'audio/wav')).json();
  const { token } = (await call('POST', '/api/auth/signup', { email: 'consent@example.com', password: 'password123' })).json;
  const auth = { Authorization: `Bearer ${token}` };
  assert.equal((await call('PUT', '/api/profile/voice', { ...profile, consentAudioUrl: guest.consentAudioUrl }, auth)).status, 200);
  assert.equal((await call('DELETE', '/api/profile/voice', undefined, auth)).status, 204);
  assert.equal(storage.objects.size, 1);
});

test("a take whose client-sent audioUrl points at another user's recording never deletes it", async () => {
  const { take, upload, call, storage } = await setup();
  const victim = await (await upload(audio, 'audio/wav')).json(); // the guest's take audio
  const consent = await consentSetup();
  const victimConsent = await (await consent.upload(audio, 'audio/wav')).json();
  assert.equal(storage.objects.size, 1);

  const { token } = (await call('POST', '/api/auth/signup', { email: 'attacker@example.com', password: 'password123' })).json;
  const auth = { Authorization: `Bearer ${token}` };
  const song = (await call('POST', '/api/songs/draft', draftInput, auth)).json;
  // A take claiming the guest's recording: replacing its audio must not delete the guest's file...
  const t1 = (await call('POST', '/api/takes', { songId: song.id, choice: 'male', samples: [], audioUrl: victim.audioUrl }, auth)).json;
  assert.equal(t1.audioUrl, victim.audioUrl);
  const replaced = await upload(audio, 'audio/webm', auth, 'PUT', t1.id);
  assert.equal(replaced.status, 200);
  assert.ok(storage.objects.has(new URL(victim.audioUrl).pathname.replace('/api/media/', '')));
  // ...and neither must deleting the song (which does delete the take's own upload).
  await call('POST', '/api/takes', { songId: song.id, choice: 'male', samples: [], audioUrl: victim.audioUrl }, auth);
  assert.equal(storage.objects.size, 2);
  assert.equal((await call('DELETE', `/api/songs/${song.id}`, undefined, auth)).status, 204);
  assert.deepEqual([...storage.objects.keys()], [new URL(victim.audioUrl).pathname.replace('/api/media/', '')]);
  assert.equal((await call('GET', `/api/takes/${take.id}`)).json.audioUrl, victim.audioUrl);

  // Same for a consent recording URL used as take audio.
  const c2 = (await consent.anon('POST', '/api/auth/signup', { email: 'attacker2@example.com', password: 'password123' })).json;
  const auth2 = { Authorization: `Bearer ${c2.token}` };
  const song2 = (await consent.call('POST', '/api/songs/draft', draftInput, auth2)).json;
  await consent.call('POST', '/api/takes', { songId: song2.id, choice: 'male', samples: [], audioUrl: victimConsent.consentAudioUrl }, auth2);
  assert.equal((await consent.call('DELETE', `/api/songs/${song2.id}`, undefined, auth2)).status, 204);
  assert.equal(consent.storage.objects.size, 1);
});
