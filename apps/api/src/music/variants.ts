/**
 * Key / tempo variants of a song's generated stems. The studio lets singers move the key ±6
 * semitones and the speed 0.75–1.25×; the stems are rendered for that on the GPU box
 * (stem-split POST /shift, Rubber Band) the first time a combination is asked for, then kept
 * in storage next to the originals and listed in a per-song index (songs/<id>/variants.json)
 * so they can be found again and deleted with the song.
 */
import type { Song } from '../shared.ts';
import type { AudioStorage } from '../storage/storage.ts';
import { songAudioPrefix } from './acestep.ts';

export interface AudioShifter {
  /** `audio` transposed by `semitones` and played at `tempo` × speed (pitch kept), as MP3. */
  shift(audio: Uint8Array, semitones: number, tempo: number): Promise<Uint8Array>;
}

/** The stems a singer plays along to (the full mix is only for listening, so it is not shifted). */
export const VARIANT_FIELDS = ['instrumental', 'maleVocal', 'femaleVocal'] as const;
export type VariantField = (typeof VARIANT_FIELDS)[number];
export type VariantAudio = Partial<Record<VariantField, string>>;

export const TRANSPOSE_RANGE = 12;
export const TEMPO_MIN = 0.5;
export const TEMPO_MAX = 2;

export class NoStoredAudioError extends Error {
  constructor() {
    super('This song has no generated stems to transpose.');
  }
}

/** Tempo on a 0.01 grid, so 0.9 and 0.9000001 share a cache entry. */
export const roundTempo = (tempo: number) => Math.round(tempo * 100) / 100;

/** songs/x/abc-male.mp3 → songs/x/abc-male.k-3.t90.mp3 */
export function variantKey(originalKey: string, transpose: number, tempo: number): string {
  return `${originalKey.replace(/\.[A-Za-z0-9]+$/, '')}.k${transpose}.t${Math.round(roundTempo(tempo) * 100)}.mp3`;
}

const indexKey = (songId: string) => `${songAudioPrefix(songId)}variants.json`;

type VariantIndex = Record<string, string>;

export class StemVariants {
  /** Renders in flight, by variant key, so concurrent requests share one shift. */
  private inFlight = new Map<string, Promise<string>>();
  /** Per-song chain that serialises index read-modify-writes. */
  private indexLocks = new Map<string, Promise<unknown>>();

  constructor(
    private storage: AudioStorage,
    private shifter: AudioShifter,
  ) {}

  /**
   * URLs of the song's stems at `transpose` semitones and `tempo` × speed. The original URLs when
   * nothing changes; otherwise renders whatever is not stored yet.
   */
  async get(song: Song, transpose: number, tempo: number): Promise<VariantAudio> {
    tempo = roundTempo(tempo);
    const prefix = songAudioPrefix(song.id);
    const sources: [VariantField, string, string][] = [];
    for (const field of VARIANT_FIELDS) {
      const url = song.audio?.[field];
      if (!url) continue;
      const key = this.storage.keyForUrl(url);
      if (!key?.startsWith(prefix)) {
        if (field === 'instrumental') throw new NoStoredAudioError();
        continue;
      }
      sources.push([field, url, key]);
    }
    if (!sources.some(([f]) => f === 'instrumental')) throw new NoStoredAudioError();
    if (transpose === 0 && tempo === 1) return Object.fromEntries(sources.map(([f, url]) => [f, url]));

    const index = await this.readIndex(song.id);
    const entries = await Promise.all(
      sources.map(async ([field, , key]) => {
        const vKey = variantKey(key, transpose, tempo);
        const url = index[vKey] ?? (await this.render(song.id, key, vKey, transpose, tempo));
        return [field, url] as const;
      }),
    );
    return Object.fromEntries(entries);
  }

  /** Deletes every stored variant of the song (best effort) and its index. */
  async deleteAll(songId: string): Promise<void> {
    await this.withIndex(songId, async () => {
      const index = await this.readIndex(songId);
      for (const key of [...Object.keys(index), indexKey(songId)]) {
        await this.storage.delete(key).catch((err) => console.warn(`[variants] could not delete ${key}:`, err instanceof Error ? err.message : err));
      }
    });
  }

  private render(songId: string, sourceKey: string, vKey: string, transpose: number, tempo: number): Promise<string> {
    let job = this.inFlight.get(vKey);
    if (!job) {
      job = (async () => {
        const src = await this.storage.get(sourceKey);
        if (!src) throw new NoStoredAudioError();
        const out = await this.shifter.shift(src.bytes, transpose, tempo);
        const url = await this.storage.put(vKey, out, 'audio/mpeg');
        await this.withIndex(songId, async () => {
          const index = await this.readIndex(songId);
          index[vKey] = url;
          await this.storage.put(indexKey(songId), new TextEncoder().encode(JSON.stringify(index)), 'application/json');
        });
        return url;
      })().finally(() => this.inFlight.delete(vKey));
      this.inFlight.set(vKey, job);
    }
    return job;
  }

  private async readIndex(songId: string): Promise<VariantIndex> {
    const obj = await this.storage.get(indexKey(songId));
    if (!obj) return {};
    try {
      const parsed = JSON.parse(new TextDecoder().decode(obj.bytes));
      return parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? (parsed as VariantIndex) : {};
    } catch {
      return {};
    }
  }

  private withIndex<T>(songId: string, fn: () => Promise<T>): Promise<T> {
    const prev = this.indexLocks.get(songId) ?? Promise.resolve();
    const next = prev.then(fn, fn);
    const settled = next.catch(() => undefined);
    this.indexLocks.set(songId, settled);
    void settled.then(() => {
      if (this.indexLocks.get(songId) === settled) this.indexLocks.delete(songId);
    });
    return next;
  }
}
