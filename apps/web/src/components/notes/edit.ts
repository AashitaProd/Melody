/** The note editor's state: notes, what is selected, and undo. No React in here. */
import { quantize, sortNotes, type MidiData, type MidiNote } from "@songmate/shared";

export interface EditNote extends MidiNote {
  id: number;
}

interface Snapshot {
  notes: EditNote[];
  bpm: number;
}

export interface EditState extends Snapshot {
  selected: ReadonlySet<number>;
  past: Snapshot[];
  future: Snapshot[];
  nextId: number;
  /** The notes as they were last saved (or opened). */
  saved: Snapshot;
}

export const MIN_MS = 30;
export const MAX_MIDI = 127;
/** The server takes at most this many. */
export const MAX_NOTES = 10_000;
const MAX_START_MS = 1_200_000;
const MAX_DUR_MS = 600_000;
const UNDO_STEPS = 100;

export type EditAction =
  | { type: "open"; data: MidiData }
  | { type: "saved"; notes: EditNote[]; bpm: number }
  | { type: "select"; ids: Iterable<number>; mode?: "only" | "toggle" | "add" }
  | { type: "selectAll" }
  | { type: "add"; note: MidiNote }
  | { type: "paste"; notes: readonly MidiNote[]; atMs: number }
  | { type: "remove"; ids?: Iterable<number> }
  | { type: "move"; dMs: number; dMidi: number }
  | { type: "resize"; dMs: number }
  | { type: "velocity"; value: number }
  | { type: "bpm"; value: number }
  | { type: "quantize"; division: number }
  | { type: "undo" }
  | { type: "redo" };

export function openState(data: MidiData): EditState {
  const notes = sortNotes(data.notes).map((n, i) => ({ ...n, id: i + 1 }));
  const now = { notes, bpm: data.bpm };
  return { ...now, selected: new Set(), past: [], future: [], nextId: notes.length + 1, saved: now };
}

export const toData = (s: Snapshot): MidiData => ({ bpm: s.bpm, notes: sortNotes(s.notes).map(({ midi, startMs, durMs, velocity }) => ({ midi, startMs, durMs, velocity })) });

export const isDirty = (s: EditState) => s.notes !== s.saved.notes || s.bpm !== s.saved.bpm;

export const lastEnd = (notes: readonly MidiNote[]) => notes.reduce((end, n) => Math.max(end, n.startMs + n.durMs), 0);

const clamp = (v: number, lo: number, hi: number) => Math.max(lo, Math.min(hi, v));

const tidy = <T extends MidiNote>(n: T): T => ({
  ...n,
  midi: clamp(Math.round(n.midi), 0, MAX_MIDI),
  startMs: clamp(Math.round(n.startMs), 0, MAX_START_MS),
  durMs: clamp(Math.round(n.durMs), MIN_MS, MAX_DUR_MS),
  velocity: clamp(Math.round(n.velocity), 1, 127),
});

/** A move of the chosen notes that keeps every one of them on the keyboard and after the start. */
export function limitMove(chosen: readonly MidiNote[], dMs: number, dMidi: number): { dMs: number; dMidi: number } {
  if (!chosen.length) return { dMs: 0, dMidi: 0 };
  let first = Infinity;
  let last = 0;
  let low = Infinity;
  let high = 0;
  for (const n of chosen) {
    first = Math.min(first, n.startMs);
    last = Math.max(last, n.startMs);
    low = Math.min(low, n.midi);
    high = Math.max(high, n.midi);
  }
  return { dMs: clamp(dMs, -first, MAX_START_MS - last), dMidi: clamp(dMidi, -low, MAX_MIDI - high) };
}

const chosenNotes = (s: EditState) => s.notes.filter((n) => s.selected.has(n.id));

/** A change that can be undone. */
function change(s: EditState, next: Partial<Snapshot> & { selected?: ReadonlySet<number>; nextId?: number }): EditState {
  const before: Snapshot = { notes: s.notes, bpm: s.bpm };
  return { ...s, ...next, past: [...s.past.slice(-(UNDO_STEPS - 1)), before], future: [] };
}

const edit = (s: EditState, fn: (n: EditNote) => EditNote): EditState =>
  s.selected.size ? change(s, { notes: s.notes.map((n) => (s.selected.has(n.id) ? tidy(fn(n)) : n)) }) : s;

const keepExisting = (selected: ReadonlySet<number>, notes: readonly EditNote[]) => new Set(notes.filter((n) => selected.has(n.id)).map((n) => n.id));

export function reduce(s: EditState, a: EditAction): EditState {
  switch (a.type) {
    case "open":
      return openState(a.data);
    case "saved":
      return { ...s, saved: { notes: a.notes, bpm: a.bpm } };
    case "select": {
      const next = a.mode && a.mode !== "only" ? new Set(s.selected) : new Set<number>();
      for (const id of a.ids) {
        if (a.mode === "toggle" && next.has(id)) next.delete(id);
        else next.add(id);
      }
      return { ...s, selected: next };
    }
    case "selectAll":
      return { ...s, selected: new Set(s.notes.map((n) => n.id)) };
    case "add": {
      if (s.notes.length >= MAX_NOTES) return s;
      return change(s, { notes: [...s.notes, { ...tidy(a.note), id: s.nextId }], selected: new Set([s.nextId]), nextId: s.nextId + 1 });
    }
    case "paste": {
      const room = a.notes.slice(0, MAX_NOTES - s.notes.length);
      if (!room.length) return s;
      const first = Math.min(...room.map((n) => n.startMs));
      const made = room.map((n, i) => ({ ...tidy({ ...n, startMs: n.startMs - first + a.atMs }), id: s.nextId + i }));
      return change(s, { notes: [...s.notes, ...made], selected: new Set(made.map((n) => n.id)), nextId: s.nextId + made.length });
    }
    case "remove": {
      const gone = a.ids ? new Set(a.ids) : s.selected;
      if (!s.notes.some((n) => gone.has(n.id))) return s;
      const notes = s.notes.filter((n) => !gone.has(n.id));
      return change(s, { notes, selected: keepExisting(s.selected, notes) });
    }
    case "move": {
      const { dMs, dMidi } = limitMove(chosenNotes(s), a.dMs, a.dMidi);
      return dMs || dMidi ? edit(s, (n) => ({ ...n, startMs: n.startMs + dMs, midi: n.midi + dMidi })) : s;
    }
    case "resize":
      return a.dMs ? edit(s, (n) => ({ ...n, durMs: n.durMs + a.dMs })) : s;
    case "velocity":
      return edit(s, (n) => ({ ...n, velocity: a.value }));
    case "bpm": {
      const bpm = clamp(a.value, 20, 400);
      return Number.isFinite(bpm) && bpm !== s.bpm ? change(s, { bpm }) : s;
    }
    case "quantize": {
      const chosen = s.selected.size ? s.selected : new Set(s.notes.map((n) => n.id));
      const moved = new Map(quantize(s.notes.filter((n) => chosen.has(n.id)), s.bpm, a.division).map((n) => [(n as EditNote).id, n]));
      const notes = s.notes.map((n) => {
        const m = moved.get(n.id);
        return m ? tidy({ ...n, startMs: m.startMs, durMs: m.durMs }) : n;
      });
      return notes.some((n, i) => n.startMs !== s.notes[i].startMs || n.durMs !== s.notes[i].durMs) ? change(s, { notes }) : s;
    }
    case "undo": {
      const before = s.past.at(-1);
      if (!before) return s;
      return { ...s, ...before, past: s.past.slice(0, -1), future: [{ notes: s.notes, bpm: s.bpm }, ...s.future], selected: keepExisting(s.selected, before.notes) };
    }
    case "redo": {
      const after = s.future[0];
      if (!after) return s;
      return { ...s, ...after, past: [...s.past, { notes: s.notes, bpm: s.bpm }], future: s.future.slice(1), selected: keepExisting(s.selected, after.notes) };
    }
  }
}
