import type { Song } from '../shared.ts';
import { computePartGates } from '../duet.ts';
import type { GeneratedAudio, GeneratedSong, GenerationProgress, MusicProvider } from './provider.ts';

const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

/** URLs of the mock tracks rendered by GET /api/audio/mock/:songId/:track.wav */
export function mockAudioUrls(baseUrl: string, song: Pick<Song, 'id' | 'isDuet'>): GeneratedAudio {
  const u = (track: string) => `${baseUrl}/api/audio/mock/${encodeURIComponent(song.id)}/${track}.wav`;
  return {
    instrumental: u('instrumental'),
    full: u('full'),
    ...(song.isDuet ? { maleVocal: u('male'), femaleVocal: u('female') } : {}),
  };
}

/**
 * Simulates the real pipeline (compose → vocals → stem split + part gating) in
 * about 6 s. The resulting URLs point at tiny synthesized WAVs served by this
 * API: a click track for the instrumental and sine-tone "guide vocals" that
 * follow each line's melody, gated per part with computePartGates.
 */
export class MockMusicProvider implements MusicProvider {
  readonly name = 'mock';
  constructor(
    private baseUrl: string,
    /** Total simulated time. */
    private totalMs = 6000,
  ) {}

  async generate(song: Song, onProgress: (p: GenerationProgress) => void | Promise<void>): Promise<GeneratedSong> {
    const plan: [GenerationProgress['step'], number, number][] = [
      // step, progress at end of step, share of total time
      ['composing', 45, 0.45],
      ['recording_voices', 80, 0.35],
      ['splitting_parts', 99, 0.2],
    ];
    let progress = 0;
    const ticks = 4;
    for (const [step, end, share] of plan) {
      const startP = progress;
      for (let i = 1; i <= ticks; i++) {
        await sleep((this.totalMs * share) / ticks);
        progress = startP + ((end - startP) * i) / ticks;
        await onProgress({ step, progress });
      }
    }
    // Exercise the real split logic so the mock fails the same way the real pipeline would.
    computePartGates(song.lines, song.durationMs);
    return { audio: mockAudioUrls(this.baseUrl, song) };
  }
}
