/** MIDI files: notes to and from the standard .mid format, for the note editor. */

export interface MidiNote {
  /** 0..127; 60 is middle C. */
  midi: number;
  startMs: number;
  durMs: number;
  /** 1..127, how hard it is played. */
  velocity: number;
}

export interface MidiData {
  bpm: number;
  notes: MidiNote[];
}

export class MidiError extends Error {}

const TICKS = 480;
const MIN_NOTE_MS = 10;

/** In playing order: by start, then from low to high. */
export const sortNotes = (notes: readonly MidiNote[]): MidiNote[] => [...notes].sort((a, b) => a.startMs - b.startMs || a.midi - b.midi);

const whole = (v: number, lo: number, hi: number) => Math.max(lo, Math.min(hi, Math.round(v)));

/** Variable-length number, 7 bits a byte. */
function varLen(value: number): number[] {
  const out = [value & 0x7f];
  for (let v = value >> 7; v > 0; v >>= 7) out.unshift((v & 0x7f) | 0x80);
  return out;
}

const u32 = (v: number) => [(v >>> 24) & 255, (v >>> 16) & 255, (v >>> 8) & 255, v & 255];
const chars = (s: string) => [...s].map((c) => c.charCodeAt(0));

/** One track at a fixed tempo. Notes of one pitch that overlap are cut short, as a piano key would be. */
export function writeMidi({ bpm, notes }: MidiData): Uint8Array {
  const tempo = whole(60_000_000 / Math.max(1, bpm), 1, 0xffffff);
  const tick = (ms: number) => Math.max(0, Math.round((ms * 1000 * TICKS) / tempo));
  const events: { at: number; off: boolean; bytes: number[] }[] = [];
  const sorted = sortNotes(notes);
  sorted.forEach((n, i) => {
    const key = whole(n.midi, 0, 127);
    const from = tick(n.startMs);
    const next = sorted.slice(i + 1).find((x) => whole(x.midi, 0, 127) === key);
    let to = Math.max(from + 1, tick(n.startMs + n.durMs));
    if (next) to = Math.min(to, Math.max(from + 1, tick(next.startMs)));
    events.push({ at: from, off: false, bytes: [0x90, key, whole(n.velocity, 1, 127)] });
    events.push({ at: to, off: true, bytes: [0x80, key, 0] });
  });
  // At the same moment a key goes up before it goes down again.
  events.sort((a, b) => a.at - b.at || Number(b.off) - Number(a.off));
  const track = [0, 0xff, 0x51, 3, (tempo >> 16) & 255, (tempo >> 8) & 255, tempo & 255];
  let last = 0;
  for (const e of events) {
    for (const b of varLen(e.at - last)) track.push(b);
    track.push(...e.bytes);
    last = e.at;
  }
  track.push(0, 0xff, 0x2f, 0);
  return Uint8Array.from([...chars('MThd'), ...u32(6), 0, 0, 0, 1, TICKS >> 8, TICKS & 255, ...chars('MTrk'), ...u32(track.length), ...track]);
}

/** All the notes of a .mid file, drums left out. Throws a MidiError when it can't be read. */
export function readMidi(bytes: Uint8Array): MidiData {
  let at = 0;
  const byte = () => {
    if (at >= bytes.length) throw new MidiError('This MIDI file is cut short.');
    return bytes[at++];
  };
  const number = (size: number) => {
    let v = 0;
    for (let i = 0; i < size; i++) v = v * 256 + byte();
    return v;
  };
  const tag = () => String.fromCharCode(byte(), byte(), byte(), byte());
  const variable = () => {
    let v = 0;
    for (let i = 0; i < 4; i++) {
      const b = byte();
      v = v * 128 + (b & 0x7f);
      if (b < 0x80) return v;
    }
    throw new MidiError('This MIDI file is damaged.');
  };

  if (bytes.length < 14 || tag() !== 'MThd') throw new MidiError('This is not a MIDI file.');
  const headerEnd = number(4) + at;
  number(2);
  const tracks = number(2);
  const division = number(2);
  at = headerEnd;
  // With the top bit set, ticks are fractions of a film frame instead of a beat.
  const smpte = division & 0x8000 ? 256 - (division >> 8) : 0;
  const ticksPerSecond = smpte ? smpte * (division & 0xff) : 0;
  const perBeat = division & 0x7fff;
  if (smpte ? !ticksPerSecond : !perBeat) throw new MidiError('This MIDI file is damaged.');

  const tempos: { tick: number; tempo: number }[] = [];
  const raw: { key: number; velocity: number; from: number; to: number }[] = [];
  for (let t = 0; t < tracks && at + 8 <= bytes.length; ) {
    const name = tag();
    const size = number(4);
    const end = Math.min(bytes.length, at + size);
    if (name !== 'MTrk') {
      at = end;
      continue;
    }
    t++;
    let tick = 0;
    let status = 0;
    const open = new Map<number, { velocity: number; from: number }[]>();
    const close = (id: number, key: number) => {
      const n = open.get(id)?.shift();
      if (n) raw.push({ key, velocity: n.velocity, from: n.from, to: tick });
    };
    while (at < end) {
      tick += variable();
      let b = byte();
      if (b === 0xff) {
        const type = byte();
        const length = variable();
        if (type === 0x51 && length === 3) {
          tempos.push({ tick, tempo: number(3) });
        } else at += length;
        if (type === 0x2f) break;
        continue;
      }
      if (b === 0xf0 || b === 0xf7) {
        const length = variable();
        at += length;
        continue;
      }
      // A data byte here means: the same command as last time.
      if (b >= 0x80) {
        status = b;
        b = byte();
      }
      const command = status >> 4;
      const channel = status & 15;
      if (command < 8 || command === 15) throw new MidiError('This MIDI file is damaged.');
      const second = command === 12 || command === 13 ? 0 : byte();
      if (channel === 9) continue;
      const id = channel * 128 + b;
      if (command === 9 && second > 0) open.set(id, [...(open.get(id) ?? []), { velocity: second, from: tick }]);
      else if (command === 8 || command === 9) close(id, b);
    }
    for (const [id, list] of open) for (let i = list.length; i > 0; i--) close(id, id % 128);
    at = end;
  }

  tempos.sort((a, b) => a.tick - b.tick);
  const toMs = (tick: number): number => {
    if (smpte) return (tick * 1000) / ticksPerSecond;
    let ms = 0;
    let from = 0;
    let tempo = 500_000;
    for (const c of tempos) {
      if (c.tick >= tick) break;
      ms += ((c.tick - from) * tempo) / perBeat / 1000;
      from = c.tick;
      tempo = c.tempo;
    }
    return ms + ((tick - from) * tempo) / perBeat / 1000;
  };
  const notes = raw.map((n) => {
    // Both ends are rounded, not the length, so saving a file again doesn't move a note's end.
    const startMs = Math.round(toMs(n.from));
    return { midi: n.key, velocity: n.velocity, startMs, durMs: Math.max(MIN_NOTE_MS, Math.round(toMs(n.to)) - startMs) };
  });
  const tempo = tempos[0]?.tempo || 500_000;
  return { bpm: Math.round((60_000_000 / tempo) * 100) / 100, notes: sortNotes(notes) };
}

/** Notes moved to the nearest grid step (`division` steps per beat); never shorter than one step. */
export function quantize(notes: readonly MidiNote[], bpm: number, division: number): MidiNote[] {
  const step = 60_000 / bpm / division;
  return notes.map((n) => ({ ...n, startMs: Math.round(Math.round(n.startMs / step) * step), durMs: Math.round(Math.max(1, Math.round(n.durMs / step)) * step) }));
}
