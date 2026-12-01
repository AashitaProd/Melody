/**
 * Own voice: re-sings a generated song's vocals in the user's voice (Seed-VC on the stem-split
 * service), using the voice test's consent recording as the reference.
 *
 *  1. prepareReference: read the recording from our own storage and, with ffmpeg on the API
 *     host, turn it into a 44.1 kHz mono 16-bit WAV, silence stripped, at most 30 s.
 *  2. convert: POST /convert with the split id + reference, download the converted vocals and mix.
 *  3. gateParts (duets): cut the converted vocals into the male / female parts locally with ffmpeg,
 *     using the same gates the split used, so the studio can mute the user's part.
 *
 * Every failure is an OwnVoiceError whose message starts with "Couldn't sing it in your voice:",
 * which the job shows as its error.
 */
import { execFile } from 'node:child_process';
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { ffmpegPath } from '../config.ts';
import type { PartGates } from '../duet.ts';
import { EXT_CONTENT_TYPES, type AudioStorage } from '../storage/storage.ts';
import type { StemSplitClient } from './split.ts';

export const OWN_VOICE_ERROR_PREFIX = "Couldn't sing it in your voice: ";

export class OwnVoiceError extends Error {
  constructor(reason: string) {
    super(`${OWN_VOICE_ERROR_PREFIX}${reason}`);
    this.name = 'OwnVoiceError';
  }
}

/** Seed-VC reference limits. */
export const REFERENCE_SAMPLE_RATE = 44100;
export const REFERENCE_MAX_SECONDS = 30;
/** Less voice than this after stripping silence is not enough to clone from. */
export const REFERENCE_MIN_SECONDS = 1.5;

/** Runs ffmpeg with these arguments; rejects on a non-zero exit. */
export type FfmpegRunner = (args: string[]) => Promise<void>;

export function ffmpegRunner(bin = ffmpegPath(), timeoutMs = 120_000): FfmpegRunner {
  return (args) =>
    new Promise((resolve, reject) => {
      execFile(bin, args, { timeout: timeoutMs, maxBuffer: 4 * 1024 * 1024 }, (err, _stdout, stderr) => {
        if (!err) return resolve();
        if ((err as NodeJS.ErrnoException).code === 'ENOENT') return reject(new OwnVoiceError('ffmpeg is not installed on the API server.'));
        const why = String(stderr).trim().split('\n').filter(Boolean).at(-1) ?? err.message;
        reject(new Error(`ffmpeg failed: ${why.slice(0, 300)}`));
      });
    });
}

/** ffmpeg arguments that turn `input` into the Seed-VC reference WAV at `output`. */
export function referenceArgs(input: string, output: string): string[] {
  const silence = [
    'silenceremove=start_periods=1:start_threshold=-45dB:start_silence=0.05',
    'stop_periods=-1:stop_threshold=-45dB:stop_duration=0.4:stop_silence=0.15',
  ].join(':');
  return [
    ...['-hide_banner', '-loglevel', 'error', '-nostdin', '-y'],
    ...['-i', input],
    ...['-vn', '-af', silence],
    ...['-ac', '1', '-ar', String(REFERENCE_SAMPLE_RATE), '-t', String(REFERENCE_MAX_SECONDS)],
    ...['-c:a', 'pcm_s16le', '-bitexact', '-f', 'wav', output],
  ];
}

/**
 * ffmpeg volume expression (of `t`, seconds) that is 1 inside the gates with linear fades at
 * their edges and 0 elsewhere, like the stem-split service's gate_gain. "0" for no gates.
 */
export function gateExpression(gates: PartGates['male']): string {
  const terms = gates
    .filter((g) => g.endMs > g.startMs)
    .map((g) => {
      const s = g.startMs / 1000;
      const e = g.endMs / 1000;
      const len = e - s;
      const fi = Math.min(len, Math.max(0, g.fadeInMs) / 1000);
      const fo = Math.min(len, Math.max(0, g.fadeOutMs) / 1000);
      const up = fi > 0 ? `(t-${n(s)})/${n(fi)}` : '1';
      const down = fo > 0 ? `(${n(e)}-t)/${n(fo)}` : '1';
      return `between(t,${n(s)},${n(e)})*min(1,min(${up},${down}))`;
    });
  return terms.length ? `min(1,${terms.join('+')})` : '0';
}

const n = (v: number) => String(Math.round(v * 1000) / 1000);

/** Duration in seconds of a PCM WAV (from its fmt and data chunks), or undefined if unreadable. */
export function wavSeconds(bytes: Uint8Array): number | undefined {
  if (bytes.length < 12) return undefined;
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const tag = (o: number) => String.fromCharCode(bytes[o], bytes[o + 1], bytes[o + 2], bytes[o + 3]);
  if (tag(0) !== 'RIFF' || tag(8) !== 'WAVE') return undefined;
  let byteRate = 0;
  for (let o = 12; o + 8 <= bytes.length; ) {
    const id = tag(o);
    const size = view.getUint32(o + 4, true);
    if (id === 'fmt ' && o + 16 <= bytes.length) byteRate = view.getUint32(o + 16, true);
    if (id === 'data') return byteRate > 0 ? Math.min(size, bytes.length - o - 8) / byteRate : undefined;
    o += 8 + size + (size % 2);
  }
  return undefined;
}

export interface ConvertedVoice {
  /** MP3 bytes of the vocals in the user's voice. */
  vocals: Uint8Array;
  /** MP3 bytes of those vocals mixed with the instrumental. */
  full: Uint8Array;
}

export class OwnVoiceConverter {
  constructor(
    private splitter: Pick<StemSplitClient, 'convert' | 'download'>,
    private storage: Pick<AudioStorage, 'get' | 'keyForUrl'>,
    private ffmpeg: FfmpegRunner = ffmpegRunner(),
  ) {}

  /**
   * The user's recording at `url` (which must be in our own storage; other URLs are never
   * fetched) as the reference WAV.
   */
  async prepareReference(url: string): Promise<Uint8Array> {
    const key = this.storage.keyForUrl(url);
    if (!key) throw new OwnVoiceError('your voice recording is not stored on this server. Please take the voice test again.');
    const ext = key.split('.').pop()?.toLowerCase() ?? '';
    if (!EXT_CONTENT_TYPES[ext]) throw new OwnVoiceError(`your voice recording has an unsupported format (.${ext}). Please take the voice test again.`);
    const stored = await this.storage.get(key).catch(() => undefined);
    if (!stored?.bytes.length) throw new OwnVoiceError('your voice recording is missing. Please take the voice test again.');

    let wav: Uint8Array;
    try {
      wav = await this.withTemp(async (dir) => {
        const input = join(dir, `reference-in.${ext}`);
        const output = join(dir, 'reference.wav');
        await writeFile(input, stored.bytes);
        await this.ffmpeg(referenceArgs(input, output));
        return new Uint8Array(await readFile(output));
      });
    } catch (err) {
      throw wrap(err, 'your voice recording could not be read');
    }
    const seconds = wavSeconds(wav);
    if (seconds === undefined) throw new OwnVoiceError('your voice recording could not be read.');
    if (seconds < REFERENCE_MIN_SECONDS) throw new OwnVoiceError('your voice recording is too quiet or too short. Please take the voice test again.');
    return wav;
  }

  /** Converts the split `splitId`'s vocals to the reference voice; downloads the vocals and the mix. */
  async convert(splitId: string, referenceWav: Uint8Array): Promise<ConvertedVoice> {
    try {
      const res = await this.splitter.convert(splitId, referenceWav);
      if (!res.tracks.full) throw new Error('the voice service returned no mixed track.');
      const [vocals, full] = await Promise.all([this.splitter.download(res.tracks.vocals), this.splitter.download(res.tracks.full)]);
      return { vocals, full };
    } catch (err) {
      throw wrap(err, 'the voice service failed');
    }
  }

  /** Cuts converted vocals (MP3) into the duet's male and female parts (MP3s). */
  async gateParts(vocals: Uint8Array, gates: Pick<PartGates, 'male' | 'female'>): Promise<{ male: Uint8Array; female: Uint8Array }> {
    try {
      return await this.withTemp(async (dir) => {
        const input = join(dir, 'vocals.mp3');
        await writeFile(input, vocals);
        const cut = async (part: 'male' | 'female') => {
          const output = join(dir, `${part}.mp3`);
          await this.ffmpeg([
            ...['-hide_banner', '-loglevel', 'error', '-nostdin', '-y', '-i', input],
            // Small frames so the per-frame gain follows the fades closely (~6 ms at 44.1 kHz).
            ...['-af', `asetnsamples=n=256,volume=eval=frame:volume='${gateExpression(gates[part])}'`],
            ...['-c:a', 'libmp3lame', '-b:a', '192k', output],
          ]);
          return new Uint8Array(await readFile(output));
        };
        return { male: await cut('male'), female: await cut('female') };
      });
    } catch (err) {
      throw wrap(err, 'the duet parts could not be cut');
    }
  }

  private async withTemp<T>(fn: (dir: string) => Promise<T>): Promise<T> {
    const dir = await mkdtemp(join(tmpdir(), 'songmate-voice-'));
    try {
      return await fn(dir);
    } finally {
      await rm(dir, { recursive: true, force: true }).catch(() => {});
    }
  }
}

function wrap(err: unknown, context: string): OwnVoiceError {
  if (err instanceof OwnVoiceError) return err;
  const why = err instanceof Error ? err.message : String(err);
  return new OwnVoiceError(`${context} (${why.replace(/\.$/, '')}).`);
}
