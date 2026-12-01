import { randomUUID } from 'node:crypto';
import type { Song } from './shared.ts';
import type { Repo } from './repo.ts';
import type { GenerationStep, MusicProvider } from './music/provider.ts';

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

export class JobRunner {
  constructor(
    private repo: Repo,
    private provider: MusicProvider,
  ) {}

  /** Starts generation for a song (or returns the job already running for it). */
  async startGeneration(userId: string, song: Song): Promise<{ job: Job; existing: boolean }> {
    const running = await this.repo.activeJobForSong(song.id);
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
    void this.run(job, song);
    return { job, existing: false };
  }

  private async update(job: Job, patch: Partial<Job>) {
    Object.assign(job, patch, { updatedAt: new Date().toISOString() });
    await this.repo.saveJob(job);
  }

  private async run(job: Job, song: Song) {
    try {
      await this.update(job, { status: 'running' });
      const voiceReferenceUrl = song.ownVoice ? (await this.repo.getVoiceProfile(job.userId))?.consentAudioUrl : undefined;
      const audio = await this.provider.generate(
        song,
        (p) => this.update(job, { step: p.step, progress: Math.round(Math.max(job.progress, Math.min(99, p.progress))) }),
        { voiceReferenceUrl },
      );
      // Re-read: the song may have been edited while generating; keep the latest fields.
      const latest = await this.repo.getSong(job.userId, song.id);
      if (!latest) return; // deleted while generating (its job row went with it)
      await this.repo.saveSong(job.userId, { ...latest, status: 'ready', audio });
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
    const job = await this.repo.getJob(id);
    if (!job || job.userId !== userId) return undefined;
    const view: JobView = { id: job.id, songId: job.songId, status: job.status, progress: job.progress, step: job.step };
    if (job.error) view.error = job.error;
    if (job.status === 'done') view.song = await this.repo.getSong(userId, job.songId);
    return view;
  }
}
