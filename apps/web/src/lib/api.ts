/**
 * Typed client for the SongMate API (apps/api). One place for the base URL, the bearer
 * token, JSON handling and the `{ error: { code, message, details? } }` error shape.
 *
 * Every call runs in the browser: the token lives in localStorage, and with no token the
 * server falls back to its shared guest user, so the app works without signing in.
 */
import type {
  CatalogHit,
  CatalogImportResult,
  CreateSongInput,
  Exercise,
  Genre,
  Idea,
  Mood,
  PitchSample,
  ProgressPoint,
  SectionKind,
  SingChoice,
  Song,
  SongLyrics,
  SuggestLyricsInput,
  SuggestLyricsResult,
  Take,
  VoiceProfile,
  VoiceType,
} from "@songmate/shared";

export const API_URL = (process.env.NEXT_PUBLIC_API_URL || "http://localhost:8787").replace(/\/+$/, "");

// ---------- errors ----------

export interface ApiErrorDetail {
  path: string;
  message: string;
}

export class ApiError extends Error {
  constructor(
    /** HTTP status, or 0 when the server couldn't be reached. */
    readonly status: number,
    readonly code: string,
    message: string,
    readonly details?: ApiErrorDetail[],
    /** Seconds from the Retry-After header (503 ai_busy). */
    readonly retryAfterSec?: number,
  ) {
    super(message);
    this.name = "ApiError";
  }

  /** True when no response came back (server down, offline, CORS). */
  get unreachable() {
    return this.status === 0;
  }
}

export const UNREACHABLE_MESSAGE = "Can't reach the SongMate server. Check your connection and try again.";

/** A user-facing sentence for any error thrown by the client (or anything else). */
export function errorMessage(err: unknown): string {
  if (err instanceof ApiError) {
    if (err.unreachable) return UNREACHABLE_MESSAGE;
    // ai_refused messages are written for users: show them exactly as sent.
    if (err.code === "ai_refused") return err.message;
    const first = err.details?.[0]?.message;
    const base = err.code === "validation_error" && first ? first : err.message;
    if (err.retryAfterSec) return `${base} Try again in about ${err.retryAfterSec} s.`;
    return base;
  }
  if (err instanceof Error && err.message) return err.message;
  return "Something went wrong. Please try again.";
}

export const isApiError = (err: unknown, code?: string): err is ApiError =>
  err instanceof ApiError && (code == null || err.code === code);

/** 402 from POST /api/songs/draft: a free user has no song credits left today. */
export const isOutOfCredits = (err: unknown): err is ApiError => isApiError(err, "out_of_credits");

/** A fresh key for the Idempotency-Key header. */
export function newIdempotencyKey(): string {
  if (typeof crypto !== "undefined" && typeof crypto.randomUUID === "function") return crypto.randomUUID();
  return `${Date.now().toString(36)}-${Math.random().toString(36).slice(2)}-${Math.random().toString(36).slice(2)}`;
}

// ---------- token ----------

const TOKEN_KEY = "songmate:token";
const tokenListeners = new Set<() => void>();
let tokenCache: string | null | undefined;

export function getToken(): string | null {
  if (typeof window === "undefined") return null;
  if (tokenCache === undefined) {
    try {
      tokenCache = window.localStorage.getItem(TOKEN_KEY);
    } catch {
      tokenCache = null;
    }
  }
  return tokenCache;
}

export function setToken(token: string | null) {
  tokenCache = token;
  try {
    if (token) window.localStorage.setItem(TOKEN_KEY, token);
    else window.localStorage.removeItem(TOKEN_KEY);
  } catch {
    // Private mode / blocked storage: keep the token in memory for this tab.
  }
  for (const l of tokenListeners) l();
}

export function subscribeToken(listener: () => void) {
  tokenListeners.add(listener);
  const onStorage = (e: StorageEvent) => {
    if (e.key !== TOKEN_KEY) return;
    tokenCache = e.newValue;
    listener();
  };
  window.addEventListener("storage", onStorage);
  return () => {
    tokenListeners.delete(listener);
    window.removeEventListener("storage", onStorage);
  };
}

/** Called when a request with a token gets 401 (expired / revoked session). Set by the session module. */
let onUnauthorized: (() => void) | null = null;
export function setUnauthorizedHandler(fn: (() => void) | null) {
  onUnauthorized = fn;
}

// ---------- request ----------

type Method = "GET" | "POST" | "PUT" | "PATCH" | "DELETE";

const FALLBACK_MESSAGE: Record<number, string> = {
  400: "Some of that didn't look right. Please check and try again.",
  401: "Please sign in again.",
  402: "You're out of song credits.",
  403: "You don't have access to that.",
  404: "We couldn't find that.",
  409: "That changed in the meantime. Refresh and try again.",
  413: "That's too much data to send at once.",
  429: "Too many requests. Wait a moment and try again.",
  500: "The server hit a problem. Please try again.",
  502: "The server hit a problem. Please try again.",
  503: "The server is busy right now. Please try again shortly.",
};

async function request<T>(
  method: Method,
  path: string,
  body?: unknown,
  opts: { signal?: AbortSignal; auth?: boolean; headers?: Record<string, string> } = {},
): Promise<T> {
  const token = opts.auth === false ? null : getToken();
  const headers: Record<string, string> = { Accept: "application/json", ...opts.headers };
  // A Blob (take audio) goes up as the raw body with its own type; everything else is JSON.
  const raw = typeof Blob !== "undefined" && body instanceof Blob;
  if (body !== undefined) headers["Content-Type"] = raw ? body.type || "application/octet-stream" : "application/json";
  if (token) headers.Authorization = `Bearer ${token}`;

  let res: Response;
  try {
    res = await fetch(`${API_URL}${path}`, {
      method,
      headers,
      body: body === undefined ? undefined : raw ? body : JSON.stringify(body),
      signal: opts.signal,
      cache: "no-store",
    });
  } catch (err) {
    if (err instanceof DOMException && err.name === "AbortError") throw err;
    throw new ApiError(0, "network_error", UNREACHABLE_MESSAGE);
  }

  if (res.status === 204) return undefined as T;

  let data: unknown = null;
  const text = await res.text().catch(() => "");
  if (text) {
    try {
      data = JSON.parse(text);
    } catch {
      data = null;
    }
  }

  if (!res.ok) {
    const e = (data as { error?: { code?: unknown; message?: unknown; details?: unknown } } | null)?.error;
    const code = typeof e?.code === "string" ? e.code : `http_${res.status}`;
    const message = typeof e?.message === "string" && e.message ? e.message : (FALLBACK_MESSAGE[res.status] ?? "Something went wrong. Please try again.");
    const details = Array.isArray(e?.details) ? (e.details as ApiErrorDetail[]) : undefined;
    const ra = res.headers.get("Retry-After");
    const retryAfterSec = ra && /^\d+$/.test(ra.trim()) ? Number(ra) : undefined;
    if (res.status === 401 && token && onUnauthorized) onUnauthorized();
    throw new ApiError(res.status, code, message, details, retryAfterSec);
  }
  return data as T;
}

// ---------- types not in @songmate/shared ----------

export interface ApiUser {
  id: string;
  email: string | null;
  displayName: string;
  plan: "free" | "pro";
  songCredits: number;
  streakDays: number;
  isGuest: boolean;
}

/** Plan and credits: `billing` on GET /api/me, GET /api/billing, and `details` of a 402 `out_of_credits`. */
export interface BillingInfo {
  plan: "free" | "pro";
  /**
   * False while everything is free (the server's BILLING_ENABLED is off): hide credit counts, plan
   * badges and upgrade prompts. Missing on servers that predate the flag: treat as false.
   */
  enabled?: boolean;
  /** Credits left now (after today's free top-up). Pro doesn't spend them. */
  songCredits: number;
  /** Pro: new songs cost no credits. */
  unlimited: boolean;
  /** Credits one new song costs on this plan (0 on Pro). */
  songCost: number;
  /** Whether creating a song (POST /api/songs/draft) is allowed right now. */
  canCreateSong: boolean;
  /** Free credits are topped up to this many every day. */
  dailyFreeCredits: number;
  /** Next top-up, ISO (00:00 UTC). */
  creditsResetAt: string;
}

export interface MeResponse {
  user: ApiUser;
  voiceProfile: VoiceProfile | null;
  /** Missing only on servers older than billing. */
  billing?: BillingInfo;
}

export interface AuthResponse {
  token: string;
  user: ApiUser;
}

export type JobStatus = "queued" | "running" | "done" | "failed";
export type JobStep = "downloading" | "composing" | "recording_voices" | "splitting_parts" | "done";

export interface JobView {
  id: string;
  songId: string;
  status: JobStatus;
  progress: number;
  step: JobStep;
  error?: string;
  song?: Song;
}

export interface AudioVariant {
  transpose: number;
  tempo: number;
  audio: Pick<NonNullable<Song["audio"]>, "instrumental" | "maleVocal" | "femaleVocal">;
}

export interface GenerateResponse {
  jobId: string;
  status: JobStatus;
  existing: boolean;
}

export interface VoiceAnalysis {
  lowestMidi: number;
  highestMidi: number;
  comfortLowMidi: number;
  comfortHighMidi: number;
  voiceType: VoiceType;
  stability: number;
  rangeSemitones: number;
  notes: { lowest: string; highest: string; comfortLow: string; comfortHigh: string };
  heldNotes: number;
  voicedMs: number;
  profile: VoiceProfile;
}

export interface CreateTakeInput {
  songId: string;
  choice: SingChoice;
  transpose: number;
  /** Song timeline: ms from song start, before tempo changes. */
  samples: PitchSample[];
  durationMs?: number;
  voiceProfile?: VoiceProfile;
  audioUrl?: string;
}

/** Style → mood → the URL of a short sung sample. Styles and moods without one are left out. */
export type StyleSamples = Partial<Record<Genre, Partial<Record<Mood, string>>>>;

export type SongUpdate = Partial<Pick<Song, "title" | "key" | "bpm" | "mood" | "genre" | "language" | "isDuet" | "coverGradient">> & {
  lines?: { section: SectionKind; text: string; part: Song["lines"][number]["part"] }[];
};

/** PUT /api/ideas/:id. `baseUpdatedAt`: the version last synced, null when the server never had the idea. */
export type SaveIdeaInput = Omit<Idea, "id"> & { baseUpdatedAt: string | null };

export type VoiceProfileInput = Omit<VoiceProfile, "userId" | "updatedAt"> & Partial<Pick<VoiceProfile, "userId" | "updatedAt">>;

const enc = encodeURIComponent;

// ---------- endpoints ----------

export const api = {
  // auth
  signup: (input: { email: string; password: string; displayName?: string }) => request<AuthResponse>("POST", "/api/auth/signup", input, { auth: false }),
  login: (input: { email: string; password: string }) => request<AuthResponse>("POST", "/api/auth/login", input, { auth: false }),
  logout: () => request<void>("POST", "/api/auth/logout"),
  me: () => request<MeResponse>("GET", "/api/me"),
  billing: () => request<BillingInfo>("GET", "/api/billing"),

  // catalog (existing songs for karaoke; 503 `catalog_unavailable` when the server has it off)
  searchCatalog: (q: string, signal?: AbortSignal) => request<CatalogHit[]>("GET", `/api/catalog/search?q=${enc(q)}`, undefined, { signal }),
  /** Starts (or returns) the import. Poll `getJob(jobId)`; the song is `generating` until done. */
  importCatalogSong: (videoId: string) => request<CatalogImportResult>("POST", "/api/catalog/songs", { videoId }),

  // songs
  /** 2–5 lyric suggestions for a thought (free: only creating the song costs a credit). */
  suggestLyrics: (input: SuggestLyricsInput, signal?: AbortSignal): Promise<SongLyrics[]> =>
    request<SuggestLyricsResult>("POST", "/api/songs/suggest", input, { signal }).then((r) => r.suggestions),
  /** Speech (raw audio body) to text, in the language that was spoken. Nothing is stored. */
  transcribe: (audio: Blob, signal?: AbortSignal): Promise<string> =>
    request<{ text: string }>("POST", "/api/transcribe", audio, { signal }).then((r) => r.text),
  /** Samples to listen to while choosing a style. The server sends paths on itself. */
  styleSamples: () =>
    request<{ samples: StyleSamples }>("GET", "/api/style-samples").then((r) => {
      const out: StyleSamples = {};
      for (const [genre, moods] of Object.entries(r.samples) as [Genre, Partial<Record<Mood, string>>][])
        out[genre] = Object.fromEntries(Object.entries(moods).map(([mood, path]) => [mood, new URL(path, `${API_URL}/`).href]));
      return out;
    }),
  listSongs: () => request<Song[]>("GET", "/api/songs"),
  getSong: (id: string) => request<Song>("GET", `/api/songs/${enc(id)}`),
  /**
   * Creates a song (spends 1 credit on the free plan; 402 `out_of_credits` when none are left).
   * Sent with an Idempotency-Key so a retry can't create or pay for a second song: pass the same key
   * when the user retries the same request. A dropped connection is retried once here with the same key.
   */
  draftSong: async (input: CreateSongInput & { voiceProfile?: VoiceProfile }, opts: { idempotencyKey?: string; signal?: AbortSignal } = {}) => {
    const key = opts.idempotencyKey ?? newIdempotencyKey();
    const send = () => request<Song>("POST", "/api/songs/draft", input, { signal: opts.signal, headers: { "Idempotency-Key": key } });
    try {
      return await send();
    } catch (err) {
      if (err instanceof ApiError && err.unreachable && !opts.signal?.aborted) return send();
      throw err;
    }
  },
  updateSong: (id: string, patch: SongUpdate) => request<Song>("PUT", `/api/songs/${enc(id)}`, patch),
  deleteSong: (id: string) => request<void>("DELETE", `/api/songs/${enc(id)}`),
  regenerateSection: (id: string, section: SectionKind, instruction?: string) =>
    request<Song>("POST", `/api/songs/${enc(id)}/regenerate-section`, instruction ? { section, instruction } : { section }),
  generate: (id: string) => request<GenerateResponse>("POST", `/api/songs/${enc(id)}/generate`),
  /** The generated stems at another key / speed (rendered on first request, which can take ~20 s). */
  audioVariant: (id: string, transpose: number, tempo: number, signal?: AbortSignal) =>
    request<AudioVariant>("POST", `/api/songs/${enc(id)}/audio/variant`, { transpose, tempo }, { signal }),
  getJob: (jobId: string, signal?: AbortSignal) => request<JobView>("GET", `/api/jobs/${enc(jobId)}`, undefined, { signal }),

  // ideas (signed-in users only: 403 `sign_in_required`)
  listIdeas: () => request<Idea[]>("GET", "/api/ideas"),
  /** 409 `idea_changed` when the server has another version than `baseUpdatedAt`. */
  saveIdea: (id: string, input: SaveIdeaInput) => request<Idea>("PUT", `/api/ideas/${enc(id)}`, input),
  deleteIdea: (id: string) => request<void>("DELETE", `/api/ideas/${enc(id)}`),

  // voice
  analyzeVoice: (samples: PitchSample[]) => request<VoiceAnalysis>("POST", "/api/voice/analyze", { samples }),
  saveVoiceProfile: (profile: VoiceProfileInput) => request<VoiceProfile>("PUT", "/api/profile/voice", profile),
  /**
   * The voice test's recording (raw audio body), used as the reference for "in my voice" songs. Save the
   * profile first (409 `no_voice_profile`). Returns the profile with its new `consentAudioUrl`.
   */
  uploadConsentAudio: (audio: Blob) => request<VoiceProfile>("PUT", "/api/profile/voice/consent-audio", audio),
  deleteVoiceProfile: () => request<void>("DELETE", "/api/profile/voice"),

  // takes
  createTake: (input: CreateTakeInput) => request<Take>("POST", "/api/takes", input),
  listTakes: (songId?: string) => request<Take[]>("GET", songId ? `/api/takes?songId=${enc(songId)}` : "/api/takes"),
  getTake: (id: string) => request<Take>("GET", `/api/takes/${enc(id)}`),
  /** Raw audio body (e.g. a MediaRecorder blob, audio/webm). Returns the take with its new `audioUrl`. */
  uploadTakeAudio: (id: string, audio: Blob) => request<Take>("PUT", `/api/takes/${enc(id)}/audio`, audio),

  // coach + progress
  getPlan: (refresh = false) => request<Exercise[]>("GET", refresh ? "/api/coach/plan?refresh=1" : "/api/coach/plan"),
  setExerciseDone: (id: string, done: boolean) => request<Exercise>("PATCH", `/api/exercises/${enc(id)}`, { done }),
  progress: (days = 14) => request<ProgressPoint[]>("GET", `/api/progress?days=${days}`),
};
