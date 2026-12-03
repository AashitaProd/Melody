/** POST /api/transcribe, with OpenAI's `fetch` stubbed. No network calls are made. */
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { openAiTranscriber } from '../src/ai/transcribe.ts';
import { makeApp } from './helpers.ts';

function setup(status: number, reply: unknown) {
  const requests: { url: string; auth: string | null; form: FormData }[] = [];
  const fetch = (async (url: string, init: RequestInit) => {
    requests.push({ url, auth: new Headers(init.headers).get('authorization'), form: init.body as FormData });
    return new Response(JSON.stringify(reply), { status });
  }) as unknown as typeof globalThis.fetch;
  const { app, storage } = makeApp({ transcribe: openAiTranscriber({ apiKey: 'sk-test', fetch }) });
  const send = async (body: BodyInit = new Uint8Array([1, 2, 3]), type = 'audio/webm;codecs=opus') => {
    const res = await app.request('/api/transcribe', { method: 'POST', headers: { 'Content-Type': type }, body });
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
