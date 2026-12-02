import { midiToHz } from '../shared.ts';
import type { LyricLine, Song } from '../shared.ts';
import { computePartGates, gateGainAt } from '../duet.ts';

export type MockTrack = 'instrumental' | 'full' | 'male' | 'female';

const SAMPLE_RATE = 8000;
/** Under 4 MB of WAV: Vercel refuses responses over 4.5 MB. */
const MAX_MS = 8 * 60 * 1000;

function wav(samples: Float32Array): Uint8Array<ArrayBuffer> {
  // 8-bit unsigned mono PCM keeps placeholder files small.
  const buf = new Uint8Array(new ArrayBuffer(44 + samples.length));
  const dv = new DataView(buf.buffer);
  const str = (o: number, s: string) => [...s].forEach((ch, i) => dv.setUint8(o + i, ch.charCodeAt(0)));
  str(0, 'RIFF');
  dv.setUint32(4, 36 + samples.length, true);
  str(8, 'WAVE');
  str(12, 'fmt ');
  dv.setUint32(16, 16, true);
  dv.setUint16(20, 1, true); // PCM
  dv.setUint16(22, 1, true); // mono
  dv.setUint32(24, SAMPLE_RATE, true);
  dv.setUint32(28, SAMPLE_RATE, true); // byte rate
  dv.setUint16(32, 1, true); // block align
  dv.setUint16(34, 8, true); // bits
  str(36, 'data');
  dv.setUint32(40, samples.length, true);
  for (let i = 0; i < samples.length; i++) buf[44 + i] = Math.round(128 + Math.max(-1, Math.min(1, samples[i])) * 127);
  return buf;
}

function addNotes(out: Float32Array, lines: LyricLine[], gain: number) {
  for (const line of lines) {
    for (const n of line.notes) {
      const hz = midiToHz(n.midi);
      const s0 = Math.floor((n.startMs / 1000) * SAMPLE_RATE);
      const len = Math.floor((n.durMs / 1000) * SAMPLE_RATE);
      const ramp = Math.min(160, len >> 2);
      for (let i = 0; i < len && s0 + i < out.length; i++) {
        const env = Math.min(1, i / ramp, (len - i) / ramp);
        out[s0 + i] += gain * env * Math.sin((2 * Math.PI * hz * i) / SAMPLE_RATE);
      }
    }
  }
}

/** The song `transpose` semitones higher, at `tempo` × speed. */
function shiftSong(song: Song, transpose: number, tempo: number): Song {
  return {
    ...song,
    bpm: song.bpm * tempo,
    durationMs: song.durationMs / tempo,
    lines: song.lines.map((l) => ({
      ...l,
      startMs: l.startMs / tempo,
      endMs: l.endMs / tempo,
      notes: l.notes.map((n) => ({ ...n, midi: n.midi + transpose, startMs: n.startMs / tempo, durMs: n.durMs / tempo })),
    })),
  };
}

/** Renders a placeholder track for a song as a WAV file, optionally in another key / speed. Deterministic. */
export function renderMockTrack(original: Song, track: MockTrack, transpose = 0, tempo = 1): Uint8Array<ArrayBuffer> {
  const song = transpose === 0 && tempo === 1 ? original : shiftSong(original, transpose, tempo);
  const durationMs = Math.min(song.durationMs, MAX_MS);
  const out = new Float32Array(Math.ceil((durationMs / 1000) * SAMPLE_RATE));

  if (track === 'instrumental') {
    // Soft click on every beat, accent on the bar.
    const beatMs = 60000 / song.bpm;
    for (let b = 0; b * beatMs < durationMs; b++) {
      const s0 = Math.floor(((b * beatMs) / 1000) * SAMPLE_RATE);
      const hz = b % 4 === 0 ? 1200 : 800;
      for (let i = 0; i < 240 && s0 + i < out.length; i++) {
        out[s0 + i] += 0.3 * (1 - i / 240) * Math.sin((2 * Math.PI * hz * i) / SAMPLE_RATE);
      }
    }
    return wav(out);
  }

  // The "vocal stem": every line's melody.
  addNotes(out, song.lines, 0.5);
  if (track === 'full') return wav(out);

  // Per-part guide vocal = vocal stem gated by that part's windows (PLAN.md duet split).
  const gates = computePartGates(song.lines, durationMs, { timelineDurationMs: durationMs })[track];
  for (let i = 0; i < out.length; i++) out[i] *= gateGainAt(gates, (i / SAMPLE_RATE) * 1000);
  return wav(out);
}
