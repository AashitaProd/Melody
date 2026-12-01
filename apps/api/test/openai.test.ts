/**
 * The live OpenAI path (AI_PROVIDER=openai), with `fetch` stubbed. No network calls are made.
 */
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { LiveAi } from '../src/ai/service.ts';
import { openAiCaller } from '../src/ai/openai.ts';
import { loadConfig } from '../src/config.ts';
import { draftInput, makeApp } from './helpers.ts';
import type { Song } from '../src/shared.ts';

type Reply = { status?: number; json: unknown; headers?: Record<string, string> };

function stubOpenAi(replies: Reply[]) {
  const requests: { url: string; headers: Headers; body: any }[] = [];
  const fetch = async (input: string | URL | Request, init?: RequestInit) => {
    const url = typeof input === 'string' ? input : input instanceof URL ? input.href : input.url;
    requests.push({ url, headers: new Headers(init?.headers), body: JSON.parse(String(init?.body)) });
    const r = replies.shift();
    if (!r) throw new Error('unexpected extra request');
    return new Response(JSON.stringify(r.json), { status: r.status ?? 200, headers: { 'content-type': 'application/json', ...r.headers } });
  };
  const ai = new LiveAi(openAiCaller({ apiKey: 'sk-test', model: 'gpt-test', fetch: fetch as typeof globalThis.fetch }), 'openai');
  return { ai, requests };
}

const reply = (data: unknown, extra: Record<string, unknown> = {}): Reply => ({
  json: {
    id: 'resp_test',
    model: 'gpt-test',
    status: 'completed',
    output: [
      { type: 'reasoning', summary: [] },
      { type: 'message', role: 'assistant', content: [{ type: 'output_text', text: JSON.stringify(data) }] },
    ],
    ...extra,
  },
});

const lyrics = {
  title: 'City Lights',
  key: 'A minor',
  lines: [
    { section: 'verse', part: 'male', text: 'Headlights painting the wet road gold' },
    { section: 'verse', part: 'female', text: 'Radio low and the windows down' },
    { section: 'chorus', part: 'both', text: 'Drive with me under city lights' },
    { section: 'chorus', part: 'both', text: 'Stay with me through the endless nights' },
  ],
};

test('openai draft: sends a strict json_schema Responses request and builds the Song', async () => {
  const { ai, requests } = stubOpenAi([reply(lyrics)]);
  const { call } = makeApp({ ai });
  const r = await call('POST', '/api/songs/draft', draftInput);
  assert.equal(r.status, 201, JSON.stringify(r.json));
  const song = r.json as Song;
  assert.equal(song.title, 'City Lights');
  assert.equal(song.key, 'A minor');
  assert.deepEqual(song.lines.map((l) => l.part), lyrics.lines.map((l) => l.part));

  const req = requests[0];
  assert.equal(req.url, 'https://api.openai.com/v1/responses');
  assert.equal(req.headers.get('authorization'), 'Bearer sk-test');
  assert.equal(req.body.model, 'gpt-test');
  assert.equal(req.body.reasoning.effort, 'medium');
  assert.equal(req.body.store, false);
  assert.match(req.body.instructions, /6–10 syllables/);
  const fmt = req.body.text.format;
  assert.equal(fmt.type, 'json_schema');
  assert.equal(fmt.strict, true);
  assert.equal(fmt.schema.$schema, undefined);
  assert.equal(fmt.schema.additionalProperties, false);
  assert.deepEqual(fmt.schema.required, ['title', 'key', 'lines']);
});

test('openai: refusal → 422, incomplete → 502, bad JSON shape → 502', async () => {
  const refused = stubOpenAi([{ json: { status: 'completed', output: [{ type: 'message', content: [{ type: 'refusal', refusal: 'no' }] }] } }]);
  assert.equal((await makeApp({ ai: refused.ai }).call('POST', '/api/songs/draft', draftInput)).status, 422);

  const cut = stubOpenAi([reply(lyrics, { status: 'incomplete', incomplete_details: { reason: 'max_output_tokens' } })]);
  const r2 = await makeApp({ ai: cut.ai }).call('POST', '/api/songs/draft', draftInput);
  assert.equal(r2.status, 502);
  assert.equal((r2.json as any).error?.code ?? (r2.json as any).code, 'ai_bad_output');

  const wrong = stubOpenAi([reply({ title: 'x' })]);
  assert.equal((await makeApp({ ai: wrong.ai }).call('POST', '/api/songs/draft', draftInput)).status, 502);
});

test('openai: HTTP errors map to the same codes as Claude', async () => {
  const busy = stubOpenAi([{ status: 429, json: { error: { message: 'slow down' } }, headers: { 'retry-after': '7' } }]);
  const r = await makeApp({ ai: busy.ai }).call('POST', '/api/songs/draft', draftInput);
  assert.equal(r.status, 503);

  const auth = stubOpenAi([{ status: 401, json: { error: { message: 'bad key' } } }]);
  assert.equal((await makeApp({ ai: auth.ai }).call('POST', '/api/songs/draft', draftInput)).status, 502);
});

test('config: AI_PROVIDER=openai needs OPENAI_API_KEY for live mode', () => {
  const quiet = console.warn;
  console.warn = () => {};
  try {
    assert.equal(loadConfig({ AI_MODE: 'live', AI_PROVIDER: 'openai' }).aiMode, 'mock');
    const cfg = loadConfig({ AI_MODE: 'live', AI_PROVIDER: 'openai', OPENAI_API_KEY: 'sk', OPENAI_MODEL: 'gpt-x' });
    assert.equal(cfg.aiMode, 'live');
    assert.equal(cfg.aiProvider, 'openai');
    assert.equal(cfg.openAiModel, 'gpt-x');
    assert.equal(loadConfig({}).aiProvider, 'anthropic');
  } finally {
    console.warn = quiet;
  }
});
