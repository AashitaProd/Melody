/** Rule-based coaching: daily plans and exercise notes. Used in mock mode and to enrich live plans. */
import { randomUUID } from 'node:crypto';
import { midiToName } from './shared.ts';
import type { Exercise, ExerciseKind, LineScore, MelodyNote, Song, Take, VoiceProfile } from './shared.ts';
import type { TrickySpotInfo } from './ai/prompts.ts';

const exId = () => `ex-${randomUUID().slice(0, 8)}`;

function seq(midis: number[], noteMs: number, gapMs = 80): MelodyNote[] {
  return midis.map((midi, i) => ({ midi, startMs: i * (noteMs + gapMs), durMs: noteMs }));
}

/** Target notes for an exercise, generated for the singer's comfortable range. */
export function notesFor(kind: ExerciseKind, p: VoiceProfile, song?: Song, lineId?: string): MelodyNote[] | undefined {
  const lo = p.comfortLowMidi;
  const hi = p.comfortHighMidi;
  const mid = Math.round((lo + hi) / 2);
  const five = [0, 2, 4, 5, 7];
  switch (kind) {
    case 'warmup': {
      const root = Math.min(lo + 2, hi - 7);
      const up = five.map((s) => root + s);
      return seq([...up, ...up.slice(0, -1).reverse()], 400);
    }
    case 'pitch':
      return seq([mid - 3, mid, mid + 2, mid - 1], 2000, 600);
    case 'range': {
      // Five-note scale whose top lands one semitone above the comfortable top.
      const root = hi + 1 - 7;
      const up = five.map((s) => root + s);
      return seq([...up, ...up.slice(0, -1).reverse()], 450);
    }
    case 'tricky-spot': {
      const line = song?.lines.find((l) => l.id === lineId);
      if (!line?.notes.length) return undefined;
      const t0 = line.notes[0].startMs;
      return line.notes.map((n) => ({ ...n, startMs: n.startMs - t0 }));
    }
    default:
      return undefined;
  }
}

/** Worst lines from the most recent takes (newest first), deduplicated, max `limit`. */
export function collectTrickySpots(takes: Take[], songs: Map<string, Song>, limit = 3): TrickySpotInfo[] {
  const out: TrickySpotInfo[] = [];
  const seen = new Set<string>();
  const sorted = [...takes].sort((a, b) => b.createdAt.localeCompare(a.createdAt));
  for (const t of sorted) {
    for (const lineId of t.score?.trickySpots ?? []) {
      if (seen.has(lineId) || out.length >= limit) continue;
      seen.add(lineId);
      const ls: LineScore | undefined = t.score?.lines.find((l) => l.lineId === lineId);
      const song = songs.get(t.songId);
      const line = song?.lines.find((l) => l.id === lineId);
      out.push({
        songId: t.songId,
        lineId,
        songTitle: song?.title,
        text: line?.text,
        verdict: ls?.verdict,
        avgCentsOff: ls?.avgCentsOff,
        accuracy: ls?.accuracy,
      });
    }
  }
  return out;
}

function spotAdvice(s: TrickySpotInfo): string {
  const cents = s.avgCentsOff != null ? Math.abs(s.avgCentsOff) : undefined;
  switch (s.verdict) {
    case 'flat':
      return `You were flat${cents ? ` by about ${cents} cents` : ''} here. Hum it first, then sing it at 0.85× and think "up" on the long notes.`;
    case 'sharp':
      return `You were sharp${cents ? ` by about ${cents} cents` : ''} here. Relax your jaw, sing it softer and let the high notes float.`;
    case 'late':
      return 'Your entry was late. Breathe in one beat early and loop the line at 0.85× until the start lands on time.';
    case 'missed':
      return 'This line was mostly missed. Speak the words in rhythm, then loop it at 0.85× with the guide vocal on.';
    default:
      return 'Loop this line at 0.85× with the guide vocal on, then try it at full speed.';
  }
}

/** Deterministic daily plan (mock mode). */
export function rulePlan(profile: VoiceProfile, takes: Take[], spots: TrickySpotInfo[], songs: Map<string, Song>): Exercise[] {
  const lo = midiToName(profile.comfortLowMidi);
  const hi = midiToName(profile.comfortHighMidi);
  const recent = takes.slice(0, 5);
  const verdicts = recent.flatMap((t) => t.score?.lines.map((l) => l.verdict) ?? []);
  const count = (v: LineScore['verdict']) => verdicts.filter((x) => x === v).length;
  const avgStability = recent.length ? recent.reduce((a, t) => a + (t.score?.stability ?? profile.stability), 0) / recent.length : profile.stability;

  const plan: Exercise[] = [
    { id: exId(), kind: 'warmup', title: 'Lip trills', description: `Five-note slides up and down from ${midiToName(Math.min(profile.comfortLowMidi + 2, profile.comfortHighMidi - 7))}, loose and easy.`, minutes: 2, notes: notesFor('warmup', profile) },
    { id: exId(), kind: 'pitch', title: 'Match the note', description: `Hear each note in your ${lo}–${hi} range and hold it steady for 2 seconds.`, minutes: 3, notes: notesFor('pitch', profile) },
  ];

  if (avgStability < 70 || count('late') + count('missed') >= 2) {
    plan.push({ id: exId(), kind: 'breath', title: '4-7-8 breathing', description: 'Breathe in for 4, hold for 7, hiss out for 8. Builds support for long chorus notes.', minutes: 2 });
  }

  for (const s of spots.slice(0, 2)) {
    const song = songs.get(s.songId);
    plan.push({
      id: exId(),
      kind: 'tricky-spot',
      title: s.text ? `“${s.text.split(/\s+/).slice(0, 4).join(' ')}…”` : 'Tricky spot',
      description: spotAdvice(s),
      minutes: 4,
      songId: s.songId,
      lineId: s.lineId,
      notes: notesFor('tricky-spot', profile, song, s.lineId),
    });
  }

  plan.push({
    id: exId(),
    kind: 'range',
    title: `Stretch to ${midiToName(profile.comfortHighMidi + 1)}`,
    description: 'Five-note scales ending one semitone above your comfortable top. Stop before any strain.',
    minutes: 3,
    notes: notesFor('range', profile),
  });
  return plan;
}
