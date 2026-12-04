/** The GPU tools, with the music and stem services replaced by fakes. */
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { GUEST_USER_ID, MemoryRepo } from '../src/repo.ts';
import type { AceStepClient } from '../src/music/acestep.ts';
import type { StemSplitClient } from '../src/music/split.ts';
import { MemoryStorage } from '../src/storage/storage.ts';
import { mockSongs, readMidi, writeMidi } from '../src/shared.ts';
import type { LyricLine, Song, ToolId, ToolRun, ToolSource } from '../src/shared.ts';
import { ffmpegTool } from '../src/tools/audio.ts';
import { allTools } from '../src/tools/index.ts';
import { chainLines, typedLines } from '../src/tools/lyrics.ts';
import { basicPitch, dropOvertones } from '../src/tools/midi.ts';
import { ToolRunner } from '../src/tools/runner.ts';
import { voiceKey } from '../src/tools/voices.ts';
import { BASE, profile, sleep } from './helpers.ts';

const dir = mkdtempSync(join(tmpdir(), 'songmate-tools-gpu-'));
test.after(() => rmSync(dir, { recursive: true, force: true }));
function tone(name: string, seconds: number): Uint8Array {
  const p = join(dir, name);
  execFileSync('ffmpeg', ['-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'sine=220', '-t', String(seconds), '-ac', '2', p]);
  return new Uint8Array(readFileSync(p));
}

const line = (i: number, text = `line ${i}`): LyricLine => ({ id: `l${i}`, section: 'verse', text, part: 'both', startMs: i * 2000, endMs: i * 2000 + 1800, notes: [{ midi: 60, startMs: i * 2000, durMs: 500 }] });
const song: Song = { ...structuredClone(mockSongs[0]), id: 'song-g', title: 'My song', isDuet: false, status: 'ready', durationMs: 10_000, lines: [0, 1, 2, 3].map((i) => line(i)) };

async function setup(opts: { song?: Partial<Song>; four?: boolean; timer?: boolean } = {}) {
  const repo = new MemoryRepo();
  const storage = new MemoryStorage(`${BASE}/api/media`);
  const url = await storage.put('songs/song-g/a-full.wav', tone('full.wav', 10), 'audio/wav');
  await repo.saveSong(GUEST_USER_ID, { ...song, ...opts.song, audio: { full: url } });
  await storage.put(voiceKey('meera'), tone('voice.mp3', 8), 'audio/mpeg');
  const ace: { params: any; src: any }[] = [];
  const calls: string[] = [];
  const aceStep = {
    run: async (params: any, src: any) => {
      ace.push({ params, src });
      return { bytes: tone('made.wav', params.repainting_end ?? 10), contentType: 'audio/wav', result: { file: '' } };
    },
  } as unknown as AceStepClient;
  const splitter = {
    splitAudio: async (_a: Uint8Array, type: string, o: any = {}) => {
      calls.push(`split ${type}${o.four ? ' four' : ''}`);
      return { id: 'sp', sampleRate: 44100, durationMs: 10_000, tracks: { full: '/f', vocals: '/vocals', instrumental: '/instrumental', ...(o.four ? { drums: '/drums', bass: '/bass', other: '/other' } : {}) } };
    },
    convert: async (id: string, ref: Uint8Array, o: any) => {
      calls.push(`convert ${id} ${ref.length > 1000} ${o.semitones}`);
      return { id: 'c', tracks: { vocals: '/new-vocals', full: '/new-full' }, convertMs: 1 };
    },
    gate: async () => ({ tracks: { male: '/male', female: '/female' } }),
    download: async (p: string) => new TextEncoder().encode(p),
    canSplitFour: async () => opts.four ?? false,
  } as unknown as StemSplitClient;
  const timer = opts.timer ? { time: async (s: any) => s.lines.map((l: LyricLine, i: number) => ({ ...l, startMs: i * 100, endMs: i * 100 + 90 })) } : undefined;
  const runner = new ToolRunner({ repo, storage, ffmpeg: ffmpegTool() }, allTools({ repo, storage, aceStep, splitter, timer }));
  const run = async (tool: ToolId, params: object = {}, source: ToolSource = { kind: 'song', songId: 'song-g' }): Promise<ToolRun> => {
    const { id } = await runner.start(GUEST_USER_ID, tool, source, params);
    for (;;) {
      const r = await runner.get(GUEST_USER_ID, id);
      if (r.status === 'done' || r.status === 'failed') return r;
      await sleep(20);
    }
  };
  return { repo, storage, run, ace, calls, runner };
}
const ids = (r: ToolRun) => r.outputs.map((o) => o.id);

test('stems: 2 parts; 4 only when the service can', async () => {
  const t = await setup();
  const r = await t.run('stems');
  assert.deepEqual(ids(r), ['vocals', 'instrumental']);
  await assert.rejects(t.run('stems', { parts: 4 }), { status: 503 });
  const four = await setup({ four: true });
  assert.deepEqual(ids(await four.run('stems', { parts: 4 })), ['vocals', 'drums', 'bass', 'other']);
  assert.deepEqual(four.calls, ['split audio/flac four']);
});

test('change singer: an AI voice, and only voices we have', async () => {
  const t = await setup();
  const r = await t.run('singer', { voice: 'meera', semitones: -2 });
  assert.equal(r.status, 'done', r.error);
  assert.deepEqual(ids(r), ['full', 'vocals', 'instrumental']);
  assert.deepEqual(t.calls, ['split audio/flac', 'convert sp true -2']);
  for (const voice of ['kabir', 'Famous Singer', '../x']) await assert.rejects(t.run('singer', { voice }), { status: 404 });
});

test('change singer: my voice needs consent and a recording', async () => {
  const t = await setup();
  await assert.rejects(t.run('singer', { voice: 'mine' }), { code: 'no_voice_recording' });
  const url = await t.storage.put('consent/x.wav', tone('me.wav', 6), 'audio/wav');
  await t.repo.saveVoiceProfile(GUEST_USER_ID, { ...profile, consentAudioUrl: url, consentVerified: false });
  await assert.rejects(t.run('singer', { voice: 'mine' }), { code: 'no_voice_recording' });
  await t.repo.saveVoiceProfile(GUEST_USER_ID, { ...profile, consentAudioUrl: url });
  assert.equal((await t.run('singer', { voice: 'mine' })).status, 'done');
});

test('replace: repaints the chosen part, with the new words in their place', async () => {
  const t = await setup();
  const r = await t.run('replace', { startMs: 2000, endMs: 6000, lyrics: 'new one\nnew two' });
  assert.equal(r.status, 'done', r.error);
  const { params, src } = t.ace[0];
  assert.equal(params.task_type, 'repaint');
  assert.deepEqual([params.repainting_start, params.repainting_end], [2, 6]);
  assert.match(params.lyrics, /line 0\nnew one\nnew two\nline 3/);
  assert.equal(src.contentType, 'audio/wav');
  for (const p of [{ startMs: 0, endMs: 1000 }, { startMs: 0, endMs: 200_000 }]) await assert.rejects(t.run('replace', p), { name: 'ZodError' });
  assert.equal((await t.run('replace', { startMs: 60_000, endMs: 70_000 })).status, 'failed');
});

test('extend: from the end, or from earlier, with the words so far', async () => {
  const t = await setup();
  const r = await t.run('extend', { seconds: 20, lyrics: 'more words' });
  assert.equal(r.status, 'done', r.error);
  assert.equal(r.params.fromMs, 10_000);
  assert.deepEqual([t.ace[0].params.repainting_start, t.ace[0].params.repainting_end], [9, 30]);
  assert.match(t.ace[0].params.lyrics, /line 3\n\n\[Verse\]\nmore words$/);
  assert.equal(r.outputs[0].durationMs, 30_000);
  await t.run('extend', { seconds: 10, fromMs: 4000 });
  assert.deepEqual([t.ace[1].params.repainting_start, t.ace[1].params.repainting_end], [3, 14]);
  assert.doesNotMatch(t.ace[1].params.lyrics, /line 2/);
});

test('remix: another style drops the old instruments', async () => {
  const t = await setup({ song: { instruments: ['sitar'], genre: 'pop' } });
  const r = await t.run('remix', { genre: 'lofi', strength: 0.4, prompt: 'rainy night' });
  assert.equal(r.status, 'done', r.error);
  const { params } = t.ace[0];
  assert.equal(params.task_type, 'cover');
  assert.equal(params.audio_cover_strength, 0.4);
  assert.match(params.prompt, /lo-fi.*rainy night/);
  assert.doesNotMatch(params.prompt, /sitar/);
});

test('saving a longer version as a song keeps the old times and adds the new words', async () => {
  const t = await setup();
  const ext = await t.run('extend', { seconds: 10, lyrics: 'a\nb' });
  const saved = await t.run('song', { title: 'Longer' }, { kind: 'run', runId: ext.id, output: 'extended' });
  assert.equal(saved.status, 'done', saved.error);
  const s = (await t.repo.getSong(GUEST_USER_ID, saved.songId!))!;
  assert.equal(s.status, 'ready');
  assert.equal(s.durationMs, 20_000);
  assert.deepEqual(s.lines.map((l) => [l.text, l.startMs]), [['line 0', 0], ['line 1', 2000], ['line 2', 4000], ['line 3', 6000], ['a', 10_000], ['b', 15_000]]);
  assert.equal(new Set(s.lines.map((l) => l.id)).size, 6);
  assert.deepEqual(Object.keys(s.audio!).sort(), ['full', 'instrumental', 'maleVocal']);
  assert.ok(Object.values(s.audio!).every((u) => u!.includes(`songs/${s.id}/`)));
  // The result stays after the song is saved, and the original is untouched.
  assert.equal((await t.repo.getSong(GUEST_USER_ID, 'song-g'))!.lines.length, 4);
});

test('saving as a song: sung times, a duet, an imported song, and typed words', async () => {
  const timed = await setup({ timer: true });
  const a = await timed.run('song', { title: 'T' });
  assert.deepEqual((await timed.repo.getSong(GUEST_USER_ID, a.songId!))!.lines.map((l) => l.startMs), [0, 100, 200, 300]);
  const duet = await setup({ song: { isDuet: true, lines: [{ ...line(0), part: 'male' }, { ...line(1), part: 'female' }] } });
  const b = await duet.run('song', { title: 'T' });
  assert.deepEqual(Object.keys((await duet.repo.getSong(GUEST_USER_ID, b.songId!))!.audio!).sort(), ['femaleVocal', 'full', 'instrumental', 'maleVocal']);
  const imported = await setup({ song: { source: 'catalog', catalog: { videoId: 'v', artist: 'A', originalTitle: 'O', thumbnailUrl: 'u' } } });
  const c = await imported.run('song', { title: 'T', lyrics: '[Chorus]\nhello\n\nworld' });
  const s = (await imported.repo.getSong(GUEST_USER_ID, c.songId!))!;
  assert.deepEqual([s.source, s.catalog, s.lines.map((l) => l.text)], ['ai', undefined, ['hello', 'world']]);
  assert.ok(s.lines.at(-1)!.endMs <= s.durationMs);
  const none = await setup({ song: { lines: [] } });
  assert.match((await none.run('song', { title: 'T' })).error!, /words/);
});

test('chain lines: typed tags are ignored and replaced words keep the singer', () => {
  assert.deepEqual(typedLines(' [Verse]\n a \n\n b'), ['a', 'b']);
  const lines = [{ ...line(0), part: 'male' as const }, { ...line(1), part: 'female' as const }];
  const out = chainLines({ lines }, [{ tool: 'replace', params: { startMs: 2000, endMs: 4000, lyrics: 'x' } }, { tool: 'master', params: {} }]);
  assert.deepEqual(out.map((l) => [l.text, l.part]), [['line 0', 'male'], ['x', 'female']]);
});

test('audio to MIDI: real notes found by Basic Pitch, without overtones', async () => {
  const t = await setup();
  const r = await t.run('midi', { what: 'notes' });
  assert.equal(r.status, 'done', r.error);
  const out = r.outputs[0];
  assert.equal(out.kind, 'midi');
  const { bytes, ext } = await t.runner.download(GUEST_USER_ID, r.id, 'midi');
  assert.equal(ext, 'mid');
  // The fake song is a steady 220 Hz tone: A3.
  assert.ok(readMidi(bytes).notes.some((n) => n.midi === 57));
  assert.deepEqual(dropOvertones([{ midi: 60, startMs: 0, durMs: 9, amplitude: 0.8 }, { midi: 72, startMs: 10, durMs: 9, amplitude: 0.3 }, { midi: 64, startMs: 0, durMs: 9, amplitude: 0.3 }]).map((n) => n.midi), [60, 64]);
});

test('audio to MIDI: a length that is not a whole number of seconds', async () => {
  const raw = join(dir, 'tone.f32');
  const samples = Float32Array.from({ length: 22050 * 2 }, (_, i) => 0.5 * Math.sin((2 * Math.PI * 220 * i) / 22050));
  writeFileSync(raw, new Uint8Array(samples.buffer));
  assert.ok((await basicPitch(raw, 2.00044897959183)).some((n) => n.midi === 57));
});

test('edited notes are saved under a new file, and only good ones', async () => {
  const t = await setup();
  const { id } = await t.run('midi', { what: 'notes' });
  const midiKeys = () => [...t.storage.objects.keys()].filter((k) => k.startsWith('tools/'));
  const [before] = midiKeys();
  const read = await t.runner.notes(GUEST_USER_ID, id, 'midi');
  assert.ok(read.notes.length > 0);
  const notes = [{ midi: 64, startMs: 500, durMs: 250, velocity: 80 }, { midi: 60, startMs: 0, durMs: 12_000, velocity: 100 }];
  const saved = await t.runner.saveNotes(GUEST_USER_ID, id, 'midi', { bpm: 100, notes });
  assert.deepEqual(saved.info, { notes: 2, bpm: 100, edited: true });
  assert.equal(saved.outputs[0].durationMs, 12_000);
  assert.equal(midiKeys().length, 1);
  assert.notEqual(midiKeys()[0], before);
  const back = await t.runner.notes(GUEST_USER_ID, id, 'midi');
  assert.deepEqual([back.bpm, back.notes.map((n) => [n.midi, n.startMs, n.velocity])], [100, [[60, 0, 100], [64, 500, 80]]]);
  assert.deepEqual((await t.runner.download(GUEST_USER_ID, id, 'midi')).bytes, writeMidi({ bpm: 100, notes }));
  const other = await t.run('stems');
  await assert.rejects(t.runner.notes(GUEST_USER_ID, other.id, 'vocals'), { status: 404 });
  await assert.rejects(t.runner.saveNotes(GUEST_USER_ID, other.id, 'vocals', { bpm: 100, notes }), { status: 404 });
  await assert.rejects(t.runner.saveNotes('00000000-0000-0000-0000-000000000009', id, 'midi', { bpm: 100, notes }), { status: 404 });
  await t.runner.remove(GUEST_USER_ID, id);
  assert.ok(!midiKeys().some((k) => k.endsWith('.mid')));
});
