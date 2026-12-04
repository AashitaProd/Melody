/** Zod request schemas. Shapes mirror the @songmate/shared types so clients can send them as-is. */
import { z } from 'zod';
import { GENRES, INSTRUMENTS, LANGUAGES, MOODS, RHYTHMS } from './shared.ts';
import type { CreateSongInput, PitchSample, SongLyrics, SuggestLyricsInput, VoiceProfile } from './shared.ts';
import { isPushEndpoint } from './notify.ts';

export const PartSchema = z.enum(['male', 'female', 'both']);
export const SingChoiceSchema = z.enum(['male', 'female', 'both', 'solo']);
export const SectionKindSchema = z.enum(['intro', 'verse', 'prechorus', 'chorus', 'bridge', 'outro']);
export const VoiceTypeSchema = z.enum(['bass', 'baritone', 'tenor', 'alto', 'mezzo', 'soprano']);

const midi = z.number().min(0).max(127);
const score100 = z.number().min(0).max(100);
const consentAudioUrl = z.string().url().max(2048).nullish();

export const LyricDraftLineSchema = z.object({
  section: SectionKindSchema,
  text: z.string().trim().min(1).max(200),
  part: PartSchema,
});

export const SongLyricsSchema = z.object({
  title: z.string().trim().min(1).max(120),
  lines: z.array(LyricDraftLineSchema).min(1).max(80),
}) satisfies z.ZodType<SongLyrics>;

export const CreateSongInputSchema = z.object({
  thoughts: z.string().trim().min(3, 'Tell us a little more (at least 3 characters).').max(2000),
  mood: z.enum(MOODS),
  genre: z.enum(GENRES),
  language: z.enum(LANGUAGES),
  isDuet: z.boolean(),
  tempo: z.enum(['slow', 'medium', 'fast']),
  rhythm: z.enum(RHYTHMS).default('auto'),
  light: z.boolean().default(false),
  lyrics: SongLyricsSchema.optional(),
  instruments: z.array(z.enum(INSTRUMENTS)).max(8).default([]),
  ownVoice: z.boolean().default(false),
}) satisfies z.ZodType<CreateSongInput>;

/** POST /api/songs/suggest. */
export const SuggestLyricsBodySchema = z.object({
  thoughts: z.string().trim().min(3, 'Tell us a little more (at least 3 characters).').max(2000),
  mood: z.enum(MOODS),
  genre: z.enum(GENRES),
  language: z.enum(LANGUAGES),
  isDuet: z.boolean(),
  count: z.number().int().min(2).max(5).default(4),
}) satisfies z.ZodType<SuggestLyricsInput>;

/** An idea's id, made by the client. Lower case, as Postgres returns it. */
export const IdeaIdSchema = z.uuid().transform((id) => id.toLowerCase());

/** A time in the one format the server sends back (UTC, milliseconds), so times compare as text. */
const instant = z.iso.datetime({ offset: true }).transform((t) => new Date(t).toISOString());

/** PUT /api/ideas/:id */
export const SaveIdeaBodySchema = z
  .object({
    form: z.record(z.string(), z.unknown()),
    songId: z.string().regex(/^[\w-]{1,100}$/).nullable(),
    createdAt: instant,
    updatedAt: instant,
    /** The `updatedAt` this client last synced; null when the server has never had the idea. */
    baseUpdatedAt: instant.nullable(),
  })
  // Each version needs its own time, or another device could not tell that the idea changed.
  .refine((b) => b.baseUpdatedAt === null || b.updatedAt > b.baseUpdatedAt, { path: ['updatedAt'], message: 'Must be later than baseUpdatedAt.' });

/** GET /api/catalog/search?q= */
export const CatalogSearchQuerySchema = z.object({ q: z.string().trim().min(2).max(120) });

/** POST /api/catalog/songs: a YouTube video id (11 characters). */
export const CatalogImportBodySchema = z.object({ videoId: z.string().regex(/^[A-Za-z0-9_-]{11}$/, 'Not a valid video id.') });

export const VoiceProfileSchema = z
  .object({
    userId: z.string().max(200),
    lowestMidi: midi,
    highestMidi: midi,
    comfortLowMidi: midi,
    comfortHighMidi: midi,
    voiceType: VoiceTypeSchema,
    stability: score100,
    accuracy: score100,
    consentVerified: z.boolean(),
    // Clients may echo a stored profile back; null (e.g. from a JSON encoder) means "none".
    consentAudioUrl: consentAudioUrl.transform((v) => v ?? undefined),
    updatedAt: z.string().max(64),
  })
  .refine((p) => p.lowestMidi <= p.highestMidi && p.comfortLowMidi <= p.comfortHighMidi, {
    message: 'low notes must not be above high notes',
  }) satisfies z.ZodType<VoiceProfile>;

export const DraftSongBodySchema = CreateSongInputSchema.extend({ voiceProfile: VoiceProfileSchema.optional() });

export const RegenerateSectionBodySchema = z.object({
  section: SectionKindSchema,
  instruction: z.string().trim().max(500).optional(),
});

/** POST /api/songs/:id/audio/variant: the key / speed to render the stems at. */
export const AudioVariantBodySchema = z.object({
  transpose: z.number().int().min(-12).max(12),
  tempo: z.number().min(0.5).max(2).default(1),
});

/** Editable fields of a song. Clients may send the whole Song back; unknown/locked fields are ignored. */
export const UpdateSongBodySchema = z.object({
  title: z.string().trim().min(1).max(120).optional(),
  key: z.string().trim().min(1).max(20).optional(),
  bpm: z.number().int().min(40).max(220).optional(),
  mood: z.enum(MOODS).optional(),
  genre: z.enum(GENRES).optional(),
  language: z.enum(LANGUAGES).optional(),
  isDuet: z.boolean().optional(),
  rhythm: z.enum(RHYTHMS).optional(),
  light: z.boolean().optional(),
  instruments: z.array(z.enum(INSTRUMENTS)).max(8).optional(),
  ownVoice: z.boolean().optional(),
  coverGradient: z.tuple([z.string().max(100), z.string().max(100)]).optional(),
  lines: z
    .array(z.object({ section: SectionKindSchema, text: z.string().trim().min(1).max(200), part: PartSchema }))
    .min(1)
    .max(80)
    .optional(),
});

export const PitchSampleSchema = z.object({
  tMs: z.number().min(0),
  hz: z.number().positive().nullable(),
}) satisfies z.ZodType<PitchSample>;

/** ~15 minutes at 100 samples/s. */
const MAX_SAMPLES = 90_000;

const MAX_DURATION_MS = 24 * 60 * 60 * 1000;

export const VoiceAnalyzeBodySchema = z.object({
  samples: z.array(PitchSampleSchema).min(1).max(MAX_SAMPLES),
});

export const CreateTakeBodySchema = z.object({
  songId: z.string().min(1).max(200),
  choice: SingChoiceSchema,
  transpose: z.number().int().min(-12).max(12).default(0),
  samples: z.array(PitchSampleSchema).max(MAX_SAMPLES),
  durationMs: z.number().int().min(0).max(MAX_DURATION_MS).optional(),
  voiceProfile: VoiceProfileSchema.optional(),
  audioUrl: z.string().url().max(2048).optional(),
});

const LineScoreSchema = z.object({
  lineId: z.string().max(200),
  accuracy: z.number(),
  timing: z.number(),
  avgCentsOff: z.number(),
  verdict: z.enum(['great', 'good', 'sharp', 'flat', 'late', 'missed']),
});

export const TakeSchema = z.object({
  id: z.string().max(200),
  songId: z.string().max(200),
  choice: SingChoiceSchema,
  createdAt: z.string().max(64),
  durationMs: z.number(),
  audioUrl: z.string().max(2048).optional(),
  score: z
    .object({
      overall: z.number(),
      pitch: z.number(),
      timing: z.number(),
      stability: z.number(),
      lines: z.array(LineScoreSchema).max(1000),
      trickySpots: z.array(z.string().max(200)).max(1000),
      tips: z.array(z.string().max(1000)).max(100),
    })
    .optional(),
});

export const CoachPlanBodySchema = z.object({
  profile: VoiceProfileSchema,
  recentTakes: z.array(TakeSchema).max(50).default([]),
});

// ---------- auth & profile ----------

export const SignupBodySchema = z.object({
  email: z.string().trim().toLowerCase().pipe(z.email('Enter a valid email address.')).pipe(z.string().max(254)),
  password: z.string().min(8, 'Use at least 8 characters.').max(200),
  displayName: z.string().trim().min(1).max(60).optional(),
});

export const LoginBodySchema = z.object({
  email: z.string().trim().toLowerCase().max(254),
  password: z.string().min(1).max(200),
});

/** PUT /api/profile/voice: a VoiceProfile; userId and updatedAt are set by the server. */
export const SaveVoiceProfileBodySchema = z
  .object({
    userId: z.string().optional(),
    updatedAt: z.string().optional(),
    lowestMidi: midi,
    highestMidi: midi,
    comfortLowMidi: midi,
    comfortHighMidi: midi,
    voiceType: VoiceTypeSchema,
    stability: score100,
    accuracy: score100.default(0),
    consentVerified: z.boolean(),
    /** Omitted or null keeps the stored recording; the upload route is what normally sets it. */
    consentAudioUrl,
  })
  .refine((p) => p.lowestMidi <= p.highestMidi && p.comfortLowMidi <= p.comfortHighMidi, {
    message: 'low notes must not be above high notes',
  });

export const ExercisePatchBodySchema = z.object({ done: z.boolean() });

const pushEndpoint = z.string().max(2048).refine(isPushEndpoint, 'Not a push service this server sends to.');
const base64url = (max: number) => z.string().min(1).max(max).regex(/^[A-Za-z0-9_-]+={0,2}$/, 'Not base64url.');

/** POST /api/push/subscriptions: PushSubscription.toJSON() from the browser, as is. */
export const PushSubscriptionBodySchema = z.object({
  endpoint: pushEndpoint,
  keys: z.object({ p256dh: base64url(200), auth: base64url(100) }),
  expirationTime: z.number().nullish(),
});

/** DELETE /api/push/subscriptions. */
export const PushEndpointBodySchema = z.object({ endpoint: z.string().max(2048) });
