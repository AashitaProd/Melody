/**
 * The live (Claude) path, exercised against a real Anthropic SDK client whose `fetch`
 * is stubbed. No network calls are made.
 */
import { test } from 'node:test';
import assert from 'node:assert/strict';
import Anthropic from '@anthropic-ai/sdk';
import { LiveAi } from '../src/ai/service.ts';
import { FALLBACK_BETA, MODEL } from '../src/ai/claude.ts';
import { draftInput, makeApp, profile } from './helpers.ts';
import { linesForChoice, midiToHz } from '../src/shared.ts';
import type { Song } from '../src/shared.ts';

interface Captured {
  url: string;
  headers: Headers;
  body: any;
}

type Reply = { status?: number; json: unknown; headers?: Record<string, string> };

/** A real SDK client whose HTTP layer returns canned replies in order and records each request. */
function stubClient(replies: Reply[]) {
  const requests: Captured[] = [];
  const fetch = async (input: string | URL | Request, init?: RequestInit) => {
    const url = typeof input === 'string' ? input : input instanceof URL ? input.href : input.url;
    requests.push({ url, headers: new Headers(init?.headers), body: JSON.parse(String(init?.body)) });
    const r = replies.shift();
    if (!r) throw new Error('unexpected extra request');
    return new Response(JSON.stringify(r.json), {
      status: r.status ?? 200,
      headers: { 'content-type': 'application/json', 'request-id': 'req_test', ...r.headers },
    });
  };
  const client = new Anthropic({ apiKey: 'test-key', fetch: fetch as typeof globalThis.fetch, maxRetries: 0 });
  return { client, requests };
}

const message = (data: unknown, extra: Record<string, unknown> = {}) => ({
  json: {
    id: 'msg_test',
    type: 'message',
    role: 'assistant',
    model: MODEL,
    content: [{ type: 'text', text: JSON.stringify(data) }],
    stop_reason: 'end_turn',
    stop_sequence: null,
    usage: { input_tokens: 10, output_tokens: 10 },
    ...extra,
  },
});

const lyrics = {
  title: 'City Lights',
  key: 'A minor',
  lines: [
    { section: 'verse', part: 'male', text: 'Headlights painting the wet road gold' },
    { section: 'verse', part: 'male', text: 'Your hand in mine against the cold' },
    { section: 'verse', part: 'female', text: 'Radio low and the windows down' },
    { section: 'verse', part: 'female', text: 'We were the only two in town' },
    { section: 'chorus', part: 'both', text: 'Drive with me under city lights' },
    { section: 'chorus', part: 'both', text: 'Stay with me through the endless nights' },
  ],
};

test('live draft: sends the right request and builds the Song from structured output', async () => {
  const { client, requests } = stubClient([message(lyrics)]);
  const { call } = makeApp({ ai: new LiveAi(client) });
  const r = await call('POST', '/api/songs/draft', { ...draftInput, language: 'hinglish', voiceProfile: profile });
  assert.equal(r.status, 201, JSON.stringify(r.json));
  const song = r.json as Song;
  assert.equal(song.title, 'City Lights');
  assert.equal(song.key, 'A minor');
  assert.equal(song.status, 'draft');
  assert.deepEqual(song.lines.map((l) => l.part), lyrics.lines.map((l) => l.part));
  assert.ok(song.lines.every((l) => l.notes.length > 0));

  assert.equal(requests.length, 1);
  const req = requests[0];
  assert.match(req.url, /\/v1\/messages(\?|$)/);
  assert.ok(req.headers.get('anthropic-beta')?.split(',').includes(FALLBACK_BETA));
  assert.equal(req.body.model, 'claude-opus-5-5');
  assert.equal(req.body.fallbacks, 'default');
  assert.equal(req.body.output_config.effort, 'medium');
  assert.equal(req.body.output_config.format.type, 'json_schema');
  assert.ok(req.body.output_config.format.schema.properties.lines);
  assert.equal(req.body.thinking, undefined, 'no thinking param');
  assert.equal(req.body.betas, undefined, 'betas go in the header, not the body');
  assert.equal(req.body.messages.length, 1);
  assert.equal(req.body.messages[0].role, 'user', 'no assistant prefill');
  assert.match(req.body.messages[0].content, /<thoughts>\nLate night drives/);
  assert.match(req.body.messages[0].content, /Hinglish/);
  assert.match(req.body.system, /mukhda = "chorus", antara = "verse"/);
});

test('live draft: solo forces "both", an invalid key falls back', async () => {
  const { client } = stubClient([message({ ...lyrics, key: 'H dorian' })]);
  const { call } = makeApp({ ai: new LiveAi(client) });
  const r = await call('POST', '/api/songs/draft', { ...draftInput, isDuet: false });
  assert.equal(r.status, 201);
  assert.ok(r.json.lines.every((l: any) => l.part === 'both'));
  assert.equal(r.json.key, 'C major');
});

test('refusal → 422 with a friendly message', async () => {
  const { client } = stubClient([message({}, { content: [], stop_reason: 'refusal', stop_details: { type: 'refusal', category: 'cyber' } })]);
  const { call } = makeApp({ ai: new LiveAi(client) });
  const r = await call('POST', '/api/songs/draft', draftInput);
  assert.equal(r.status, 422);
  assert.equal(r.json.error.code, 'ai_refused');
  assert.match(r.json.error.message, /rephras/);
});

test('rate limit → 503 with Retry-After; auth error → 502; server error → 503', async () => {
  const err = (status: number, type: string, headers?: Record<string, string>) => ({ status, headers, json: { type: 'error', error: { type, message: 'nope' } } });
  const { client } = stubClient([err(429, 'rate_limit_error', { 'retry-after': '7' }), err(401, 'authentication_error'), err(529, 'overloaded_error')]);
  const { call } = makeApp({ ai: new LiveAi(client) });

  const r1 = await call('POST', '/api/songs/draft', draftInput);
  assert.equal(r1.status, 503);
  assert.equal(r1.json.error.code, 'ai_busy');
  assert.equal(r1.headers.get('retry-after'), '7');

  const r2 = await call('POST', '/api/songs/draft', draftInput);
  assert.equal(r2.status, 502);
  assert.equal(r2.json.error.code, 'ai_auth');

  const r3 = await call('POST', '/api/songs/draft', draftInput);
  assert.equal(r3.status, 503);
  assert.equal(r3.json.error.code, 'ai_unavailable');
});

test('output that fails the schema → 502 ai_bad_output; truncated output too', async () => {
  const { client } = stubClient([message({ title: 'x' }), message(lyrics, { stop_reason: 'max_tokens' })]);
  const { call } = makeApp({ ai: new LiveAi(client) });
  const r1 = await call('POST', '/api/songs/draft', draftInput);
  assert.equal(r1.status, 502);
  assert.equal(r1.json.error.code, 'ai_bad_output');
  const r2 = await call('POST', '/api/songs/draft', draftInput);
  assert.equal(r2.status, 502);
});

test('live take: LLM tips replace rule tips (effort low); an LLM failure keeps the take', async () => {
  const tips = ['On “Drive with me”, breathe before the line and land the first note softly.', 'Try transpose -1 for the chorus.'];
  const { client, requests } = stubClient([
    message(lyrics),
    message({ tips }),
    { status: 500, json: { type: 'error', error: { type: 'api_error', message: 'boom' } } },
  ]);
  const { call } = makeApp({ ai: new LiveAi(client) });
  const song = (await call('POST', '/api/songs/draft', draftInput)).json as Song;
  const samples = linesForChoice(song.lines, 'female').flatMap((l) => l.notes.map((n) => ({ tMs: n.startMs + 10, hz: midiToHz(n.midi) })));

  const t1 = await call('POST', '/api/takes', { songId: song.id, choice: 'female', samples, voiceProfile: profile });
  assert.equal(t1.status, 201);
  assert.deepEqual(t1.json.score.tips, tips);
  assert.equal(requests[1].body.output_config.effort, 'low');
  assert.match(requests[1].body.messages[0].content, /Per-line results/);

  const t2 = await call('POST', '/api/takes', { songId: song.id, choice: 'female', samples });
  assert.equal(t2.status, 201, 'take is saved even when coaching fails');
  assert.ok(t2.json.score.tips.length >= 1);
  assert.notDeepEqual(t2.json.score.tips, tips);
});

test('live coach plan: keeps valid exercises, drops invented tricky spots, adds notes', async () => {
  const { client } = stubClient([message(lyrics), message({ tips: ['Sing it.'] })]);
  const { call } = makeApp({ ai: new LiveAi(client) });
  const song = (await call('POST', '/api/songs/draft', draftInput)).json as Song;
  const take = (await call('POST', '/api/takes', { songId: song.id, choice: 'male', samples: [] })).json; // all missed → tricky spots
  const spot = take.score.trickySpots[0];
  const { client: c2, requests: r2 } = stubClient([
    message({
      exercises: [
        { kind: 'warmup', title: 'Lip trills', description: 'Slide C3 to G3.', minutes: 2, songId: null, lineId: null },
        { kind: 'tricky-spot', title: 'Fix the entry', description: 'Loop at 0.85x.', minutes: 4, songId: song.id, lineId: spot },
        { kind: 'tricky-spot', title: 'Invented', description: 'Not a real line.', minutes: 4, songId: 'song-x', lineId: 'song-x-l9' },
        { kind: 'range', title: 'Stretch', description: 'Up to F#4.', minutes: 99, songId: null, lineId: null },
      ],
    }),
  ]);
  const app2 = makeApp({ ai: new LiveAi(c2), songs: [song] });
  const r = await app2.call('POST', '/api/coach/plan', { profile, recentTakes: [take] });
  assert.equal(r.status, 200, JSON.stringify(r.json));
  assert.deepEqual(r.json.map((e: any) => e.kind), ['warmup', 'tricky-spot', 'range']);
  assert.equal(r.json[1].lineId, spot);
  assert.ok(r.json[1].notes.length > 0);
  assert.equal(r.json[2].minutes, 15, 'minutes clamped');
  assert.equal(r2[0].body.output_config.effort, 'medium');
  assert.match(r2[0].body.messages[0].content, new RegExp(`lineId=${spot}`));
});
