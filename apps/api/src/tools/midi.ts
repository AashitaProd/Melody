/** Audio to MIDI: the sung melody, or every note of a recording. */
import { execFile } from 'node:child_process';
import { readFile } from 'node:fs/promises';
import { join } from 'node:path';
import { z } from 'zod';
import { PitchTrack, segmentNotes } from '../catalog/analysis.ts';
import type { StemSplitClient } from '../music/split.ts';
import { sortNotes, writeMidi } from '../shared.ts';
import type { MidiNote } from '../shared.ts';
import { monoSamples, ToolError } from './audio.ts';
import type { Tool } from './runner.ts';

const ParamsSchema = z.object({ what: z.enum(['melody', 'notes']).default('melody') });

/** Basic Pitch's sample rate. */
const RATE = 22050;
const DEFAULT_BPM = 120;

export interface HeardNote {
  midi: number;
  startMs: number;
  durMs: number;
  /** 0..1 */
  amplitude: number;
}

/** Finds the notes in a raw mono 22.05 kHz file. */
export type NoteFinder = (rawPath: string, seconds: number) => Promise<HeardNote[]>;

/** Basic Pitch, in its own process. */
export const basicPitch: NoteFinder = (rawPath, seconds) =>
  new Promise((resolve, reject) => {
    // Whole milliseconds: Node refuses a fraction.
    const timeout = Math.ceil(120_000 + seconds * 4000);
    execFile(process.execPath, [join(import.meta.dirname, 'pitch-worker.mjs'), rawPath], { timeout, maxBuffer: 64 * 1024 * 1024 }, (err, stdout, stderr) => {
      if (err) return reject(new Error(`pitch worker: ${String(stderr).trim().split('\n').at(-1)?.slice(0, 300) || err.message}`));
      try {
        resolve((JSON.parse(stdout) as { notes: HeardNote[] }).notes);
      } catch {
        reject(new Error('pitch worker: unexpected answer'));
      }
    });
  });

/** Overtones of a note, in semitones above it. */
const OVERTONES = [12, 19, 24, 28, 31, 34, 36];
const SAME_START_MS = 60;

/** Without the faint notes that are only overtones of a louder note struck at the same time. */
export function dropOvertones(notes: HeardNote[]): HeardNote[] {
  return notes.filter(
    (n) => !notes.some((x) => OVERTONES.includes(n.midi - x.midi) && Math.abs(n.startMs - x.startMs) <= SAME_START_MS && n.amplitude < x.amplitude * 0.6),
  );
}

const toMidiNotes = (notes: HeardNote[]): MidiNote[] =>
  sortNotes(notes.map(({ midi, startMs, durMs, amplitude }) => ({ midi, startMs, durMs, velocity: Math.max(1, Math.min(127, Math.round(30 + amplitude * 97))) })));

export function midiTool(splitter: Pick<StemSplitClient, 'splitAudio'> | undefined, find: NoteFinder = basicPitch): Tool {
  return {
    id: 'midi',
    // Mostly work for this computer; the stem service puts its own share in line.
    gpu: false,
    parse: (raw) => ParamsSchema.parse(raw),
    async run(ctx) {
      const { what } = ctx.run.params as z.infer<typeof ParamsSchema>;
      let notes: MidiNote[];
      if (what === 'melody' && splitter) {
        ctx.progress('Listening to the singing', 20);
        const { f0 } = await splitter.splitAudio(await readFile(ctx.input), 'audio/flac', { f0: true });
        if (!f0) throw new Error('the stem service returned no pitch');
        notes = segmentNotes(new PitchTrack(f0), 0, ctx.seconds * 1000).map((n) => ({ ...n, velocity: 90 }));
        if (!notes.length) throw new ToolError('No singing was found. Try "All notes" instead.');
      } else {
        ctx.progress('Listening for notes', 20);
        const raw = join(ctx.dir, 'mono.f32');
        await monoSamples(ctx.ffmpeg, ctx.input, raw, RATE);
        notes = toMidiNotes(dropOvertones(await find(raw, ctx.seconds)));
        if (!notes.length) throw new ToolError('No clear notes were found in this audio.');
      }
      ctx.progress('Saving', 95);
      const bpm = ctx.song?.bpm ?? DEFAULT_BPM;
      await ctx.put({ id: 'midi', label: what === 'melody' ? 'Melody' : 'All notes', kind: 'midi', durationMs: Math.round(ctx.seconds * 1000) }, writeMidi({ bpm, notes }), 'mid');
      return { info: { notes: notes.length, bpm } };
    },
  };
}
