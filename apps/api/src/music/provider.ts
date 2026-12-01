import type { Song } from '../shared.ts';

export type GenerationStep = 'composing' | 'recording_voices' | 'splitting_parts' | 'done';

export interface GenerationProgress {
  step: GenerationStep;
  /** 0..100 */
  progress: number;
}

/** Same shape as Song['audio']. */
export type GeneratedAudio = NonNullable<Song['audio']>;

/**
 * A music backend: turns a song (lyrics with part tags + timings) into an
 * instrumental, a full mix, and per-part guide vocals.
 */
export interface MusicProvider {
  readonly name: string;
  generate(song: Song, onProgress: (p: GenerationProgress) => void | Promise<void>): Promise<GeneratedAudio>;
}
