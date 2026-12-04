import { randomUUID } from 'node:crypto';
import type { LyricLine, Song } from './shared.ts';
import type { Repo } from './repo.ts';
import type { GenerationProgress, GenerationStep, MusicProvider } from './music/provider.ts';

export type JobStatus = 'queued' | 'running' | 'done' | 'failed';

export interface Job {
  id: string;
  /** `import_catalog`: a catalog song being downloaded, split and analysed (apps/api/src/catalog). */
  kind: 'generate_song' | 'import_catalog';
  /** Owner of the song. */
  userId: string;
  songId: string;
  status: JobStatus;
  /** 0..100 */
  progress: number;
  step: GenerationStep;
  error?: string;
  createdAt: string;
  updatedAt: string;
}

/** What GET /api/jobs/:id returns. `song` is included once the job is done. */
export interface JobView {
  id: string;
  songId: string;
  status: JobStatus;
  progress: number;
  step: GenerationStep;
  error?: string;
  song?: Song;
}

/** What an import task hands back: the song fields it worked out (lines, audio, …). */
export interface ImportOutcome {
  patch: Partial<Song>;
  /** Removes the stored audio again (the song was deleted while importing). */
  discard(): Promise<void>;
}

/**
 * The work of an `import_catalog` job (catalog/importer.ts). It reports progress and throws an
 * Error with a message fit for the user when the song can't be imported.
 */
export type ImportTask = (onProgress: (p: GenerationProgress) => Promise<void>) => Promise<ImportOutcome>;

/** `lines` with the times and notes of the same lines in `timed` (a line edited meanwhile keeps its own). */
function withTimes(lines: LyricLine[], timed: LyricLine[] = []): LyricLine[] {
  return lines.map((l) => {
    const t = timed.find((x) => x.id === l.id && x.text === l.text);
    return t ? { ...l, startMs: t.startMs, endMs: t.endMs, notes: t.notes } : l;
  });
}

/** A running job is saved this often, so a quiet one is known to have died with its server. */
const BEAT_MS = 10_000;
const STALE_MS = 60_000;
export const INTERRUPTED = 'The server restarted while this was running. Please try again.';

const active = (job: Job) => job.status === 'queued' || job.status === 'running';

export class JobRunner {
  /** Jobs this process is running, each with its chain of saves (a newer save never lands before an older one). */
  private saves = new Map<string, Promise<unknown>>();

  constructor(
    private repo: Repo,
    private provider: MusicProvider,
    private opts: { now?: () => number; staleMs?: number; beatMs?: number } = {},
  ) {}

  /**
   * Starts a catalog import (catalog/index.ts) and saves the song as `generating`. Free: no
   * credits are spent. On success the song becomes `ready` with the task's fields; on failure it
   * goes back to `draft` without audio and the job carries the task's error message.
   */
  async startImport(userId: string, song: Song, task: ImportTask): Promise<Job> {
    const now = new Date().toISOString();
    const job: Job = {
      id: `job-${randomUUID()}`,
      kind: 'import_catalog',
      userId,
      songId: song.id,
      status: 'queued',
      progress: 0,
      step: 'downloading',
      createdAt: now,
      updatedAt: now,
    };
    // A `generating` song without a live job is taken for one whose server died, so the job is saved
    // before the song turns `generating` (and after it exists: jobs.song_id references songs).
    await this.repo.saveSong(userId, { ...song, status: 'draft' });
    await this.repo.saveJob(job);
    await this.repo.saveSong(userId, { ...song, status: 'generating' });
    void this.tracked(job, () => this.runImport(job, task));
    return job;
  }

  private async runImport(job: Job, task: ImportTask) {
    // Progress can be reported from timers; chain the writes so an old one never lands after a newer one.
    let writes: Promise<unknown> = Promise.resolve();
    const progress = (p: GenerationProgress) => {
      const next = writes.then(() => this.update(job, { step: p.step, progress: Math.round(Math.max(job.progress, Math.min(99, p.progress))) }));
      writes = next.catch(() => {});
      return next;
    };
    try {
      await this.update(job, { status: 'running' });
      const outcome = await task(progress);
      await writes;
      const latest = await this.repo.getSong(job.userId, job.songId);
      if (!latest) {
        // Deleted while importing: its job row went with it, so only the stored audio is left to remove.
        await outcome.discard().catch((err) => console.warn(`[jobs] ${job.id} cleanup:`, err instanceof Error ? err.message : err));
        return;
      }
      await this.repo.saveSong(job.userId, { ...latest, ...outcome.patch, status: 'ready' });
      await this.update(job, { status: 'done', step: 'done', progress: 100 });
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      console.error(`[jobs] ${job.id} failed:`, message);
      await writes;
      const latest = await this.repo.getSong(job.userId, job.songId);
      if (!latest) return;
      const draft: Song = { ...latest, status: 'draft' };
      delete draft.audio;
      await this.repo.saveSong(job.userId, draft);
      await this.update(job, { status: 'failed', error: message });
    }
  }

  /** Starts generation for a song (or returns the job already running for it). */
  async startGeneration(userId: string, song: Song): Promise<{ job: Job; existing: boolean }> {
    const running = await this.activeJob(song.id);
    if (running) return { job: running, existing: true };

    const now = new Date().toISOString();
    const job: Job = {
      id: `job-${randomUUID()}`,
      kind: 'generate_song',
      userId,
      songId: song.id,
      status: 'queued',
      progress: 0,
      step: 'composing',
      createdAt: now,
      updatedAt: now,
    };
    await this.repo.saveJob(job);
    await this.repo.saveSong(userId, { ...song, status: 'generating' });
    void this.tracked(job, () => this.run(job, song));
    return { job, existing: false };
  }

  /** The song's queued or running job, if one is still alive (a dead one is failed on the way). */
  async activeJob(songId: string): Promise<Job | undefined> {
    const job = await this.repo.activeJobForSong(songId);
    return job && (await this.checkAlive(job)).status !== 'failed' ? job : undefined;
  }

  /**
   * The song as it should be read: one left `generating` by a server that stopped goes back to
   * what it was (ready if it had audio before, else draft), and its job fails with INTERRUPTED.
   */
  async settle(userId: string, song: Song): Promise<Song> {
    if (song.status !== 'generating' || (await this.activeJob(song.id))) return song;
    // Jobs are saved before their song turns `generating`, so no live job here means none is coming.
    const now = await this.repo.getSong(userId, song.id);
    if (now?.status !== 'generating' || (await this.activeJob(song.id))) return now ?? song;
    console.warn(`[jobs] ${song.id} was left generating without a job`);
    return this.putBack(userId, now);
  }

  /** A song whose job died: ready again if it was a made song with music before, else a draft without audio. */
  private async putBack(userId: string, song: Song): Promise<Song> {
    const back: Song = { ...song, status: song.source !== 'catalog' && song.audio ? 'ready' : 'draft' };
    if (back.status === 'draft') delete back.audio;
    return this.repo.saveSong(userId, back);
  }

  /** Runs a job's work with a heartbeat; its saves stay in order until the last one. */
  private async tracked(job: Job, work: () => Promise<void>) {
    this.saves.set(job.id, Promise.resolve());
    const beat = setInterval(() => void this.update(job, {}).catch((err) => console.warn(`[jobs] ${job.id} beat:`, err instanceof Error ? err.message : err)), this.opts.beatMs ?? BEAT_MS);
    try {
      await work();
    } finally {
      clearInterval(beat);
      await this.saves.get(job.id);
      this.saves.delete(job.id);
    }
  }

  private update(job: Job, patch: Partial<Job>): Promise<void> {
    Object.assign(job, patch, { updatedAt: new Date(this.now()).toISOString() });
    // Each save writes the job as it is by then, after the save before it.
    const next = (this.saves.get(job.id) ?? Promise.resolve()).then(async () => void (await this.repo.saveJob(job)));
    if (this.saves.has(job.id)) this.saves.set(job.id, next.catch(() => {}));
    return next;
  }

  private now() {
    return this.opts.now?.() ?? Date.now();
  }

  /** A queued or running job nobody saved for a minute, and not running here: fail it and put its song back. */
  private async checkAlive(job: Job): Promise<Job> {
    if (!active(job) || this.saves.has(job.id) || this.now() - Date.parse(job.updatedAt) < (this.opts.staleMs ?? STALE_MS)) return job;
    console.warn(`[jobs] ${job.id} was left ${job.status} by a server that stopped`);
    const song = await this.repo.getSong(job.userId, job.songId);
    if (song?.status === 'generating') await this.putBack(job.userId, song);
    const failed: Job = { ...job, status: 'failed', error: INTERRUPTED, updatedAt: new Date(this.now()).toISOString() };
    await this.repo.saveJob(failed);
    return failed;
  }

  private async run(job: Job, song: Song) {
    try {
      await this.update(job, { status: 'running' });
      const voiceReferenceUrl = song.ownVoice ? (await this.repo.getVoiceProfile(job.userId))?.consentAudioUrl : undefined;
      const { audio, lines } = await this.provider.generate(
        song,
        (p) => this.update(job, { step: p.step, progress: Math.round(Math.max(job.progress, Math.min(99, p.progress))) }),
        { voiceReferenceUrl },
      );
      // Re-read: the song may have been edited while generating; keep the latest fields.
      const latest = await this.repo.getSong(job.userId, song.id);
      if (!latest) return; // deleted while generating (its job row went with it)
      await this.repo.saveSong(job.userId, { ...latest, status: 'ready', audio, lines: withTimes(latest.lines, lines) });
      await this.update(job, { status: 'done', step: 'done', progress: 100 });
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      console.error(`[jobs] ${job.id} failed:`, message);
      const latest = await this.repo.getSong(job.userId, song.id);
      if (!latest) return;
      await this.repo.saveSong(job.userId, { ...latest, status: song.audio ? 'ready' : 'draft' });
      await this.update(job, { status: 'failed', error: message });
    }
  }

  /** The job as its owner sees it; undefined for unknown ids and other users' jobs. */
  async view(userId: string, id: string): Promise<JobView | undefined> {
    const stored = await this.repo.getJob(id);
    if (!stored || stored.userId !== userId) return undefined;
    const job = await this.checkAlive(stored);
    const view: JobView = { id: job.id, songId: job.songId, status: job.status, progress: job.progress, step: job.step };
    if (job.error) view.error = job.error;
    if (job.status === 'done') view.song = await this.repo.getSong(userId, job.songId);
    return view;
  }
}
