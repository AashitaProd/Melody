/**
 * Runs studio tools in the background. Each run works in its own temp folder, saves its files under
 * tools/<run id>-, and keeps its progress in the repo. GPU tools wait for each other.
 */
import { randomUUID } from 'node:crypto';
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { readMidi, writeMidi } from '../shared.ts';
import type { MidiData, Song, ToolId, ToolOutput, ToolRun, ToolSource, ToolStatus, ToolUpload } from '../shared.ts';
import type { Repo, StoredToolRun } from '../repo.ts';
import { songAudioPrefix } from '../music/acestep.ts';
import { renderMockTrack } from '../music/synth.ts';
import { contentTypeForKey, type AudioStorage } from '../storage/storage.ts';
import { HttpError, notFound } from '../errors.ts';
import { checkedSeconds, ENCODER, toFlac, ToolError, type DownloadFormat, type Ffmpeg } from './audio.ts';

/** A running run says it is alive this often; one silent for STALE_MS died with the API. */
const BEAT_MS = 10_000;
const STALE_MS = 60_000;
const MAX_ACTIVE = 5;
const INTERRUPTED = 'The server restarted while this was running. Please try again.';

export interface ToolContext {
  run: StoredToolRun;
  /** Scratch folder, deleted afterwards. */
  dir: string;
  ffmpeg: Ffmpeg;
  /** The source as 44.1 kHz stereo FLAC. */
  input: string;
  seconds: number;
  /** The song it all started from, when there is one and it still exists. */
  song?: Song;
  /** The runs between that song and this one, oldest first. */
  chain: ToolRun[];
  /** Another source of the same user, as a FLAC file in `dir`. */
  load(source: ToolSource): Promise<{ path: string; seconds: number }>;
  progress(step: string, progress: number): void;
  /** Saves a file (a path or its bytes) as a result of this run. */
  put(out: Pick<ToolOutput, 'id' | 'label'> & { kind?: ToolOutput['kind']; durationMs?: number }, file: string | Uint8Array, ext: string): Promise<void>;
}

export interface Tool {
  id: ToolId;
  gpu: boolean;
  /** Why this server can't run it; undefined when it can. */
  unavailable?(): string | undefined;
  /** Checks what the client sent. Throws a ZodError or HttpError. */
  parse(params: unknown, userId: string): Promise<Record<string, unknown>> | Record<string, unknown>;
  /** Other sources named in the params; checked before the run starts. */
  sources?(params: Record<string, unknown>): ToolSource[];
  run(ctx: ToolContext): Promise<{ info?: Record<string, unknown>; songId?: string } | void>;
}

class Deleted extends Error {}

/** At most `size` at once, first come first served. */
class Lane {
  private free: number;
  private waiting: (() => void)[] = [];
  constructor(size: number) {
    this.free = size;
  }
  async run<T>(fn: () => Promise<T>): Promise<T> {
    if (this.free > 0) this.free--;
    else await new Promise<void>((r) => this.waiting.push(r));
    try {
      return await fn();
    } finally {
      const next = this.waiting.shift();
      if (next) next();
      else this.free++;
    }
  }
}

const uploadKey = (userId: string, uploadId: string) => `tools/up-${userId}-${uploadId}.flac`;
const active = (r: ToolRun) => r.status === 'queued' || r.status === 'running';
const publicRun = ({ userId: _, ...run }: StoredToolRun): ToolRun => run;

export class ToolRunner {
  private tools: Map<ToolId, Tool>;
  private gpu = new Lane(1);
  private cpu = new Lane(2);

  constructor(
    private deps: { repo: Repo; storage: AudioStorage; ffmpeg: Ffmpeg; now?: () => Date; staleMs?: number },
    tools: Tool[],
  ) {
    this.tools = new Map(tools.map((t) => [t.id, t]));
  }

  status(): ToolStatus[] {
    return [...this.tools.values()].map((t) => {
      const reason = t.unavailable?.();
      return reason ? { id: t.id, available: false, reason } : { id: t.id, available: true };
    });
  }

  // ---------- uploads ----------

  async upload(userId: string, name: string, bytes: Uint8Array, ext: string): Promise<ToolUpload> {
    const { flac, seconds } = await this.withTemp(async (dir) => {
      const input = join(dir, `in.${ext}`);
      const output = join(dir, 'out.flac');
      await writeFile(input, bytes);
      await toFlac(this.deps.ffmpeg, input, ext, output).catch((err) => {
        if (err instanceof ToolError) throw err;
        throw new ToolError("We couldn't read any sound in this file.");
      });
      const flac = new Uint8Array(await readFile(output));
      return { flac, seconds: checkedSeconds(flac) };
    }).catch((err) => {
      if (err instanceof ToolError) throw new HttpError(422, 'unreadable_audio', err.message);
      throw err;
    });
    const uploadId = randomUUID();
    const url = await this.deps.storage.put(uploadKey(userId, uploadId), flac, 'audio/flac');
    return { uploadId, name, durationMs: Math.round(seconds * 1000), url };
  }

  // ---------- runs ----------

  async start(userId: string, toolId: ToolId, source: ToolSource, rawParams: unknown): Promise<ToolRun> {
    const tool = this.tools.get(toolId);
    if (!tool) throw notFound('Tool', toolId);
    const reason = tool.unavailable?.();
    if (reason) throw new HttpError(503, 'tool_unavailable', reason);
    const params = await tool.parse(rawParams ?? {}, userId);
    const named = { ...source, name: (await this.find(userId, source)).name };
    for (const s of tool.sources?.(params) ?? []) await this.find(userId, s);
    if ((await this.list(userId)).filter(active).length >= MAX_ACTIVE) {
      throw new HttpError(409, 'too_many_runs', `You already have ${MAX_ACTIVE} tools running. Wait for one to finish.`);
    }
    const now = this.time();
    const run: StoredToolRun = {
      id: `run-${randomUUID()}`,
      userId,
      tool: toolId,
      source: named,
      params,
      status: 'queued',
      progress: 0,
      step: 'Waiting to start',
      outputs: [],
      createdAt: now,
      updatedAt: now,
    };
    await this.deps.repo.createToolRun(run);
    void this.execute(tool, structuredClone(run));
    return publicRun(run);
  }

  async list(userId: string): Promise<ToolRun[]> {
    const runs = await this.deps.repo.listToolRuns(userId);
    return Promise.all(runs.map(async (r) => publicRun(await this.checkAlive(r))));
  }

  async get(userId: string, id: string): Promise<ToolRun> {
    const run = await this.deps.repo.getToolRun(userId, id);
    if (!run) throw notFound('Run', id);
    return publicRun(await this.checkAlive(run));
  }

  /** Removes the run and its files; a running one stops at its next step. */
  async remove(userId: string, id: string): Promise<void> {
    const run = await this.deps.repo.getToolRun(userId, id);
    if (!run) return;
    await this.deps.repo.deleteToolRun(userId, id);
    await this.deleteOutputs(run);
    const source = run.source;
    if (source.kind === 'upload') {
      const others = await this.deps.repo.listToolRuns(userId, 10_000);
      if (!others.some((r) => JSON.stringify([r.source, r.params]).includes(source.uploadId))) await this.deleteKey(uploadKey(userId, source.uploadId));
    }
  }

  /** A result as a file to download. */
  async download(userId: string, id: string, outputId: string, format?: DownloadFormat): Promise<{ bytes: Uint8Array; ext: string; name: string }> {
    const run = await this.get(userId, id);
    const out = run.outputs.find((o) => o.id === outputId);
    const key = out && this.deps.storage.keyForUrl(out.url);
    const stored = key ? await this.deps.storage.get(key) : undefined;
    if (!out || !key || !stored) throw notFound('File', outputId);
    const ext = key.split('.').pop()!;
    const name = `${run.source.name ?? 'Melody'} - ${out.label}`;
    if (out.kind === 'midi' || !format || format === ext) return { bytes: stored.bytes, ext, name };
    const bytes = await this.withTemp(async (dir) => {
      const input = join(dir, `in.${ext}`);
      const output = join(dir, `out.${format}`);
      await writeFile(input, stored.bytes);
      await this.deps.ffmpeg(['-i', input, '-map_metadata', '-1', ...ENCODER[format], output]);
      return new Uint8Array(await readFile(output));
    });
    return { bytes, ext: format, name };
  }

  // ---------- notes ----------

  private async midiOutput(userId: string, id: string, outputId: string) {
    const run = await this.deps.repo.getToolRun(userId, id);
    const out = run?.outputs.find((o) => o.id === outputId && o.kind === 'midi');
    const key = out && this.deps.storage.keyForUrl(out.url);
    if (!run || run.status !== 'done' || !out || !key?.startsWith(`tools/${run.id}-`)) throw notFound('File', outputId);
    return { run, out, key };
  }

  /** The notes of a MIDI result. */
  async notes(userId: string, id: string, outputId: string): Promise<MidiData> {
    const { key } = await this.midiOutput(userId, id, outputId);
    const stored = await this.deps.storage.get(key);
    if (!stored) throw notFound('File', outputId);
    return readMidi(stored.bytes);
  }

  /** Replaces the notes of a MIDI result. Saved under a new name, because browsers keep files for a year. */
  async saveNotes(userId: string, id: string, outputId: string, data: MidiData): Promise<ToolRun> {
    const { run, out, key } = await this.midiOutput(userId, id, outputId);
    const newKey = `tools/${run.id}-${outputId}-${randomUUID()}.mid`;
    const url = await this.deps.storage.put(newKey, writeMidi(data), contentTypeForKey(newKey));
    const end = data.notes.reduce((last, n) => Math.max(last, n.startMs + n.durMs), 0);
    const updated: StoredToolRun = {
      ...run,
      outputs: run.outputs.map((o) => (o === out ? { ...o, url, durationMs: Math.max(o.durationMs ?? 0, end) } : o)),
      info: { ...run.info, notes: data.notes.length, bpm: data.bpm, edited: true },
      updatedAt: this.time(),
    };
    if (!(await this.deps.repo.updateToolRun(updated))) {
      await this.deleteKey(newKey);
      throw notFound('Run', id);
    }
    await this.deleteKey(key);
    return publicRun(updated);
  }

  // ---------- sources ----------

  /** The bytes of a source, its name, and the song it came from. Throws an HttpError when it can't be used. */
  private async find(userId: string, source: ToolSource): Promise<{ name: string; song?: Song; chain: ToolRun[]; load: () => Promise<{ bytes: Uint8Array; ext: string }> }> {
    const { repo, storage } = this.deps;
    const stored = (key: string) => async () => {
      const obj = await storage.get(key);
      if (!obj) throw new ToolError('The audio is missing. It may have been deleted.');
      return { bytes: obj.bytes, ext: key.split('.').pop()!.toLowerCase() };
    };
    if (source.kind === 'song') {
      const song = await repo.getSong(userId, source.songId);
      if (!song) throw notFound('Song', source.songId);
      const url = song.audio?.full;
      if (song.status !== 'ready' || !url) throw new HttpError(409, 'no_audio', 'This song has no music yet. Make the music first.');
      const key = storage.keyForUrl(url);
      if (key?.startsWith(songAudioPrefix(song.id))) return { name: song.title, song, chain: [], load: stored(key) };
      if (new URL(url).pathname.startsWith('/api/audio/mock/')) return { name: song.title, song, chain: [], load: async () => ({ bytes: renderMockTrack(song, 'full'), ext: 'wav' }) };
      throw new HttpError(409, 'no_audio', "This song's music is not stored on this server.");
    }
    if (source.kind === 'upload') {
      const key = uploadKey(userId, source.uploadId);
      if (!(await storage.get(key))) throw notFound('Upload', source.uploadId);
      // The name comes from the client, like the file itself.
      return { name: source.name || 'My recording', chain: [], load: stored(key) };
    }
    const run = await repo.getToolRun(userId, source.runId);
    const out = run?.outputs.find((o) => o.id === source.output && o.kind === 'audio');
    const key = out && storage.keyForUrl(out.url);
    if (!run || !out || !key?.startsWith(`tools/${run.id}-`)) throw notFound('Result', source.output);
    return { name: `${run.source.name ?? 'My recording'} (${out.label})`, ...(await this.origin(userId, run)), load: stored(key) };
  }

  /** The song a chain of runs started from, and the runs, oldest first. */
  private async origin(userId: string, run: ToolRun): Promise<{ song?: Song; chain: ToolRun[] }> {
    const chain = [run];
    for (let hop = 0; hop < 50; hop++) {
      const source: ToolSource = chain[0].source;
      if (source.kind === 'song') return { song: await this.deps.repo.getSong(userId, source.songId), chain };
      const parent = source.kind === 'run' ? await this.deps.repo.getToolRun(userId, source.runId) : undefined;
      // A recording, or a link of the chain was deleted: nothing more is known.
      if (!parent) return { chain };
      chain.unshift(parent);
    }
    return { chain };
  }

  private async loadSource(userId: string, source: ToolSource, dir: string, name: string) {
    const found = await this.find(userId, source);
    const { bytes, ext } = await found.load();
    const input = join(dir, `${name}-in.${ext}`);
    const path = join(dir, `${name}.flac`);
    await writeFile(input, bytes);
    await toFlac(this.deps.ffmpeg, input, ext, path);
    return { path, seconds: checkedSeconds(new Uint8Array(await readFile(path))), song: found.song, chain: found.chain };
  }

  // ---------- running ----------

  private async execute(tool: Tool, run: StoredToolRun) {
    let deleted = false;
    let writes: Promise<unknown> = Promise.resolve();
    // One write at a time, so an old progress never lands after a newer one.
    const save = (patch: Partial<StoredToolRun> = {}) => {
      Object.assign(run, patch, { updatedAt: this.time() });
      const snapshot = structuredClone(run);
      writes = writes.then(async () => {
        if (!(await this.deps.repo.updateToolRun(snapshot))) deleted = true;
      });
      return writes;
    };
    const quietly = (patch?: Partial<StoredToolRun>) => void save(patch).catch((err) => {
      writes = Promise.resolve();
      console.warn(`[tools] ${run.id} could not save progress:`, err instanceof Error ? err.message : err);
    });
    const beat = setInterval(() => quietly(), BEAT_MS);
    const stopIfDeleted = () => {
      if (deleted) throw new Deleted();
    };
    try {
      await (tool.gpu ? this.gpu : this.cpu).run(() =>
        this.withTemp(async (dir) => {
          stopIfDeleted();
          await save({ status: 'running', step: 'Opening the audio', progress: 1 });
          stopIfDeleted();
          const source = await this.loadSource(run.userId, run.source, dir, 'source');
          let extra = 0;
          const result = await tool.run({
            run,
            dir,
            ffmpeg: this.deps.ffmpeg,
            input: source.path,
            seconds: source.seconds,
            song: source.song,
            chain: source.chain,
            load: (s) => this.loadSource(run.userId, s, dir, `extra${extra++}`),
            progress: (step, progress) => {
              stopIfDeleted();
              quietly({ step, progress: Math.round(Math.max(run.progress, Math.min(99, progress))) });
            },
            put: async (out, file, ext) => {
              stopIfDeleted();
              const bytes = typeof file === 'string' ? new Uint8Array(await readFile(file)) : file;
              const key = `tools/${run.id}-${out.id}.${ext}`;
              const url = await this.deps.storage.put(key, bytes, contentTypeForKey(key));
              run.outputs.push({ kind: 'audio', ...out, url });
            },
          });
          await save({ status: 'done', step: 'Done', progress: 100, ...(result?.info ? { info: result.info } : {}), ...(result?.songId ? { songId: result.songId } : {}) });
          stopIfDeleted();
        }),
      );
    } catch (err) {
      await this.deleteOutputs(run);
      if (err instanceof Deleted) return;
      const known = err instanceof ToolError || err instanceof HttpError;
      console.error(`[tools] ${run.tool} ${run.id} failed:`, err instanceof Error ? err.message : err);
      writes = writes.catch(() => {});
      await save({ status: 'failed', error: known ? err.message : "It didn't work this time. Please try again.", outputs: [] }).catch(() => {});
    } finally {
      clearInterval(beat);
    }
  }

  private async checkAlive(run: StoredToolRun): Promise<StoredToolRun> {
    const now = this.time();
    if (!active(run) || Date.parse(now) - Date.parse(run.updatedAt) < (this.deps.staleMs ?? STALE_MS)) return run;
    const failed: StoredToolRun = { ...run, status: 'failed', error: INTERRUPTED, outputs: [], updatedAt: now };
    await this.deps.repo.updateToolRun(failed);
    await this.deleteOutputs(run);
    return failed;
  }

  private async deleteOutputs(run: ToolRun) {
    for (const o of run.outputs) {
      const key = this.deps.storage.keyForUrl(o.url);
      if (key?.startsWith(`tools/${run.id}-`)) await this.deleteKey(key);
    }
  }

  private async deleteKey(key: string) {
    await this.deps.storage.delete(key).catch((err) => console.warn(`[tools] could not delete ${key}:`, err instanceof Error ? err.message : err));
  }

  private time() {
    return (this.deps.now?.() ?? new Date()).toISOString();
  }

  private async withTemp<T>(fn: (dir: string) => Promise<T>): Promise<T> {
    const dir = await mkdtemp(join(tmpdir(), 'songmate-tool-'));
    try {
      return await fn(dir);
    } finally {
      await rm(dir, { recursive: true, force: true }).catch(() => {});
    }
  }
}
