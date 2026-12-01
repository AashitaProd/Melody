import Anthropic from '@anthropic-ai/sdk';
import { z } from 'zod';
import { draftSong } from '../shared.ts';
import type { CreateSongInput, Exercise, LyricLine, Part, SectionKind, Song, SongLyrics, SuggestLyricsInput, Take, TakeScore, VoiceProfile } from '../shared.ts';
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
  readonly mode: 'mock' | 'live';
  writeSong(input: CreateSongInput, profile?: VoiceProfile): Promise<LyricsDraft>;
  /** `input.count` (4–5) different lyric takes on the user's thought, for POST /api/songs/suggest. */
  suggestLyrics(input: SuggestLyricsInput & { count: number }): Promise<SongLyrics[]>;
  /** New lines for the first block of `section` in the song. */
  rewriteSection(song: Song, section: SectionKind, instruction?: string): Promise<Omit<RawLine, 'section'>[]>;
  /** Personalised tips for a take, or null to keep the rule-based tips from scoreTake. */
  takeTips(song: Song, take: { choice: Take['choice']; transpose: number }, score: TakeScore, profile?: VoiceProfile): Promise<string[] | null>;
  dailyPlan(profile: VoiceProfile, takes: Take[], spots: TrickySpotInfo[], songs: Map<string, Song>): Promise<Exercise[]>;
}

// ---------------- mock ----------------

const SECTION_BANK: Record<SectionKind, string[]> = {
  intro: ['Hmm, hmm, here we go', 'Close your eyes and let it flow'],
  verse: ['Morning light across the floor', 'Footsteps fading out the door', 'Little things I can’t forget', 'Every word we haven’t said yet', 'Coffee cold beside the bed', 'Songs still playing in my head'],
  prechorus: ['And I can feel it coming near', 'Every doubt just disappears'],
  chorus: ['Sing it louder, sing it true', 'Every road leads back to you', 'Hold on tight, the night is new', 'This is me and this is you'],
  bridge: ['If the world goes quiet now', 'We will find our way somehow'],
  outro: ['So we sing it, me and you', 'Just one more time, me and you'],
};

interface MockTake {
  title: (base: string) => string;
  verse1: (topic: string) => string[];
  chorus: string[];
  verse2: string[];
}

/** Five differently angled mock songs (memory, letter, promise, right now, playful). */
const MOCK_TAKES: MockTake[] = [
  {
    title: (b) => b,
    verse1: (t) => [`I keep on thinking of ${t}`, 'Every little moment plays again', 'Rain against the window of that train', 'Your laugh still echoing my name'],
    chorus: ['Take me back to where it started', 'Back before the summer parted', 'Every road was ours to roam', 'Every street would lead us home'],
    verse2: ['Polaroids inside a drawer', 'Sand still hiding on the floor', 'Little things I can’t forget', 'Songs we never finished yet'],
  },
  {
    title: () => 'Dear You',
    verse1: (t) => [`I'm writing this about ${t}`, 'Ink is running, hands are slow', 'There are things you need to know', 'Things I never let you know'],
    chorus: ['Dear you, if you read this line', 'Know that you were always mine', 'Every word I couldn’t say', 'Folded in this note today'],
    verse2: ['Sealed it with a shaking hand', 'Hoping that you’ll understand', 'Read it slowly, read it twice', 'Every page a little light'],
  },
  {
    title: () => 'When We Get There',
    verse1: (t) => [`Someday soon, past ${t}`, 'We will build a little place', 'Morning sun across your face', 'Time will slow to our own pace'],
    chorus: ['When we get there, hold my hand', 'Footprints walking on the sand', 'I promise you, I promise true', 'Every sunrise starts with you'],
    verse2: ['Paint the walls in yellow light', 'Dance together late at night', 'Every year a brand new start', 'Keep a window in your heart'],
  },
  {
    title: () => 'Right Now',
    verse1: (t) => [`Here tonight with ${t}`, 'Lights are spinning all around', 'Feel the beat beneath the ground', 'Nothing else can make a sound'],
    chorus: ['Right now, right here', 'Every doubt just disappears', 'Hold this moment, don’t let go', 'Right now is all we need to know'],
    verse2: ['Clock is stopping on the wall', 'We don’t need to think at all', 'Breathing slow and breathing deep', 'This is one I’m going to keep'],
  },
  {
    title: () => 'Smile Anyway',
    verse1: (t) => [`So they told me about ${t}`, 'Said it wouldn’t last a day', 'Funny how we found a way', 'Laughing all the clouds away'],
    chorus: ['Smile anyway, smile anyway', 'Turn the grey to gold today', 'Spin around and sing it loud', 'Dancing right above the crowd'],
    verse2: ['Trip and fall and stand back tall', 'Write our names across the wall', 'Every no becomes a yes', 'Life is just a happy mess'],
  },
];

export class MockAi implements AiService {
  readonly mode = 'mock' as const;

  async writeSong(input: CreateSongInput): Promise<LyricsDraft> {
    const base = draftSong(input);
    return { title: base.title, key: null, lines: base.lines.map(({ section, text, part }) => ({ section, text, part })) };
  }

  async suggestLyrics(input: SuggestLyricsInput & { count: number }): Promise<SongLyrics[]> {
    const topic = (input.thoughts.trim().split(/[.,!?\n]/)[0].slice(0, 40) || 'this feeling').toLowerCase();
    const base = draftSong({ ...input, tempo: 'medium' }).title;
    const [m, f]: [Part, Part] = input.isDuet ? ['male', 'female'] : ['both', 'both'];
    // One template per angle: own title, own hook, own verses, so the takes read as different songs.
    return MOCK_TAKES.slice(0, input.count).map((t) => ({
      title: t.title(base),
      lines: [
        ...t.verse1(topic).map((text, i) => ({ section: 'verse' as const, part: i < 2 ? m : f, text })),
        ...t.chorus.map((text, i) => ({ section: 'chorus' as const, part: i < 2 ? ('both' as const) : i === 2 ? m : f, text })),
        ...t.verse2.map((text, i) => ({ section: 'verse' as const, part: i < 2 ? f : m, text })),
        ...t.chorus.map((text) => ({ section: 'chorus' as const, part: 'both' as const, text })),
      ],
    }));
  }

  async rewriteSection(song: Song, section: SectionKind): Promise<Omit<RawLine, 'section'>[]> {
    const block = firstBlock(song.lines, section);
    const bank = SECTION_BANK[section];
    const current = new Set(song.lines.map((l) => l.text));
    // Rotate through the bank, skipping lines already in the song, so repeated calls give new text.
    const fresh = bank.filter((t) => !current.has(t));
    const pool = fresh.length >= block.length ? fresh : bank;
    return block.map((l, i) => ({ part: l.part, text: pool[i % pool.length] }));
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

/** Comparison key: lowercase letters/digits only. */
function norm(t: string): string {
  return t.toLowerCase().replace(/[^\p{L}\p{N}]+/gu, '');
}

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

/** Lines of the first contiguous block of `section`. */
export function firstBlock(lines: LyricLine[], section: SectionKind): LyricLine[] {
  const start = lines.findIndex((l) => l.section === section);
  if (start < 0) return [];
  let end = start;
  while (end + 1 < lines.length && lines[end + 1].section === section) end++;
  return lines.slice(start, end + 1);
}
