/** Studio tools: runs, uploads, downloads and mastering. Uses the real ffmpeg. */
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createApp } from '../src/app.ts';
import { MemoryRepo, GUEST_USER_ID, type StoredToolRun } from '../src/repo.ts';
import { JobRunner } from '../src/jobs.ts';
import { MockMusicProvider } from '../src/music/mock.ts';
import { MemoryStorage } from '../src/storage/storage.ts';
import { mockSongs } from '../src/shared.ts';
import type { Song, ToolRun } from '../src/shared.ts';
import { ffmpegTool, flacSeconds, toFlac } from '../src/tools/audio.ts';
import { BANDS, bandLevels, matchGains } from '../src/tools/master.ts';
import { masterTool } from '../src/tools/index.ts';
import { ToolRunner, type Tool } from '../src/tools/runner.ts';
import { MockAi } from './mock-ai.ts';
import { BASE, sleep } from './helpers.ts';

const ffmpeg = ffmpegTool();
const dir = mkdtempSync(join(tmpdir(), 'songmate-tools-test-'));
test.after(() => rmSync(dir, { recursive: true, force: true }));

/** A sound made by ffmpeg, as a file's bytes. */
function sound(name: string, source: string, filter = 'anull', seconds = 6): Uint8Array {
  const path = join(dir, name);
  execFileSync('ffmpeg', ['-loglevel', 'error', '-y', '-f', 'lavfi', '-i', source, '-af', filter, '-t', String(seconds), '-ac', '2', path]);
  return new Uint8Array(readFileSync(path));
}
const music = () => sound('music.wav', 'anoisesrc=color=pink:amplitude=0.3:seed=7', "volume='0.05+0.1*abs(sin(6*t))':eval=frame");

const song: Song = { ...structuredClone(mockSongs[0]), id: 'song-t', status: 'ready' };

async function setup(opts: { tools?: Tool[]; now?: () => Date; maxToolBytes?: number } = {}) {
  const repo = new MemoryRepo();
  const storage = new MemoryStorage(`${BASE}/api/media`);
  const url = await storage.put(`songs/${song.id}/a-full.wav`, music(), 'audio/wav');
  await repo.saveSong(GUEST_USER_ID, { ...song, audio: { full: url } });
  const runner = new ToolRunner({ repo, storage, ffmpeg, now: opts.now }, opts.tools ?? [masterTool()]);
  const app = createApp({ repo, ai: new MockAi(), jobs: new JobRunner(repo, new MockMusicProvider(BASE, 1)), config: { aiMode: 'off', musicProvider: 'mock' }, storage, tools: runner, maxToolBytes: opts.maxToolBytes });
  const call = async (method: string, path: string, body?: unknown, headers: Record<string, string> = {}) => {
    const raw = body instanceof Uint8Array;
    const res = await app.request(path, { method, headers: raw ? headers : { 'Content-Type': 'application/json', ...headers }, body: body === undefined ? undefined : raw ? (body as Uint8Array<ArrayBuffer>) : JSON.stringify(body) });
    const bytes = new Uint8Array(await res.arrayBuffer());
    let json: any;
    try {
      json = JSON.parse(new TextDecoder().decode(bytes));
    } catch {
      // not JSON
    }
    return { status: res.status, headers: res.headers, json, bytes };
  };
  const finish = async (id: string, headers = {}): Promise<ToolRun> => {
    for (let i = 0; i < 600; i++) {
      const { json } = await call('GET', `/api/tools/runs/${id}`, undefined, headers);
      if (json.status === 'done' || json.status === 'failed') return json;
      await sleep(50);
    }
    throw new Error('the run did not finish');
  };
  const signUp = async (email: string) => {
    const { json } = await call('POST', '/api/auth/signup', { email, password: 'password1' });
    return { Authorization: `Bearer ${json.token}` };
  };
  return { repo, storage, runner, call, finish, signUp };
}

const fromSong = { kind: 'song', songId: song.id };

test('masters a song to streaming loudness with safe peaks, and downloads it in each format', async () => {
  const t = await setup();
  const started = await t.call('POST', '/api/tools/runs', { tool: 'master', source: fromSong, params: { preset: 'warm' } });
  assert.equal(started.status, 202);
  assert.equal(started.json.source.name, song.title);
  assert.equal(started.json.userId, undefined);
  const run = await t.finish(started.json.id);
  assert.equal(run.status, 'done', run.error);
  const info = run.info as any;
  assert.ok(info.before.lufs < -20, `before ${info.before.lufs}`);
  assert.ok(Math.abs(info.after.lufs + 14) <= 0.5, `after ${info.after.lufs}`);
  assert.ok(info.after.peakDb <= -0.9, `peak ${info.after.peakDb}`);

  // Measured on the file itself, not only as reported.
  const flac = await t.call('GET', `/api/tools/runs/${run.id}/outputs/master/download`);
  assert.equal(flac.headers.get('content-type'), 'audio/flac');
  assert.ok(Math.abs(flacSeconds(flac.bytes)! - 6) < 0.01);
  for (const [format, magic] of [['mp3', undefined], ['wav', 'RIFF']] as const) {
    const d = await t.call('GET', `/api/tools/runs/${run.id}/outputs/master/download?format=${format}`);
    assert.equal(d.status, 200);
    assert.match(d.headers.get('content-disposition')!, new RegExp(`\\.${format}"`));
    if (magic) assert.equal(new TextDecoder().decode(d.bytes.slice(0, 4)), magic);
    assert.ok(d.bytes.length > 50_000);
  }
  assert.equal((await t.call('GET', `/api/tools/runs/${run.id}/outputs/master/download?format=exe`)).status, 400);
});

test('reaches the louder target too', async () => {
  const t = await setup();
  const { json } = await t.call('POST', '/api/tools/runs', { tool: 'master', source: fromSong, params: { loudness: 'loud', preset: 'punchy' } });
  const run = await t.finish(json.id);
  const info = run.info as any;
  assert.ok(Math.abs(info.after.lufs + 11) <= 0.5, `after ${info.after.lufs}`);
  assert.ok(info.after.peakDb <= -0.9, `peak ${info.after.peakDb}`);
});

test('a reference song sets the tone and the loudness', async () => {
  const t = await setup();
  const auth = await t.signUp('ref@example.test');
  const up = async (bytes: Uint8Array, name: string) => (await t.call('POST', `/api/tools/uploads?name=${name}`, bytes, { ...auth, 'Content-Type': 'audio/wav' })).json;
  const mine = await up(music(), 'Mine');
  const dark = await up(sound('dark.wav', 'anoisesrc=color=brown:amplitude=0.5:seed=3'), 'Dark');
  const { json } = await t.call('POST', '/api/tools/runs', { tool: 'master', source: { kind: 'upload', uploadId: mine.uploadId, name: 'Mine' }, params: { reference: { kind: 'upload', uploadId: dark.uploadId } } }, auth);
  const run = await t.finish(json.id, auth);
  assert.equal(run.status, 'done', run.error);
  const out = await t.call('GET', `/api/tools/runs/${run.id}/outputs/master/download?format=wav`, undefined, auth);
  const tilt = async (bytes: Uint8Array, ext: string) => {
    const { writeFile } = await import('node:fs/promises');
    const { monoSamples } = await import('../src/tools/audio.ts');
    const p = join(dir, `tilt.${ext}`);
    await writeFile(p, bytes);
    const levels = bandLevels(await monoSamples(ffmpeg, p, join(dir, 'tilt.f32')));
    const avg = (lo: number, hi: number) => {
      const xs = levels.filter((_, i) => BANDS[i] >= lo && BANDS[i] <= hi);
      return xs.reduce((a, b) => a + b, 0) / xs.length;
    };
    return avg(100, 400) - avg(4000, 10000);
  };
  assert.ok((await tilt(out.bytes, 'wav')) > (await tilt(music(), 'wav')) + 4, 'the result should be darker');
});

test('match gains: level difference is ignored, tone difference is kept within 6 dB', () => {
  const flat = BANDS.map(() => 10);
  assert.ok(matchGains(flat, BANDS.map(() => 30)).every((g) => Math.abs(g) < 1e-9));
  const steep = matchGains(flat, BANDS.map((_, i) => i * 3));
  assert.equal(Math.min(...steep), -6);
  assert.equal(Math.max(...steep), 6);
});

test('silent audio fails with a clear message', async () => {
  const t = await setup();
  const url = await t.storage.put('songs/song-s/a-full.wav', sound('silent.wav', 'anullsrc'), 'audio/wav');
  await t.repo.saveSong(GUEST_USER_ID, { ...song, id: 'song-s', audio: { full: url } });
  const { json } = await t.call('POST', '/api/tools/runs', { tool: 'master', source: { kind: 'song', songId: 'song-s' } });
  const run = await t.finish(json.id);
  assert.equal(run.status, 'failed');
  assert.match(run.error!, /silent/);
  assert.deepEqual(run.outputs, []);
});

test('uploads: sign in needed, unreadable, too short and too large are refused', async () => {
  const t = await setup({ maxToolBytes: 2 * 1024 * 1024 });
  const wav = { 'Content-Type': 'audio/wav' };
  assert.equal((await t.call('POST', '/api/tools/uploads', music(), wav)).status, 403);
  const auth = { ...(await t.signUp('up@example.test')), ...wav };
  const ok = await t.call('POST', '/api/tools/uploads?name=My%20song', music(), auth);
  assert.equal(ok.status, 201);
  assert.equal(ok.json.name, 'My song');
  assert.equal(ok.json.durationMs, 6000);
  assert.equal((await t.call('POST', '/api/tools/uploads', new TextEncoder().encode('not audio at all'), auth)).json.error.code, 'unreadable_audio');
  assert.match((await t.call('POST', '/api/tools/uploads', sound('short.wav', 'sine=440', 'anull', 1), auth)).json.error.message, /too short/);
  assert.equal((await t.call('POST', '/api/tools/uploads', new Uint8Array(2 * 1024 * 1024 + 1), auth)).status, 413);
  assert.equal((await t.call('POST', '/api/tools/uploads', music(), { ...auth, 'Content-Type': 'text/plain' })).status, 415);
});

test('a playlist dressed up as audio is not opened', async () => {
  const { writeFileSync } = await import('node:fs');
  const real = join(dir, 'secret.wav');
  execFileSync('ffmpeg', ['-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'sine=440', '-t', '5', real]);
  for (const [name, text] of [
    ['list.mp3', `ffconcat version 1.0\nfile '${real}'\n`],
    ['list.m4a', `#EXTM3U\n#EXTINF:5,\nfile://${real}\n#EXT-X-ENDLIST\n`],
  ]) {
    const p = join(dir, name);
    writeFileSync(p, text);
    await assert.rejects(toFlac(ffmpeg, p, name.split('.')[1], join(dir, 'out.flac')));
  }
});

test("another user's songs, uploads and runs can't be used or seen", async () => {
  const t = await setup();
  const a = await t.signUp('a@example.test');
  const b = await t.signUp('b@example.test');
  const up = (await t.call('POST', '/api/tools/uploads', music(), { ...a, 'Content-Type': 'audio/wav' })).json;
  const source = { kind: 'upload', uploadId: up.uploadId };
  assert.equal((await t.call('POST', '/api/tools/runs', { tool: 'master', source }, b)).status, 404);
  assert.equal((await t.call('POST', '/api/tools/runs', { tool: 'master', source: fromSong }, b)).status, 404);
  assert.equal((await t.call('POST', '/api/tools/runs', { tool: 'master', source: fromSong, params: { reference: source } })).status, 404);
  const run = (await t.call('POST', '/api/tools/runs', { tool: 'master', source }, a)).json;
  assert.equal((await t.finish(run.id, a)).status, 'done');
  assert.equal((await t.call('GET', `/api/tools/runs/${run.id}`, undefined, b)).status, 404);
  assert.equal((await t.call('GET', `/api/tools/runs/${run.id}/outputs/master/download`, undefined, b)).status, 404);
  assert.equal((await t.call('POST', '/api/tools/runs', { tool: 'master', source: { kind: 'run', runId: run.id, output: 'master' } }, b)).status, 404);
  assert.deepEqual((await t.call('GET', '/api/tools/runs', undefined, b)).json.runs, []);
  await t.call('DELETE', `/api/tools/runs/${run.id}`, undefined, b);
  assert.equal((await t.call('GET', `/api/tools/runs/${run.id}`, undefined, a)).status, 200);
  // A result can be used again.
  const again = (await t.call('POST', '/api/tools/runs', { tool: 'master', source: { kind: 'run', runId: run.id, output: 'master' } }, a)).json;
  assert.equal((await t.finish(again.id, a)).status, 'done');
});

test('deleting a run removes its files, and the upload once nothing uses it', async () => {
  const t = await setup();
  const auth = await t.signUp('d@example.test');
  const up = (await t.call('POST', '/api/tools/uploads', music(), { ...auth, 'Content-Type': 'audio/wav' })).json;
  const start = async () => {
    const r = (await t.call('POST', '/api/tools/runs', { tool: 'master', source: { kind: 'upload', uploadId: up.uploadId } }, auth)).json;
    return t.finish(r.id, auth);
  };
  const [one, two] = [await start(), await start()];
  const keys = () => [...t.storage.objects.keys()].filter((k) => k.startsWith('tools/')).length;
  assert.equal(keys(), 3);
  assert.equal((await t.call('DELETE', `/api/tools/runs/${one.id}`, undefined, auth)).status, 204);
  assert.equal(keys(), 2);
  await t.call('DELETE', `/api/tools/runs/${two.id}`, undefined, auth);
  assert.equal(keys(), 0);
});

/** A tool that waits until it is told to go on. */
function slowTool(gpu: boolean) {
  const log: string[] = [];
  let release = () => {};
  const gate = new Promise<void>((r) => (release = r));
  const tool: Tool = {
    id: 'remix',
    gpu,
    parse: (p) => p as Record<string, unknown>,
    async run(ctx) {
      log.push('start');
      await ctx.put({ id: 'x', label: 'X' }, new Uint8Array([1]), 'mp3');
      await gate;
      ctx.progress('More', 50);
      await ctx.put({ id: 'y', label: 'Y' }, new Uint8Array([1]), 'mp3');
      log.push('end');
    },
  };
  return { tool, log, release };
}

test('GPU tools run one at a time, and each person has a limit', async () => {
  const s = slowTool(true);
  const t = await setup({ tools: [s.tool] });
  const start = () => t.call('POST', '/api/tools/runs', { tool: 'remix', source: fromSong });
  const ids: string[] = [];
  for (let i = 0; i < 5; i++) ids.push((await start()).json.id);
  assert.equal((await start()).json.error.code, 'too_many_runs');
  await sleep(600);
  assert.deepEqual(s.log, ['start']);
  s.release();
  for (const id of ids) assert.equal((await t.finish(id)).status, 'done');
  assert.deepEqual(s.log, Array.from({ length: 5 }, () => ['start', 'end']).flat());
});

test('a run deleted while running leaves no files behind', async () => {
  const s = slowTool(false);
  const t = await setup({ tools: [s.tool] });
  const { json } = await t.call('POST', '/api/tools/runs', { tool: 'remix', source: fromSong });
  while (!s.log.length) await sleep(20);
  await sleep(50);
  await t.call('DELETE', `/api/tools/runs/${json.id}`);
  s.release();
  await sleep(300);
  assert.deepEqual([...t.storage.objects.keys()].filter((k) => k.startsWith('tools/')), []);
  assert.deepEqual((await t.call('GET', '/api/tools/runs')).json.runs, []);
});

test('a run that went quiet (the API restarted) is shown as failed', async () => {
  const t = await setup();
  const run: StoredToolRun = { id: 'run-00000000-0000-0000-0000-000000000000', userId: GUEST_USER_ID, tool: 'master', source: { kind: 'song', songId: song.id }, params: {}, status: 'running', progress: 40, step: 'x', outputs: [], createdAt: '2026-01-01T00:00:00.000Z', updatedAt: '2026-01-01T00:00:00.000Z' };
  await t.repo.createToolRun(run);
  const { json } = await t.call('GET', `/api/tools/runs/${run.id}`);
  assert.equal(json.status, 'failed');
  assert.match(json.error, /restarted/);
});

test('bad requests', async () => {
  const s = slowTool(false);
  const t = await setup({ tools: [masterTool(), { ...s.tool, unavailable: () => 'The music computer is off.' }] });
  const { json: listed } = await t.call('GET', '/api/tools');
  assert.deepEqual([listed.voices, listed.fourStems], [[], false]);
  assert.deepEqual(listed.tools, [{ id: 'master', available: true }, { id: 'remix', available: false, reason: 'The music computer is off.' }]);
  assert.equal((await t.call('POST', '/api/tools/runs', { tool: 'remix', source: fromSong })).status, 503);
  assert.equal((await t.call('POST', '/api/tools/runs', { tool: 'nope', source: fromSong })).status, 404);
  assert.equal((await t.call('POST', '/api/tools/runs', { tool: 'master', source: fromSong, params: { preset: 'nope' } })).status, 400);
  assert.equal((await t.call('POST', '/api/tools/runs', { tool: 'master', source: { kind: 'upload', uploadId: '../../etc' } })).status, 400);
  await t.repo.saveSong(GUEST_USER_ID, { ...song, id: 'song-d', status: 'draft' });
  assert.equal((await t.call('POST', '/api/tools/runs', { tool: 'master', source: { kind: 'song', songId: 'song-d' } })).json.error.code, 'no_audio');
});
