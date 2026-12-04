/** POST /api/transcribe, with OpenAI's `fetch` stubbed. No network calls are made. */
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { echoesPrompt, hasArabicScript, hasDevanagari, openAiTranscriber } from '../src/ai/transcribe.ts';
import { makeApp } from './helpers.ts';

/** `reply` answers every call; a list answers call by call (the last one repeats). */
function setup(status: number, reply: unknown, ...more: [number, unknown][]) {
  const replies: [number, unknown][] = [[status, reply], ...more];
  const requests: { url: string; auth: string | null; form: FormData }[] = [];
  const fetch = (async (url: string, init: RequestInit) => {
    requests.push({ url, auth: new Headers(init.headers).get('authorization'), form: init.body as FormData });
    const [s, r] = replies[Math.min(requests.length, replies.length) - 1];
    return new Response(JSON.stringify(r), { status: s });
  }) as unknown as typeof globalThis.fetch;
  const { app, storage } = makeApp({ transcribe: openAiTranscriber({ apiKey: 'sk-test', fetch }) });
  const send = async (body: BodyInit = new Uint8Array([1, 2, 3]), type = 'audio/webm;codecs=opus', query = '') => {
    const res = await app.request(`/api/transcribe${query}`, { method: 'POST', headers: { 'Content-Type': type }, body });
    return { status: res.status, json: (await res.json()) as any };
  };
  return { send, requests, storage };
}

test('transcribe: returns the words as spoken, without naming a language', async () => {
  const { send, requests } = setup(200, { text: ' बारिश की शाम थी \n' });
  const r = await send();
  assert.equal(r.status, 200, JSON.stringify(r.json));
  assert.deepEqual(r.json, { text: 'बारिश की शाम थी' });
  const { url, auth, form } = requests[0];
  assert.equal(url, 'https://api.openai.com/v1/audio/transcriptions');
  assert.equal(auth, 'Bearer sk-test');
  assert.equal(form.get('model'), 'gpt-4o-transcribe');
  assert.equal(form.has('language'), false);
  assert.match(String(form.get('prompt')), /Hindi in Devanagari script, not Urdu script/);
  assert.equal(requests.length, 1);
  const file = form.get('file') as File;
  assert.equal(file.name, 'speech.webm');
  assert.equal(file.size, 3);
});

test('transcribe: Safari recordings go up as m4a', async () => {
  const { send, requests } = setup(200, { text: 'hola' });
  assert.equal((await send(new Uint8Array([1]), 'audio/mp4')).status, 200);
  assert.equal((requests[0].form.get('file') as File).name, 'speech.m4a');
});

test('transcribe: silence, bad audio and AI errors have their own codes', async () => {
  for (const [status, reply, want, code] of [
    [200, { text: '  ' }, 422, 'no_speech'],
    [200, {}, 502, 'ai_bad_output'],
    [400, { error: { message: 'corrupted' } }, 422, 'audio_unreadable'],
    [401, {}, 502, 'ai_auth'],
    [429, {}, 503, 'ai_busy'],
    [500, {}, 503, 'ai_unavailable'],
  ] as const) {
    const r = await setup(status, reply).send();
    assert.deepEqual([r.status, r.json.error.code], [want, code]);
  }
});

test('transcribe: refuses non-audio and empty uploads before calling the AI', async () => {
  const { send, requests } = setup(200, { text: 'x' });
  assert.equal((await send('{}', 'application/json')).status, 415);
  assert.equal((await send(new Uint8Array())).status, 400);
  assert.equal((await send(new Uint8Array(5 * 1024 * 1024 + 1))).status, 413);
  assert.equal(requests.length, 0);
});

test('transcribe: 503 when not set up', async () => {
  const { app } = makeApp();
  const res = await app.request('/api/transcribe', { method: 'POST', headers: { 'Content-Type': 'audio/webm' }, body: new Uint8Array([1]) });
  assert.equal(res.status, 503);
  assert.equal(((await res.json()) as any).error.code, 'transcribe_not_configured');
});

const URDU = 'دل کی بات زبان پر آئی';
const HINDI = 'दिल की बात ज़ुबान पर आई';

test('transcribe: script detection', () => {
  assert.equal(hasArabicScript(URDU), true);
  assert.equal(hasArabicScript(HINDI), false);
  assert.equal(hasArabicScript('मैंने अपने best friend के साथ movie देखी'), false);
  assert.equal(hasArabicScript('ﷲ'), true); // presentation forms
  assert.equal(hasDevanagari(HINDI), true);
  assert.equal(hasDevanagari(URDU), false);
  assert.equal(hasDevanagari('We met in Mumbai'), false);
});

test('transcribe: Hindi that comes back in Urdu script is asked again in Hindi', async () => {
  const { send, requests } = setup(200, { text: URDU }, [200, { text: HINDI }]);
  const r = await send();
  assert.deepEqual([r.status, r.json], [200, { text: HINDI }]);
  assert.equal(requests.length, 2);
  assert.equal(requests[0].form.has('language'), false);
  assert.equal(requests[1].form.get('language'), 'hi');
  assert.equal(requests[1].form.get('prompt'), requests[0].form.get('prompt'));
});

test('transcribe: the first answer stays when asking again fails or is no better', async () => {
  for (const second of [[200, { text: URDU + ' ۔' }], [200, { text: '' }], [500, {}], [429, {}]] as [number, unknown][]) {
    const { send, requests } = setup(200, { text: URDU }, second);
    const r = await send();
    assert.deepEqual([r.status, r.json], [200, { text: URDU }], JSON.stringify(second));
    assert.equal(requests.length, 2);
  }
});

test('transcribe: English, Hinglish and other languages are not asked again', async () => {
  for (const text of ['We met on a rainy evening in Mumbai', 'मुझे एक रोमांटिक song चाहिए about my girlfriend', 'Nos conocimos una tarde lluviosa']) {
    const { send, requests } = setup(200, { text });
    assert.deepEqual((await send()).json, { text });
    assert.equal(requests.length, 1);
  }
});

test('transcribe: ?script=urdu wants Urdu script, and asks again in Urdu when Devanagari comes back', async () => {
  const { send, requests } = setup(200, { text: HINDI }, [200, { text: URDU }]);
  const r = await send(undefined, undefined, '?script=urdu');
  assert.deepEqual([r.status, r.json], [200, { text: URDU }]);
  assert.match(String(requests[0].form.get('prompt')), /Urdu script, not Devanagari/);
  assert.equal(requests[1].form.get('language'), 'ur');
});

test('transcribe: ?script=urdu keeps Urdu script as it is', async () => {
  const { send, requests } = setup(200, { text: URDU });
  assert.deepEqual((await send(undefined, undefined, '?script=urdu')).json, { text: URDU });
  assert.equal(requests.length, 1);
});

test('transcribe: ?script=auto sends no prompt and keeps any script; an unknown script means the default', async () => {
  const auto = setup(200, { text: URDU });
  assert.deepEqual((await auto.send(undefined, undefined, '?script=auto')).json, { text: URDU });
  assert.equal(auto.requests.length, 1);
  assert.equal(auto.requests[0].form.has('prompt'), false);

  const odd = setup(200, { text: URDU }, [200, { text: HINDI }]);
  assert.deepEqual((await odd.send(undefined, undefined, '?script=klingon')).json, { text: HINDI });
});

test('transcribe: the prompt written back (heard no words) is no speech', async () => {
  const { send } = setup(200, { text: 'Transcribe in the spoken language; never translate. Hindi in Devanagari script, not Urdu script.' });
  const r = await send();
  assert.deepEqual([r.status, r.json.error.code], [422, 'no_speech']);
  assert.equal(echoesPrompt('English words (like song, please, best friend)', 'English words (like song, please, best friend) in Latin letters'), true);
  assert.equal(echoesPrompt('please make a song for my best friend', 'English words (like song, please, best friend) in Latin letters'), false);
  assert.equal(echoesPrompt('हिंदी', 'Hindi'), false);
});
