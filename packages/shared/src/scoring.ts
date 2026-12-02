import { centsOff } from './music.ts';
import type { LineScore, LyricLine, PitchSample, Part, SingChoice, TakeScore } from './types.ts';

/** Lines the user is responsible for, given their part choice. */
export function linesForChoice(lines: LyricLine[], choice: SingChoice): LyricLine[] {
  return lines.filter((l) => isUserLine(l.part, choice));
}

/** `solo` and `both` ("Both parts") sing every line; `male` / `female` sing their own and the shared ones. */
export function isUserLine(part: Part, choice: SingChoice): boolean {
  return choice === 'solo' || choice === 'both' || part === 'both' || part === choice;
}

/** Cents tolerance counted as "on pitch". Octave errors are forgiven (singer in another octave). */
const ON_PITCH_CENTS = 50;

function foldOctave(cents: number): number {
  // Map to [-600, 600) so singing an octave below/above counts as the same note.
  return ((((cents + 600) % 1200) + 1200) % 1200) - 600;
}

/**
 * Scores a take: compares sung pitch samples with the target melody of the user's lines.
 * `transpose` is the semitone shift applied in the studio.
 */
export function scoreTake(
  lines: LyricLine[],
  samples: PitchSample[],
  choice: SingChoice,
  transpose = 0,
): TakeScore {
  const mine = linesForChoice(lines, choice);
  const lineScores: LineScore[] = [];
  let stabilitySum = 0;
  let stabilityCount = 0;

  for (const line of mine) {
    let onPitch = 0;
    let total = 0;
    let voiced = 0;
    let centsSum = 0;
    let firstVoicedDelay: number | null = null;

    for (const note of line.notes) {
      const inNote = samples.filter((s) => s.tMs >= note.startMs && s.tMs < note.startMs + note.durMs);
      const target = note.midi + transpose;
      const cents: number[] = [];
      for (const s of inNote) {
        total++;
        if (s.hz == null) continue;
        voiced++;
        if (firstVoicedDelay == null) firstVoicedDelay = s.tMs - line.startMs;
        const c = foldOctave(centsOff(s.hz, target));
        cents.push(c);
        centsSum += c;
        if (Math.abs(c) <= ON_PITCH_CENTS) onPitch++;
      }
      if (cents.length > 2) {
        const mean = cents.reduce((a, b) => a + b, 0) / cents.length;
        const sd = Math.sqrt(cents.reduce((a, b) => a + (b - mean) ** 2, 0) / cents.length);
        stabilitySum += Math.max(0, 100 - sd);
        stabilityCount++;
      }
    }

    const accuracy = total === 0 ? 0 : Math.round((onPitch / total) * 100);
    const coverage = total === 0 ? 0 : voiced / total;
    const delay = firstVoicedDelay ?? 1000;
    const timing = Math.round(Math.max(0, Math.min(100, coverage * 100 - Math.max(0, delay - 150) / 10)));
    const avgCentsOff = voiced === 0 ? 0 : Math.round(centsSum / voiced);

    let verdict: LineScore['verdict'] = 'good';
    if (coverage < 0.2) verdict = 'missed';
    else if (accuracy >= 80) verdict = 'great';
    else if (delay > 400) verdict = 'late';
    else if (avgCentsOff > 30) verdict = 'sharp';
    else if (avgCentsOff < -30) verdict = 'flat';

    lineScores.push({ lineId: line.id, accuracy, timing, avgCentsOff, verdict });
  }

  const avg = (xs: number[]) => (xs.length ? Math.round(xs.reduce((a, b) => a + b, 0) / xs.length) : 0);
  const pitch = avg(lineScores.map((l) => l.accuracy));
  const timing = avg(lineScores.map((l) => l.timing));
  const stability = stabilityCount ? Math.round(stabilitySum / stabilityCount) : 0;
  const overall = Math.round(pitch * 0.6 + timing * 0.25 + stability * 0.15);

  const trickySpots = [...lineScores]
    .filter((l) => l.verdict !== 'great')
    .sort((a, b) => a.accuracy - b.accuracy)
    .slice(0, 3)
    .map((l) => l.lineId);

  return { overall, pitch, timing, stability, lines: lineScores, trickySpots, tips: tipsFor(lineScores) };
}

function tipsFor(lines: LineScore[]): string[] {
  const tips: string[] = [];
  const count = (v: LineScore['verdict']) => lines.filter((l) => l.verdict === v).length;
  if (count('flat') >= 2) tips.push('You tend to go flat on longer notes — support with more breath and think "up" as you hold.');
  if (count('sharp') >= 2) tips.push('Some notes are sharp — relax your throat and avoid pushing on higher notes.');
  if (count('late') >= 2) tips.push('Entries are a little late — breathe in one beat before each line starts.');
  if (count('missed') >= 1) tips.push('A few lines were missed — try the slower tempo (0.85×) and loop those lines.');
  if (tips.length === 0) tips.push('Great control! Try transposing up +1 to stretch your range.');
  return tips;
}
