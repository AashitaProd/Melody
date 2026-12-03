/**
 * Mastering: tone shaping, gentle compression, then limiting to a target loudness with true peaks
 * under -1 dB. With a reference song, the tone and the loudness follow that song instead.
 */
import { join } from 'node:path';
import { z } from 'zod';
import { MASTER_LOUDNESS, MASTER_PRESETS } from '../shared.ts';
import type { LoudnessInfo, MasterInfo, MasterPreset } from '../shared.ts';
import { loudness, monoSamples, TOOL_RATE, ToolError, type Ffmpeg } from './audio.ts';

export const MasterParamsSchema = z.object({
  preset: z.enum(MASTER_PRESETS).default('balanced'),
  loudness: z.enum(Object.keys(MASTER_LOUDNESS) as [keyof typeof MASTER_LOUDNESS]).default('streaming'),
});

/** Highest true peak allowed, dBTP: leaves room for the MP3 encoders of streaming services. */
export const PEAK_CEILING_DB = -1;
/** Compressors are set up for music at this loudness, so the input is brought to it first. */
const WORKING_LUFS = -18;
const SILENT_LUFS = -60;
const MAX_GAIN_DB = 30;

const COMPRESSOR = 'acompressor=threshold=-18dB:ratio=2:attack=20:release=200:knee=6:makeup=1';

const eq = (hz: number, db: number, q = 0.9) => `equalizer=f=${hz}:t=q:w=${q}:g=${db}`;
const low = (hz: number, db: number) => `lowshelf=f=${hz}:g=${db}`;
const high = (hz: number, db: number) => `highshelf=f=${hz}:g=${db}`;

const PRESET: Record<MasterPreset, string[]> = {
  balanced: [eq(260, -1), eq(3000, 0.8), high(10000, 1), COMPRESSOR],
  warm: [low(120, 2), eq(320, 0.6), eq(4000, -1), high(9000, -1.5), COMPRESSOR],
  bright: [low(120, -0.6), eq(4000, 1.2), high(9000, 2.5), COMPRESSOR],
  punchy: [low(90, 1.8), eq(400, -1.2), eq(3500, 1), 'acompressor=threshold=-18dB:ratio=3:attack=35:release=120:knee=4:makeup=1'],
  vocal: [eq(220, -1.5), eq(2800, 2), high(10000, 1), COMPRESSOR],
};

// ---------- reference matching ----------

const FFT_SIZE = 4096;
/** Third-octave band centres, Hz. */
export const BANDS = Array.from({ length: 28 }, (_, i) => 31.5 * 2 ** (i / 3));
const MAX_MATCH_DB = 6;
/** Frames quieter than this are pauses, not tone. */
const QUIET_FRAME = 1e-5;

function fft(re: Float64Array, im: Float64Array) {
  const n = re.length;
  for (let i = 1, j = 0; i < n; i++) {
    let bit = n >> 1;
    for (; j & bit; bit >>= 1) j ^= bit;
    j ^= bit;
    if (i < j) {
      [re[i], re[j]] = [re[j], re[i]];
      [im[i], im[j]] = [im[j], im[i]];
    }
  }
  for (let len = 2; len <= n; len <<= 1) {
    const wr = Math.cos((-2 * Math.PI) / len);
    const wi = Math.sin((-2 * Math.PI) / len);
    for (let i = 0; i < n; i += len) {
      let cr = 1;
      let ci = 0;
      for (let k = 0; k < len / 2; k++) {
        const a = i + k;
        const b = a + len / 2;
        const tr = re[b] * cr - im[b] * ci;
        const ti = re[b] * ci + im[b] * cr;
        re[b] = re[a] - tr;
        im[b] = im[a] - ti;
        re[a] += tr;
        im[a] += ti;
        [cr, ci] = [cr * wr - ci * wi, cr * wi + ci * wr];
      }
    }
  }
}

/** Average energy of each band, in dB. */
export function bandLevels(samples: Float32Array, rate = TOOL_RATE): number[] {
  const energy = new Float64Array(BANDS.length);
  const re = new Float64Array(FFT_SIZE);
  const im = new Float64Array(FFT_SIZE);
  for (let at = 0; at + FFT_SIZE <= samples.length; at += FFT_SIZE) {
    let power = 0;
    for (let i = 0; i < FFT_SIZE; i++) {
      power += samples[at + i] ** 2;
      re[i] = samples[at + i] * (0.5 - 0.5 * Math.cos((2 * Math.PI * i) / FFT_SIZE));
      im[i] = 0;
    }
    if (power / FFT_SIZE < QUIET_FRAME) continue;
    fft(re, im);
    BANDS.forEach((f, b) => {
      const from = Math.max(1, Math.round(((f / 2 ** (1 / 6)) * FFT_SIZE) / rate));
      const to = Math.min(FFT_SIZE / 2 - 1, Math.max(from, Math.round(((f * 2 ** (1 / 6)) * FFT_SIZE) / rate)));
      let sum = 0;
      for (let k = from; k <= to; k++) sum += re[k] ** 2 + im[k] ** 2;
      energy[b] += sum / (to - from + 1);
    });
  }
  return [...energy].map((e) => 10 * Math.log10(e + 1e-12));
}

const mean = (xs: number[]) => xs.reduce((a, b) => a + b, 0) / xs.length;

/** Gain per band (dB) that gives `source` the tone of `reference`: smoothed and kept within ±6 dB. */
export function matchGains(source: number[], reference: number[]): number[] {
  // Only the tone counts here, so both are compared at the same overall level (63 Hz to 10 kHz).
  const level = (xs: number[]) => mean(xs.filter((_, i) => BANDS[i] >= 60 && BANDS[i] <= 10500));
  const offset = level(reference) - level(source);
  const diff = source.map((s, i) => reference[i] - s - offset);
  return diff.map((_, i) => {
    const near = diff.slice(Math.max(0, i - 1), i + 2);
    return Math.max(-MAX_MATCH_DB, Math.min(MAX_MATCH_DB, mean(near)));
  });
}

const matchFilter = (gains: number[]) => `firequalizer=gain_entry='${gains.map((g, i) => `entry(${BANDS[i].toFixed(1)},${g.toFixed(2)})`).join(';')}'`;

// ---------- the chain ----------

export interface MasterOptions {
  preset: MasterPreset;
  targetLufs: number;
  /** Path of a song to match instead of using the preset's tone and the target loudness. */
  reference?: string;
}

const round = (l: LoudnessInfo): LoudnessInfo => ({ lufs: Math.round(l.lufs * 10) / 10, peakDb: Math.round(l.peakDb * 10) / 10, range: Math.round(l.range * 10) / 10 });

/** Masters `input` into `output` (24-bit FLAC). `dir` is for scratch files. */
export async function master(
  ffmpeg: Ffmpeg,
  input: string,
  output: string,
  dir: string,
  opts: MasterOptions,
  onProgress: (step: string, progress: number) => void = () => {},
): Promise<MasterInfo> {
  onProgress('Measuring loudness', 5);
  const before = await loudness(ffmpeg, input);
  if (!(before.lufs > SILENT_LUFS)) throw new ToolError('This audio is silent, so there is nothing to master.');

  let tone = PRESET[opts.preset];
  let target = opts.targetLufs;
  if (opts.reference) {
    onProgress('Listening to your reference song', 20);
    const ref = await loudness(ffmpeg, opts.reference);
    if (!(ref.lufs > SILENT_LUFS)) throw new ToolError('The reference song is silent. Please pick another.');
    target = Math.max(-18, Math.min(-8, ref.lufs));
    const [a, b] = [await monoSamples(ffmpeg, input, join(dir, 'a.f32')), await monoSamples(ffmpeg, opts.reference, join(dir, 'b.f32'))];
    tone = [matchFilter(matchGains(bandLevels(a), bandLevels(b))), COMPRESSOR];
  }

  onProgress('Shaping the tone', 35);
  const shaped = join(dir, 'shaped.wav');
  const pre = Math.max(-MAX_GAIN_DB, Math.min(MAX_GAIN_DB, WORKING_LUFS - before.lufs));
  await ffmpeg(['-i', input, '-af', [`volume=${pre.toFixed(2)}dB:precision=float`, 'highpass=f=28', ...tone].join(','), '-c:a', 'pcm_f32le', shaped]);

  // Limiting makes the music a little quieter than the gain alone would, so the gain is corrected
  // from what was measured. The limiter runs at 4 times the rate to catch peaks between samples.
  let gain = target - (await loudness(ffmpeg, shaped)).lufs;
  let ceiling = PEAK_CEILING_DB - 0.2;
  let after: LoudnessInfo | undefined;
  for (let pass = 0; pass < 4; pass++) {
    onProgress('Setting the loudness', 50 + pass * 12);
    const limit = Math.min(1, 10 ** (ceiling / 20)).toFixed(4);
    const chain = [`volume=${gain.toFixed(2)}dB:precision=float`, `aresample=${TOOL_RATE * 4}`, `alimiter=limit=${limit}:attack=5:release=80:level=false:latency=true`, `aresample=${TOOL_RATE}`];
    await ffmpeg(['-i', shaped, '-af', chain.join(','), '-ar', String(TOOL_RATE), '-sample_fmt', 's32', '-c:a', 'flac', '-f', 'flac', output]);
    after = await loudness(ffmpeg, output);
    const off = target - after.lufs;
    const over = after.peakDb - PEAK_CEILING_DB;
    if (Math.abs(off) <= 0.3 && over <= 0) break;
    gain = Math.min(MAX_GAIN_DB, gain + off);
    if (over > 0) ceiling -= over + 0.05;
  }
  return { before: round(before), after: round(after!) };
}
