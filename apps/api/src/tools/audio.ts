/** Audio files for the studio tools: reading, measuring and converting them with ffmpeg. */
import { execFile } from 'node:child_process';
import { readFile } from 'node:fs/promises';
import { ffmpegPath } from '../config.ts';
import type { LoudnessInfo } from '../shared.ts';

/** A failure whose message is fit for the user. */
export class ToolError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'ToolError';
  }
}

/** Runs ffmpeg and returns what it printed; rejects on a non-zero exit. */
export type Ffmpeg = (args: string[]) => Promise<string>;

export function ffmpegTool(bin = ffmpegPath(), timeoutMs = 300_000): Ffmpeg {
  return (args) =>
    new Promise((resolve, reject) => {
      execFile(bin, ['-hide_banner', '-nostdin', '-nostats', '-y', ...args], { timeout: timeoutMs, maxBuffer: 16 * 1024 * 1024 }, (err, _stdout, stderr) => {
        if (!err) return resolve(String(stderr));
        if ((err as NodeJS.ErrnoException).code === 'ENOENT') return reject(new ToolError('ffmpeg is not installed on the server.'));
        const why = String(stderr).trim().split('\n').filter(Boolean).at(-1) ?? err.message;
        reject(new Error(`ffmpeg failed: ${why.slice(0, 300)}`));
      });
    });
}

export const TOOL_RATE = 44100;
export const MAX_TOOL_SECONDS = 600;
export const MIN_TOOL_SECONDS = 3;

/**
 * ffmpeg's reader for each file type we take. Always forced: left to guess, ffmpeg would also open
 * playlists, which can name other files on this server or on the web.
 */
const DEMUXER: Record<string, string> = { webm: 'matroska', ogg: 'ogg', opus: 'ogg', m4a: 'mov', aac: 'aac', mp3: 'mp3', wav: 'wav', flac: 'flac' };

export function inputArgs(path: string, ext: string): string[] {
  const demuxer = DEMUXER[ext];
  if (!demuxer) throw new ToolError(`Files of type .${ext} can't be used.`);
  return ['-protocol_whitelist', 'file', '-f', demuxer, '-i', path];
}

/** Any accepted file as 44.1 kHz stereo 24-bit FLAC, tags dropped. */
export async function toFlac(ffmpeg: Ffmpeg, input: string, ext: string, output: string): Promise<void> {
  await ffmpeg([
    ...inputArgs(input, ext),
    ...['-map', '0:a:0', '-map_metadata', '-1', '-t', String(MAX_TOOL_SECONDS + 1)],
    ...['-ac', '2', '-ar', String(TOOL_RATE), '-sample_fmt', 's32', '-c:a', 'flac', '-f', 'flac', output],
  ]);
}

/** Length of a FLAC file, from its header. Undefined when it isn't one. */
export function flacSeconds(b: Uint8Array): number | undefined {
  if (b.length < 26 || String.fromCharCode(b[0], b[1], b[2], b[3]) !== 'fLaC') return undefined;
  const rate = (b[18] << 12) | (b[19] << 4) | (b[20] >> 4);
  const samples = (b[21] & 0xf) * 2 ** 32 + (((b[22] << 24) | (b[23] << 16) | (b[24] << 8) | b[25]) >>> 0);
  return rate && samples ? samples / rate : undefined;
}

/** Throws a ToolError when the FLAC is too short or too long for the tools. Returns its length. */
export function checkedSeconds(flac: Uint8Array): number {
  const seconds = flacSeconds(flac);
  if (seconds === undefined) throw new ToolError("We couldn't read any sound in this file.");
  if (seconds < MIN_TOOL_SECONDS) throw new ToolError(`This is too short. It needs at least ${MIN_TOOL_SECONDS} seconds.`);
  if (seconds > MAX_TOOL_SECONDS) throw new ToolError(`This is too long. The limit is ${MAX_TOOL_SECONDS / 60} minutes.`);
  return seconds;
}

/** Loudness of a file (ITU BS.1770, as streaming services measure it). */
export async function loudness(ffmpeg: Ffmpeg, path: string): Promise<LoudnessInfo> {
  const out = await ffmpeg(['-i', path, '-af', 'loudnorm=print_format=json', '-f', 'null', '-']);
  const m = /\{[^{}]*"input_i"[^{}]*\}/.exec(out);
  if (!m) throw new Error('ffmpeg printed no loudness.');
  const j = JSON.parse(m[0]) as Record<string, string>;
  return { lufs: Number(j.input_i), peakDb: Number(j.input_tp), range: Number(j.input_lra) };
}

/** A file as mono samples at 44.1 kHz. `raw` is a scratch path. */
export async function monoSamples(ffmpeg: Ffmpeg, path: string, raw: string, rate = TOOL_RATE): Promise<Float32Array> {
  await ffmpeg(['-i', path, '-ac', '1', '-ar', String(rate), '-c:a', 'pcm_f32le', '-f', 'f32le', raw]);
  const b = await readFile(raw);
  return new Float32Array(b.buffer.slice(b.byteOffset, b.byteOffset + (b.byteLength & ~3)));
}

export const DOWNLOAD_FORMATS = ['mp3', 'wav', 'flac'] as const;
export type DownloadFormat = (typeof DOWNLOAD_FORMATS)[number];

export const ENCODER: Record<DownloadFormat, string[]> = {
  mp3: ['-c:a', 'libmp3lame', '-b:a', '320k'],
  wav: ['-c:a', 'pcm_s24le'],
  flac: ['-sample_fmt', 's32', '-c:a', 'flac'],
};
