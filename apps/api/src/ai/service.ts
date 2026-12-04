import Anthropic from '@anthropic-ai/sdk';
import { z } from 'zod';
import type { CreateSongInput, Exercise, LyricLine, Part, SectionKind, ShayariText, Song, SongLyrics, SuggestLyricsInput, SuggestShayariInput, Take, TakeScore, VoiceProfile } from '../shared.ts';
import { HttpError } from '../errors.ts';
import { PartSchema, SectionKindSchema } from '../schemas.ts';
import { notesFor, rulePlan } from '../coach.ts';
import { callStructured, type StructuredCall } from './claude.ts';
import * as P from './prompts.ts';
import type { TrickySpotInfo } from './prompts.ts';

export interface RawLine {
  section: SectionKind;
  text: string;
  part: Part;
}

export interface LyricsDraft {
  title: string;
  /** Null = let the server pick from the voice profile. */
  key: string | null;
  lines: RawLine[];
}

export type AiProvider = 'anthropic' | 'openai';

/** Provider-neutral structured-output call (Claude in claude.ts, OpenAI in openai.ts). */
export type StructuredCaller = <S extends z.ZodType>(call: StructuredCall<S>) => Promise<z.infer<S>>;

export interface AiService {
  /** `mock` is the test double in test/mock-ai.ts. */
  readonly mode: 'off' | 'live' | 'mock';
  writeSong(input: CreateSongInput, profile?: VoiceProfile): Promise<LyricsDraft>;
  /** `input.count` (2–5) different lyric takes on the user's thought, for POST /api/songs/suggest. */
  suggestLyrics(input: SuggestLyricsInput & { count: number }): Promise<SongLyrics[]>;
  /** `input.count` (1–4) different shayari on the user's thought, each exactly `input.lines` lines, for POST /api/shayari/suggest. */
  suggestShayari(input: SuggestShayariInput & { count: number }): Promise<ShayariText[]>;
  /** New lines for the first block of `section` in the song. */
  rewriteSection(song: Song, section: SectionKind, instruction?: string): Promise<Omit<RawLine, 'section'>[]>;
  /** Personalised tips for a take, or null to keep the rule-based tips from scoreTake. */
  takeTips(song: Song, take: { choice: Take['choice']; transpose: number }, score: TakeScore, profile?: VoiceProfile): Promise<string[] | null>;
  dailyPlan(profile: VoiceProfile, takes: Take[], spots: TrickySpotInfo[], songs: Map<string, Song>): Promise<Exercise[]>;
}

// ---------------- off (no AI key) ----------------

/** Lyrics are only ever written by the AI from the user's thoughts; without one, say so. */
function aiNotConfigured(): HttpError {
  return new HttpError(503, 'ai_not_configured', 'Song writing is not set up on this server yet: it needs an AI key. Your idea is safe; you can also write your own lyrics.');
}

/** No AI key: lyric calls fail with a clear error, coaching uses its rules (computed from the singer's own data). */
export class OffAi implements AiService {
  readonly mode = 'off' as const;

  async writeSong(): Promise<LyricsDraft> {
    throw aiNotConfigured();
  }

  async suggestLyrics(): Promise<SongLyrics[]> {
    throw aiNotConfigured();
  }

  async suggestShayari(): Promise<ShayariText[]> {
    throw new HttpError(503, 'ai_not_configured', 'Writing shayari is not set up on this server yet: it needs an AI key. You can still write your own.');
  }

  async rewriteSection(): Promise<Omit<RawLine, 'section'>[]> {
    throw aiNotConfigured();
  }

  async takeTips(): Promise<string[] | null> {
    return null;
  }

  async dailyPlan(profile: VoiceProfile, takes: Take[], spots: TrickySpotInfo[], songs: Map<string, Song>): Promise<Exercise[]> {
    return rulePlan(profile, takes, spots, songs);
  }
}

// ---------------- live (Claude or OpenAI) ----------------

const LyricsSchema = z.object({
  title: z.string().describe('Short song title, max 5 words.'),
  key: z.string().describe('Suggested key, e.g. "G major" or "F# minor".'),
  lines: z.array(z.object({ section: SectionKindSchema, part: PartSchema, text: z.string() })),
});

// No array min/max here: structured outputs only enforce minItems 0/1, so the count is checked after parsing.
const SuggestionsSchema = z.object({
  suggestions: z.array(
    z.object({
      angle: z.string().describe('A few words naming the angle this take uses.'),
      title: z.string().describe('Short song title, max 5 words. Different from every other take.'),
      lines: z.array(z.object({ section: SectionKindSchema, part: PartSchema, text: z.string() })),
    }),
  ),
});

/** Comparison key: lowercase letters/digits only. Vowel signs count, or "दिल" and "दल" would be the same. */
function norm(t: string): string {
  return t.toLowerCase().replace(/[^\p{L}\p{M}\p{N}]+/gu, '');
}

// The line count is checked after parsing, as for SuggestionsSchema.
const ShayariSchema = z.object({
  shayaris: z.array(
    z.object({
      angle: z.string().describe('A few words naming the angle this take uses.'),
      title: z.string().describe('1–4 words, in the language and script of the shayari. Different from every other take.'),
      lines: z.array(z.string()).describe('Exactly the requested number of lines, one line per entry.'),
      glossary: z.array(z.object({ word: z.string(), meaning: z.string() })).describe('Hard words in this take and their simple meaning; may be empty.'),
      highlights: z
        .array(z.string())
        .describe('1–3 words or short phrases that carry the feeling of this take, each copied exactly (same letters and spelling) from one of its lines.'),
    }),
  ),
});

const SectionSchema = z.object({
  lines: z.array(z.object({ part: PartSchema, text: z.string() })),
});

const TipsSchema = z.object({ tips: z.array(z.string()).describe('2 or 3 tips, most important first.') });

const PlanSchema = z.object({
  exercises: z.array(
    z.object({
      kind: z.enum(['warmup', 'range', 'pitch', 'breath', 'tricky-spot']),
      title: z.string(),
      description: z.string(),
      minutes: z.number().int(),
      songId: z.string().nullable().describe('Only for tricky-spot; copied from the list.'),
      lineId: z.string().nullable().describe('Only for tricky-spot; copied from the list.'),
    }),
  ),
});

const KEY_RE = /^([A-G](?:#|b)?) (major|minor)$/;

function cleanText(t: string): string {
  return t.replace(/\s+/g, ' ').trim().slice(0, 200);
}

export class LiveAi implements AiService {
  readonly mode = 'live' as const;
  readonly provider: AiProvider;
  private call: StructuredCaller;

  /** Pass an Anthropic client (Claude) or any StructuredCaller, e.g. `openAiCaller(...)`. */
  constructor(clientOrCaller: Anthropic | StructuredCaller, provider?: AiProvider) {
    if (clientOrCaller instanceof Anthropic) {
      const client = clientOrCaller;
      this.call = (c) => callStructured(client, c);
      this.provider = 'anthropic';
    } else {
      this.call = clientOrCaller;
      this.provider = provider ?? 'openai';
    }
  }

  async writeSong(input: CreateSongInput, profile?: VoiceProfile): Promise<LyricsDraft> {
    const out = await this.call({
      label: 'draft',
      system: P.LYRICS_SYSTEM,
      user: P.lyricsUserPrompt(input, profile),
      schema: LyricsSchema,
      effort: 'medium',
    });
    const lines = out.lines
      .map((l) => ({ section: l.section, part: input.isDuet ? l.part : ('both' as const), text: cleanText(l.text) }))
      .filter((l) => l.text.length > 0)
      .slice(0, 40);
    if (lines.length < 4) throw new HttpError(502, 'ai_bad_output', 'The AI returned too few lyric lines. Please try again.');
    return { title: cleanText(out.title).slice(0, 80) || 'Untitled Song', key: KEY_RE.test(out.key.trim()) ? out.key.trim() : null, lines };
  }

  async suggestLyrics(input: SuggestLyricsInput & { count: number }): Promise<SongLyrics[]> {
    const out = await this.call({
      label: 'suggest',
      system: P.SUGGEST_SYSTEM,
      user: P.suggestUserPrompt(input),
      schema: SuggestionsSchema,
      effort: 'medium',
      // Under the SDK's non-streaming limit (~21k); 5 short songs plus thinking fit easily.
      maxTokens: 20000,
    });
    const seen = new Set<string>();
    const takes: SongLyrics[] = [];
    for (const s of out.suggestions) {
      const lines = s.lines
        .map((l) => ({ section: l.section, part: input.isDuet ? l.part : ('both' as const), text: cleanText(l.text) }))
        .filter((l) => l.text.length > 0)
        .slice(0, 40);
      if (lines.length < 4) continue;
      const title = cleanText(s.title).slice(0, 80) || 'Untitled Song';
      // Drop near-duplicates: same title or same opening line as an earlier take.
      const keys = [norm(title), norm(lines[0].text)];
      if (keys.some((k) => seen.has(k))) continue;
      keys.forEach((k) => seen.add(k));
      takes.push({ title, lines });
      if (takes.length === input.count) break;
    }
    if (takes.length < input.count) {
      throw new HttpError(502, 'ai_bad_output', `The AI returned only ${takes.length} of ${input.count} lyric ideas. Please try again.`);
    }
    return takes;
  }

  async suggestShayari(input: SuggestShayariInput & { count: number }): Promise<ShayariText[]> {
    const out = await this.call({
      label: 'shayari',
      system: P.SHAYARI_SYSTEM,
      user: P.shayariUserPrompt(input),
      schema: ShayariSchema,
      // Low, not medium: same quality in tests, ~15–20 s instead of ~55–80 s for 2 takes (gpt-5.4, Dec 2026).
      effort: 'low',
      maxTokens: 12000,
    });
    return pickShayari(out.shayaris, input);
  }

  async rewriteSection(song: Song, section: SectionKind, instruction?: string): Promise<Omit<RawLine, 'section'>[]> {
    const out = await this.call({
      label: 'regenerate-section',
      system: P.SECTION_SYSTEM,
      user: P.sectionUserPrompt(song, section, instruction),
      schema: SectionSchema,
      effort: 'medium',
    });
    const lines = out.lines
      .map((l) => ({ part: song.isDuet ? l.part : ('both' as const), text: cleanText(l.text) }))
      .filter((l) => l.text.length > 0)
      .slice(0, 8);
    if (lines.length === 0) throw new HttpError(502, 'ai_bad_output', 'The AI returned an empty section. Please try again.');
    return lines;
  }

  async takeTips(song: Song, take: { choice: Take['choice']; transpose: number }, score: TakeScore, profile?: VoiceProfile): Promise<string[] | null> {
    const out = await this.call({
      label: 'take-tips',
      system: P.COACH_TIPS_SYSTEM,
      user: P.coachTipsUserPrompt(song, take, score, profile),
      schema: TipsSchema,
      effort: 'low',
      maxTokens: 4000,
    });
    const tips = out.tips.map(cleanText).filter(Boolean).slice(0, 3);
    return tips.length ? tips : null;
  }

  async dailyPlan(profile: VoiceProfile, takes: Take[], spots: TrickySpotInfo[], songs: Map<string, Song>): Promise<Exercise[]> {
    const out = await this.call({
      label: 'coach-plan',
      system: P.DAILY_PLAN_SYSTEM,
      user: P.dailyPlanUserPrompt(profile, takes, spots),
      schema: PlanSchema,
      effort: 'medium',
      maxTokens: 8000,
    });
    const allowed = new Map(spots.map((s) => [s.lineId, s]));
    const plan: Exercise[] = [];
    for (const e of out.exercises.slice(0, 8)) {
      const base = { id: `ex-${crypto.randomUUID().slice(0, 8)}`, title: cleanText(e.title).slice(0, 80), description: cleanText(e.description), minutes: Math.max(1, Math.min(15, e.minutes)) };
      if (e.kind === 'tricky-spot') {
        const spot = e.lineId ? allowed.get(e.lineId) : undefined;
        if (!spot) continue; // the model referenced a line we didn't give it
        plan.push({ ...base, kind: 'tricky-spot', songId: spot.songId, lineId: spot.lineId, notes: notesFor('tricky-spot', profile, songs.get(spot.songId), spot.lineId) });
      } else {
        plan.push({ ...base, kind: e.kind, notes: notesFor(e.kind, profile) });
      }
    }
    if (plan.length === 0) throw new HttpError(502, 'ai_bad_output', 'The AI returned an empty plan. Please try again.');
    return plan;
  }
}

/**
 * The highlights worth keeping: at most 3, each found in one of the lines (as written, or ignoring
 * case, in which case the line's own spelling is kept), no repeats.
 */
export function pickHighlights(raw: string[], lines: string[]): string[] {
  const out: string[] = [];
  for (const h of raw) {
    const want = cleanText(h).replace(/^["'“”‘’]+|["'“”‘’.,!?;:।]+$/gu, '').slice(0, 60);
    if (!want) continue;
    let found: string | undefined;
    for (const line of lines) {
      if (line.includes(want)) {
        found = want;
        break;
      }
      const at = line.toLowerCase().indexOf(want.toLowerCase());
      // Lowercasing can change a string's length (e.g. "İ"); only trust same-length matches.
      if (at >= 0 && line.toLowerCase().length === line.length) {
        found = line.slice(at, at + want.length);
        break;
      }
    }
    if (found && !out.some((o) => o.toLowerCase() === found.toLowerCase())) out.push(found);
    if (out.length === 3) break;
  }
  return out;
}

/**
 * The takes worth showing: exactly `input.lines` lines each (a model sometimes splits a line in two, or
 * adds an empty one), no near-duplicates, glossary words and highlights that are really in the take.
 */
export function pickShayari(
  raw: { title: string; lines: string[]; glossary: { word: string; meaning: string }[]; highlights?: string[] }[],
  input: { lines: number; count: number },
): ShayariText[] {
  const seen = new Set<string>();
  const takes: ShayariText[] = [];
  for (const s of raw) {
    const lines = s.lines
      .flatMap((l) => l.split('\n'))
      .map((l) => cleanText(l).slice(0, 160))
      .filter(Boolean);
    if (lines.length < input.lines) continue;
    const kept = lines.slice(0, input.lines);
    const title = cleanText(s.title).slice(0, 80);
    const keys = [norm(kept[0]), ...(title ? [norm(title)] : [])];
    if (keys.some((k) => seen.has(k))) continue;
    keys.forEach((k) => seen.add(k));
    const text = norm(kept.join(' '));
    const glossary = s.glossary
      .map((g) => ({ word: cleanText(g.word).slice(0, 60), meaning: cleanText(g.meaning).slice(0, 160) }))
      .filter((g) => g.word && g.meaning && text.includes(norm(g.word)))
      .slice(0, 5);
    takes.push({ title, lines: kept, glossary, highlights: pickHighlights(s.highlights ?? [], kept) });
    if (takes.length === input.count) break;
  }
  if (takes.length < input.count) {
    throw new HttpError(502, 'ai_bad_output', `The AI returned only ${takes.length} of ${input.count} shayari. Please try again.`);
  }
  return takes;
}

/** Lines of the first contiguous block of `section`. */
export function firstBlock(lines: LyricLine[], section: SectionKind): LyricLine[] {
  const start = lines.findIndex((l) => l.section === section);
  if (start < 0) return [];
  let end = start;
  while (end + 1 < lines.length && lines[end + 1].section === section) end++;
  return lines.slice(start, end + 1);
}
