/**
 * Client for the SongMate stem-split service (apps/stem-split/server.py): Demucs on the GPU box
 * splits an ACE-Step mix into backing + vocals and returns MP3s, the vocal optionally gated per
 * duet part. The service reads the mix from ACE-Step itself, so only the small MP3s cross the network.
 */
import type { PartGates } from '../duet.ts';

type Fetch = typeof fetch;

/** A 4-minute stem takes ~20 s with Rubber Band's fast engine; leave room for queueing. */
const SHIFT_TIMEOUT_MS = 180_000;

export type SplitTrack = 'full' | 'instrumental' | 'vocals' | 'male' | 'female';

export interface SplitResult {
  id: string;
  sampleRate: number;
  durationMs: number;
  /** Server-relative URLs ("/stems/<id>/<track>.mp3"); male/female only when gates were sent. */
  tracks: Partial<Record<SplitTrack, string>>;
}

export interface StemSplitClientOptions {
  baseUrl: string;
  apiKey?: string;
  fetch?: Fetch;
}

export class StemSplitClient {
  readonly baseUrl: string;
  private fetch: Fetch;

  constructor(private opts: StemSplitClientOptions) {
    this.baseUrl = opts.baseUrl.replace(/\/+$/, '');
    this.fetch = opts.fetch ?? globalThis.fetch;
  }

  private headers(json: boolean): Record<string, string> {
    const h: Record<string, string> = {};
    if (json) h['content-type'] = 'application/json';
    if (this.opts.apiKey) h.authorization = `Bearer ${this.opts.apiKey}`;
    return h;
  }

  /** Splits the ACE-Step output at `acestepPath` (the `path` of its /v1/audio URL). */
  async split(acestepPath: string, gates?: Pick<PartGates, 'male' | 'female'>): Promise<SplitResult> {
    const strip = (gs: PartGates['male']) => gs.map(({ startMs, endMs, fadeInMs, fadeOutMs }) => ({ startMs, endMs, fadeInMs, fadeOutMs }));
    const res = await this.fetch(`${this.baseUrl}/split`, {
      method: 'POST',
      headers: this.headers(true),
      body: JSON.stringify({ acestep_path: acestepPath, gates: gates ? { male: strip(gates.male), female: strip(gates.female) } : null }),
    });
    const text = await res.text();
    let body: (Partial<SplitResult> & { error?: string }) | undefined;
    try {
      body = JSON.parse(text);
    } catch {
      // reported below
    }
    if (!res.ok || !body?.id || !body.tracks) throw new Error(`Stem split failed (HTTP ${res.status}): ${body?.error ?? text.slice(0, 200)}`);
    return body as SplitResult;
  }

  /**
   * Transposes `audio` (an MP3 or WAV track) by `semitones` and plays it at `tempo` × speed with
   * the pitch kept (Rubber Band on the service), returning MP3 bytes.
   */
  async shift(audio: Uint8Array, semitones: number, tempo: number): Promise<Uint8Array> {
    const q = new URLSearchParams({ semitones: String(semitones), tempo: String(tempo) });
    const res = await this.fetch(`${this.baseUrl}/shift?${q}`, {
      method: 'POST',
      headers: { ...this.headers(false), 'content-type': 'application/octet-stream' },
      body: audio as Uint8Array<ArrayBuffer>,
      signal: AbortSignal.timeout(SHIFT_TIMEOUT_MS),
    });
    if (!res.ok) {
      const text = await res.text().catch(() => '');
      let error: string | undefined;
      try {
        error = JSON.parse(text)?.error;
      } catch {
        // reported below
      }
      throw new Error(`Stem shift failed (HTTP ${res.status}): ${error ?? text.slice(0, 200)}`);
    }
    const bytes = new Uint8Array(await res.arrayBuffer());
    if (!bytes.length) throw new Error('Stem shift returned no audio.');
    return bytes;
  }

  /** Downloads a track URL from split(). Only URLs on this service are fetched. */
  async download(track: string): Promise<Uint8Array> {
    const url = new URL(track, `${this.baseUrl}/`);
    if (url.origin !== new URL(this.baseUrl).origin) throw new Error(`Stem split returned a file on another host: ${url.origin}`);
    const res = await this.fetch(url, { headers: this.headers(false) });
    if (!res.ok) throw new Error(`Stem download failed (HTTP ${res.status}).`);
    const bytes = new Uint8Array(await res.arrayBuffer());
    if (!bytes.length) throw new Error('Stem download was empty.');
    return bytes;
  }
}
