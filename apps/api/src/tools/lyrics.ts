/** The words of a result: the song it came from, plus what later tools added or replaced. */
import type { LyricLine, Song, ToolRun } from '../shared.ts';

/** Typed lyrics as lines: empty lines and [Section] tags are left out. */
export function typedLines(text: string): string[] {
  return text
    .split(/\r?\n/)
    .map((l) => l.trim())
    .filter((l) => l && !/^\[[^\]]*\]$/.test(l))
    .map((l) => l.slice(0, 200));
}

export const msRange = (p: Record<string, unknown>) => ({ startMs: Number(p.startMs), endMs: Number(p.endMs) });

/** Puts `texts` over a stretch of time, evenly. */
function spread(texts: string[], startMs: number, endMs: number, like: Pick<LyricLine, 'section' | 'part'>): LyricLine[] {
  const each = (endMs - startMs) / Math.max(1, texts.length);
  return texts.map((text, i) => ({
    id: '',
    section: like.section,
    part: like.part,
    text,
    startMs: Math.round(startMs + i * each),
    endMs: Math.round(startMs + (i + 1) * each),
    notes: [],
  }));
}

const middle = (l: LyricLine) => (l.startMs + l.endMs) / 2;

/** The lines after `chain` (oldest run first) was applied to the song's own. */
export function chainLines(song: Pick<Song, 'lines'>, chain: Pick<ToolRun, 'tool' | 'params'>[]): LyricLine[] {
  let lines = song.lines;
  for (const { tool, params } of chain) {
    const texts = typeof params.lyrics === 'string' ? typedLines(params.lyrics) : [];
    if (tool === 'extend') {
      const from = Number(params.fromMs);
      const kept = lines.filter((l) => l.startMs < from);
      lines = [...kept, ...spread(texts, from, from + Number(params.seconds) * 1000, kept.at(-1) ?? { section: 'verse', part: 'both' })];
    } else if (tool === 'replace' && texts.length) {
      const { startMs, endMs } = msRange(params);
      const cut = lines.filter((l) => middle(l) >= startMs && middle(l) < endMs);
      const before = lines.filter((l) => middle(l) < startMs);
      const after = lines.filter((l) => middle(l) >= endMs);
      lines = [...before, ...spread(texts, startMs, endMs, cut[0] ?? before.at(-1) ?? { section: 'verse', part: 'both' }), ...after];
    }
  }
  return lines;
}
