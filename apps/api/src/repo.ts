import { randomUUID } from 'node:crypto';
import { isDeepStrictEqual } from 'node:util';
import type { ArchivedFilter, Exercise, Generation, GenerationKind, Idea, Shayari, Song, Take, ToolRun, VoiceProfile } from './shared.ts';
import type { Job } from './jobs.ts';
import { effectiveCredits, OutOfCreditsError, songCost } from './billing.ts';

/** Requests without a bearer token act as this shared user (see db/migrations/0001_init.sql). */
export const GUEST_USER_ID = '00000000-0000-0000-0000-000000000000';

export interface User {
  id: string;
  email: string | null;
  displayName: string;
  plan: 'free' | 'pro';
  /** Stored balance; see `creditsDay`. Responses show billing.ts effectiveCredits() instead. */
  songCredits: number;
  /** UTC day (YYYY-MM-DD) the stored balance belongs to; older balances get the daily top-up. Internal: not sent to clients. */
  creditsDay: string;
  streakDays: number;
  isGuest: boolean;
}

/** Result of Repo.createDraftSong. */
export type DraftSongResult =
  | { status: 'created'; song: Song }
  /** The idempotency key was used before: nothing was saved or spent. `songId` is null if that song was deleted since. */
  | { status: 'replayed'; songId: string | null };

export interface UserWithSecret extends User {
  passwordHash: string | null;
}

/** A take plus the transpose it was sung at (not part of the shared Take type, but stored). */
export type StoredTake = Take & { transpose?: number };

/** Result of Repo.saveIdea. On a conflict nothing was saved; `current` is what is stored (null: deleted). */
export type SaveIdeaResult = { status: 'saved'; idea: Idea } | { status: 'conflict'; current: Idea | null };

/**
 * What saving `next` over `stored` does: `write` it, keep it (a `repeat` of a save that already
 * arrived), or refuse it because the idea changed since the client last synced it.
 */
export function checkIdeaSave(stored: Idea | null, next: Idea, base: string | null): 'write' | 'repeat' | 'conflict' {
  if (!stored) return base === null ? 'write' : 'conflict';
  if (stored.updatedAt === next.updatedAt && stored.songId === next.songId && isDeepStrictEqual(stored.form, next.form)) return 'repeat';
  return stored.updatedAt === base ? 'write' : 'conflict';
}

/** Whether a row with this archived flag belongs in a list asked for with `filter`. */
export function keepArchived(filter: ArchivedFilter, archived: boolean | undefined): boolean {
  return filter === 'include' || (filter === 'only') === Boolean(archived);
}

/** A shayari with the fields added later filled in (stored before they existed). */
export function withShayariDefaults(s: Shayari): Shayari {
  return { ...s, highlights: s.highlights ?? [], status: s.status ?? 'final', archived: s.archived ?? false };
}

/** Repo.listGenerations options. */
export interface GenerationQuery {
  kind?: GenerationKind;
  archived: ArchivedFilter;
  /** Only those made before this time (ISO). */
  before?: string;
  limit: number;
}

/** A tool run and who it belongs to. */
export type StoredToolRun = ToolRun & { userId: string };

export class EmailTakenError extends Error {
  constructor() {
    super('An account with this email already exists.');
  }
}

/**
 * Storage boundary. Every user-owned read and write is scoped by userId; the only unscoped
 * reads are `getSongById` (mock audio, job runner) and jobs, which carry their own userId.
 * Implementations: MemoryRepo (tests, no DATABASE_URL) and PgRepo (src/db/pg-repo.ts).
 */
export interface Repo {
  getUser(id: string): Promise<User | undefined>;
  getUserByEmail(email: string): Promise<UserWithSecret | undefined>;
  /** Throws EmailTakenError when the email is already registered (case-insensitive). */
  createUser(input: { email: string; passwordHash: string; displayName: string }): Promise<User>;
  /** A new guest of its own (one per device; GUEST_USER_ID is the old shared one). */
  createGuest(): Promise<User>;
  /**
   * Turns a device's guest into a full account, keeping everything it made. Undefined when `userId`
   * is not such a guest. Throws EmailTakenError like createUser.
   */
  upgradeGuest(userId: string, input: { email: string; passwordHash: string; displayName: string }): Promise<User | undefined>;
  /** Notes that the user made a request now (guests unseen for long get deleted). */
  touchUser(userId: string): Promise<void>;
  /** Device guests (never GUEST_USER_ID) last seen before `before`, oldest first. */
  staleGuests(before: Date, limit: number): Promise<string[]>;
  /** Deletes the user and, by cascade, all their rows. Stored audio is the caller's to remove (accounts.ts). */
  deleteUser(userId: string): Promise<void>;
  createSession(tokenHash: string, userId: string, expiresAt: Date): Promise<void>;
  /** The session's user id, if the session exists and has not expired. */
  userIdForSession(tokenHash: string): Promise<string | undefined>;
  deleteSession(tokenHash: string): Promise<void>;
  /** Changes the plan. No endpoint calls this yet: it is the hook for the payment webhook (PLAN.md week 4). */
  setPlan(userId: string, plan: User['plan']): Promise<User | undefined>;

  getVoiceProfile(userId: string): Promise<VoiceProfile | undefined>;
  /** Upserts the whole profile, consentAudioUrl included (absent = none): callers merge the stored one first. */
  saveVoiceProfile(userId: string, profile: VoiceProfile): Promise<VoiceProfile>;
  deleteVoiceProfile(userId: string): Promise<void>;

  /** Newest first. `archived` defaults to 'include' (every song). */
  listSongs(userId: string, archived?: ArchivedFilter): Promise<Song[]>;
  getSong(userId: string, id: string): Promise<Song | undefined>;
  /** Unscoped: for the job runner and mock audio URLs (which players fetch without a token). */
  getSongById(id: string): Promise<Song | undefined>;
  /** Creates or replaces the song. `archived` and `picture` are only set when it is created: use setSongArchived / setSongPicture. */
  saveSong(userId: string, song: Song): Promise<Song>;
  /** Undefined when the song doesn't exist for this user. */
  setSongArchived(userId: string, id: string, archived: boolean): Promise<Song | undefined>;
  /** Undefined when the song doesn't exist for this user. */
  setSongPicture(userId: string, id: string, picture: Record<string, unknown> | null): Promise<Song | undefined>;
  /** False when the song doesn't exist for this user. Its takes and jobs go with it. */
  deleteSong(userId: string, id: string): Promise<boolean>;
  /**
   * Saves a newly drafted song and pays for it in one atomic step: after the daily top-up for `day`,
   * the free plan spends one credit and Pro none; a credit_events row ties the charge to the song.
   * Throws OutOfCreditsError (nothing saved) when the balance is too low. When this user already used
   * `idempotencyKey`, nothing is saved or spent and the earlier song id comes back.
   */
  createDraftSong(userId: string, song: Song, opts: { day: string; idempotencyKey?: string }): Promise<DraftSongResult>;
  /** The song an earlier draft with this Idempotency-Key created (undefined: key unused; songId null: song deleted). */
  songForIdempotencyKey(userId: string, key: string): Promise<{ songId: string | null } | undefined>;

  listTakes(userId: string, filter?: { songId?: string; limit?: number }): Promise<StoredTake[]>;
  getTake(userId: string, id: string): Promise<StoredTake | undefined>;
  saveTake(userId: string, take: StoredTake): Promise<StoredTake>;

  /** Newest change first. */
  listIdeas(userId: string): Promise<Idea[]>;
  /** Saves an idea if it is unchanged since `base`, the updatedAt the client last synced (null: never). The first createdAt stays. */
  saveIdea(userId: string, idea: Idea, base: string | null): Promise<SaveIdeaResult>;
  deleteIdea(userId: string, id: string): Promise<void>;

  /** Newest change first. `archived` defaults to 'include' (every shayari). */
  listShayari(userId: string, archived?: ArchivedFilter): Promise<Shayari[]>;
  getShayari(userId: string, id: string): Promise<Shayari | undefined>;
  /** Creates or replaces it. The first createdAt stays; updatedAt is the time of this save. */
  saveShayari(userId: string, shayari: Shayari): Promise<Shayari>;
  deleteShayari(userId: string, id: string): Promise<void>;
  /** Changes only the archived flag (updatedAt stays). Undefined when it doesn't exist for this user. */
  setShayariArchived(userId: string, id: string, archived: boolean): Promise<Shayari | undefined>;

  addGeneration(userId: string, generation: Generation): Promise<void>;
  /** Newest first. */
  listGenerations(userId: string, query: GenerationQuery): Promise<Generation[]>;
  /** Undefined when it doesn't exist for this user. */
  setGenerationArchived(userId: string, id: string, archived: boolean): Promise<Generation | undefined>;
  /** Links a generation to the song made from it, if it has none yet. Unknown ids are ignored. */
  linkGenerationSong(userId: string, id: string, songId: string): Promise<void>;

  /** The plan for a day (YYYY-MM-DD), in order. */
  listExercises(userId: string, date: string): Promise<Exercise[]>;
  /** Replaces the day's plan. */
  replaceExercises(userId: string, date: string, exercises: Exercise[]): Promise<Exercise[]>;
  setExerciseDone(userId: string, id: string, done: boolean): Promise<Exercise | undefined>;

  getJob(id: string): Promise<Job | undefined>;
  saveJob(job: Job): Promise<Job>;
  /** The running/queued job for a song, if any. */
  activeJobForSong(songId: string): Promise<Job | undefined>;

  /** Newest first. */
  listToolRuns(userId: string, limit?: number): Promise<StoredToolRun[]>;
  getToolRun(userId: string, id: string): Promise<StoredToolRun | undefined>;
  createToolRun(run: StoredToolRun): Promise<void>;
  /** False when the run was deleted meanwhile; it is not made again. */
  updateToolRun(run: StoredToolRun): Promise<boolean>;
  deleteToolRun(userId: string, id: string): Promise<void>;
}

const clone = <T>(v: T): T => structuredClone(v);
const newestFirst = (a: { createdAt: string }, b: { createdAt: string }) => b.createdAt.localeCompare(a.createdAt);

/** In-memory Repo for tests and for running without Postgres. Resets on restart. */
export class MemoryRepo implements Repo {
  private users = new Map<string, UserWithSecret>();
  private seen = new Map<string, Date>();
  private sessions = new Map<string, { userId: string; expiresAt: Date }>();
  private voice = new Map<string, VoiceProfile>();
  private songs = new Map<string, { userId: string; song: Song }>();
  private takes = new Map<string, { userId: string; take: StoredTake }>();
  private ideas = new Map<string, Map<string, Idea>>();
  private shayari = new Map<string, Map<string, Shayari>>();
  private generations = new Map<string, Map<string, Generation>>();
  private exercises = new Map<string, { userId: string; date: string; ex: Exercise }[]>();
  private jobs = new Map<string, Job>();
  private toolRuns = new Map<string, StoredToolRun>();
  private creditEvents: { userId: string; songId: string | null; delta: number; idempotencyKey?: string; createdAt: string }[] = [];

  constructor(seed: { songs?: Song[]; takes?: Take[] } = {}, private now: () => Date = () => new Date()) {
    this.users.set(GUEST_USER_ID, {
      id: GUEST_USER_ID,
      email: null,
      passwordHash: null,
      displayName: 'Guest',
      plan: 'free',
      songCredits: 3,
      creditsDay: this.now().toISOString().slice(0, 10),
      streakDays: 0,
      isGuest: true,
    });
    for (const s of seed.songs ?? []) this.songs.set(s.id, { userId: GUEST_USER_ID, song: clone(s) });
    for (const t of seed.takes ?? []) this.takes.set(t.id, { userId: GUEST_USER_ID, take: clone(t) });
  }

  private publicUser(u: UserWithSecret): User {
    const { passwordHash: _, ...rest } = u;
    return clone(rest);
  }

  async getUser(id: string) {
    const u = this.users.get(id);
    return u && this.publicUser(u);
  }
  async getUserByEmail(email: string) {
    const e = email.toLowerCase();
    const u = [...this.users.values()].find((u) => u.email?.toLowerCase() === e);
    return u && clone(u);
  }
  async createUser(input: { email: string; passwordHash: string; displayName: string }) {
    if (await this.getUserByEmail(input.email)) throw new EmailTakenError();
    const u: UserWithSecret = {
      id: randomUUID(),
      plan: 'free',
      songCredits: 3,
      creditsDay: this.now().toISOString().slice(0, 10),
      streakDays: 0,
      isGuest: false,
      ...input,
    };
    this.users.set(u.id, u);
    return this.publicUser(u);
  }
  async createGuest() {
    const u: UserWithSecret = {
      id: randomUUID(),
      email: null,
      passwordHash: null,
      displayName: 'Guest',
      plan: 'free',
      songCredits: 3,
      creditsDay: this.now().toISOString().slice(0, 10),
      streakDays: 0,
      isGuest: true,
    };
    this.users.set(u.id, u);
    this.seen.set(u.id, this.now());
    return this.publicUser(u);
  }
  async upgradeGuest(userId: string, input: { email: string; passwordHash: string; displayName: string }) {
    const u = this.users.get(userId);
    if (!u?.isGuest || userId === GUEST_USER_ID) return undefined;
    if (await this.getUserByEmail(input.email)) throw new EmailTakenError();
    Object.assign(u, input, { isGuest: false });
    return this.publicUser(u);
  }
  async touchUser(userId: string) {
    if (this.users.has(userId)) this.seen.set(userId, this.now());
  }
  async staleGuests(before: Date, limit: number) {
    return [...this.users.values()]
      .filter((u) => u.isGuest && u.id !== GUEST_USER_ID && (this.seen.get(u.id) ?? new Date(0)) < before)
      .sort((a, b) => +(this.seen.get(a.id) ?? 0) - +(this.seen.get(b.id) ?? 0))
      .slice(0, limit)
      .map((u) => u.id);
  }
  async deleteUser(userId: string) {
    this.users.delete(userId);
    this.seen.delete(userId);
    this.voice.delete(userId);
    this.ideas.delete(userId);
    this.shayari.delete(userId);
    this.generations.delete(userId);
    this.exercises.delete(userId);
    for (const m of [this.sessions, this.songs, this.takes, this.toolRuns, this.jobs] as Map<string, { userId: string }>[])
      for (const [k, v] of m) if (v.userId === userId) m.delete(k);
    this.creditEvents = this.creditEvents.filter((e) => e.userId !== userId);
  }
  async createSession(tokenHash: string, userId: string, expiresAt: Date) {
    this.sessions.set(tokenHash, { userId, expiresAt });
  }
  async userIdForSession(tokenHash: string) {
    const s = this.sessions.get(tokenHash);
    return s && s.expiresAt > new Date() ? s.userId : undefined;
  }
  async deleteSession(tokenHash: string) {
    this.sessions.delete(tokenHash);
  }
  async setPlan(userId: string, plan: User['plan']) {
    const u = this.users.get(userId);
    if (!u) return undefined;
    u.plan = plan;
    return this.publicUser(u);
  }

  async getVoiceProfile(userId: string) {
    const p = this.voice.get(userId);
    return p && clone(p);
  }
  async saveVoiceProfile(userId: string, profile: VoiceProfile) {
    // Like PgRepo: the profile is stored as given, so a missing consentAudioUrl clears it.
    const { consentAudioUrl, ...rest } = profile;
    const stored: VoiceProfile = { ...rest, ...(consentAudioUrl ? { consentAudioUrl } : {}), userId };
    this.voice.set(userId, clone(stored));
    return clone(stored);
  }
  async deleteVoiceProfile(userId: string) {
    this.voice.delete(userId);
  }

  async listSongs(userId: string, archived: ArchivedFilter = 'include') {
    return [...this.songs.values()]
      .filter((r) => r.userId === userId && keepArchived(archived, r.song.archived))
      .map((r) => clone(r.song))
      .sort(newestFirst);
  }
  async getSong(userId: string, id: string) {
    const r = this.songs.get(id);
    return r && r.userId === userId ? clone(r.song) : undefined;
  }
  async getSongById(id: string) {
    const r = this.songs.get(id);
    return r && clone(r.song);
  }
  async saveSong(userId: string, song: Song) {
    // Like PgRepo: an existing song keeps its archived flag and picture.
    const stored = this.songs.get(song.id);
    const kept = stored?.userId === userId ? stored.song : undefined;
    const saved: Song = { ...song, archived: kept ? kept.archived : (song.archived ?? false), picture: kept ? kept.picture : (song.picture ?? null) };
    this.songs.set(song.id, { userId, song: clone(saved) });
    return clone(saved);
  }
  async setSongArchived(userId: string, id: string, archived: boolean) {
    const r = this.songs.get(id);
    if (!r || r.userId !== userId) return undefined;
    r.song.archived = archived;
    return clone(r.song);
  }
  async setSongPicture(userId: string, id: string, picture: Record<string, unknown> | null) {
    const r = this.songs.get(id);
    if (!r || r.userId !== userId) return undefined;
    r.song.picture = clone(picture);
    return clone(r.song);
  }
  async deleteSong(userId: string, id: string) {
    const r = this.songs.get(id);
    if (!r || r.userId !== userId) return false;
    this.songs.delete(id);
    for (const [k, t] of this.takes) if (t.take.songId === id) this.takes.delete(k);
    for (const [k, j] of this.jobs) if (j.songId === id) this.jobs.delete(k);
    for (const e of this.creditEvents) if (e.songId === id) e.songId = null;
    for (const r of this.toolRuns.values()) if (r.songId === id) delete r.songId;
    return true;
  }
  // No awaits inside: the check, spend and save happen in one turn of the event loop (atomic).
  async createDraftSong(userId: string, song: Song, opts: { day: string; idempotencyKey?: string }): Promise<DraftSongResult> {
    if (opts.idempotencyKey) {
      const prev = this.creditEvents.find((e) => e.userId === userId && e.idempotencyKey === opts.idempotencyKey);
      if (prev) return { status: 'replayed', songId: prev.songId };
    }
    const u = this.users.get(userId);
    if (!u) throw new Error(`User ${userId} not found.`);
    const balance = effectiveCredits(u, opts.day);
    const cost = songCost(u.plan);
    if (balance < cost) throw new OutOfCreditsError();
    u.songCredits = balance - cost;
    if (opts.day > u.creditsDay) u.creditsDay = opts.day;
    this.songs.set(song.id, { userId, song: clone({ ...song, archived: song.archived ?? false, picture: song.picture ?? null }) });
    this.creditEvents.push({ userId, songId: song.id, delta: -cost, idempotencyKey: opts.idempotencyKey, createdAt: new Date().toISOString() });
    return { status: 'created', song: clone(this.songs.get(song.id)!.song) };
  }
  async songForIdempotencyKey(userId: string, key: string) {
    const e = this.creditEvents.find((e) => e.userId === userId && e.idempotencyKey === key);
    return e && { songId: e.songId };
  }

  async listTakes(userId: string, filter: { songId?: string; limit?: number } = {}) {
    const all = [...this.takes.values()]
      .filter((r) => r.userId === userId && (!filter.songId || r.take.songId === filter.songId))
      .map((r) => clone(r.take))
      .sort(newestFirst);
    return filter.limit ? all.slice(0, filter.limit) : all;
  }
  async getTake(userId: string, id: string) {
    const r = this.takes.get(id);
    return r && r.userId === userId ? clone(r.take) : undefined;
  }
  async saveTake(userId: string, take: StoredTake) {
    this.takes.set(take.id, { userId, take: clone(take) });
    return clone(take);
  }

  async listIdeas(userId: string) {
    return [...(this.ideas.get(userId)?.values() ?? [])].map(clone).sort((a, b) => b.updatedAt.localeCompare(a.updatedAt));
  }
  async saveIdea(userId: string, idea: Idea, base: string | null): Promise<SaveIdeaResult> {
    const mine = this.ideas.get(userId) ?? new Map<string, Idea>();
    const stored = mine.get(idea.id) ?? null;
    const check = checkIdeaSave(stored, idea, base);
    if (check === 'conflict') return { status: 'conflict', current: clone(stored) };
    if (check === 'write') this.ideas.set(userId, mine.set(idea.id, clone({ ...idea, createdAt: stored?.createdAt ?? idea.createdAt })));
    return { status: 'saved', idea: clone(mine.get(idea.id)!) };
  }
  async deleteIdea(userId: string, id: string) {
    this.ideas.get(userId)?.delete(id);
  }

  async listShayari(userId: string, archived: ArchivedFilter = 'include') {
    return [...(this.shayari.get(userId)?.values() ?? [])]
      .map(withShayariDefaults)
      .filter((s) => keepArchived(archived, s.archived))
      .map(clone)
      .sort((a, b) => b.updatedAt.localeCompare(a.updatedAt));
  }
  async getShayari(userId: string, id: string) {
    const s = this.shayari.get(userId)?.get(id);
    return s && clone(withShayariDefaults(s));
  }
  async saveShayari(userId: string, shayari: Shayari) {
    const mine = this.shayari.get(userId) ?? new Map<string, Shayari>();
    const stored = mine.get(shayari.id);
    const saved = clone(withShayariDefaults({ ...shayari, createdAt: stored?.createdAt ?? shayari.createdAt }));
    this.shayari.set(userId, mine.set(shayari.id, saved));
    return clone(saved);
  }
  async deleteShayari(userId: string, id: string) {
    this.shayari.get(userId)?.delete(id);
  }
  async setShayariArchived(userId: string, id: string, archived: boolean) {
    const s = this.shayari.get(userId)?.get(id);
    if (!s) return undefined;
    s.archived = archived;
    return clone(withShayariDefaults(s));
  }

  async addGeneration(userId: string, generation: Generation) {
    const mine = this.generations.get(userId) ?? new Map<string, Generation>();
    this.generations.set(userId, mine.set(generation.id, clone(generation)));
  }
  async listGenerations(userId: string, q: GenerationQuery) {
    return [...(this.generations.get(userId)?.values() ?? [])]
      .filter((g) => (!q.kind || g.kind === q.kind) && keepArchived(q.archived, g.archived) && (!q.before || g.createdAt < q.before))
      .sort(newestFirst)
      .slice(0, q.limit)
      .map(clone);
  }
  async setGenerationArchived(userId: string, id: string, archived: boolean) {
    const g = this.generations.get(userId)?.get(id);
    if (!g) return undefined;
    g.archived = archived;
    return clone(g);
  }
  async linkGenerationSong(userId: string, id: string, songId: string) {
    const g = this.generations.get(userId)?.get(id);
    if (g && g.songId === null) g.songId = songId;
  }

  async listExercises(userId: string, date: string) {
    return (this.exercises.get(`${userId}:${date}`) ?? []).map((r) => clone(r.ex));
  }
  async replaceExercises(userId: string, date: string, exercises: Exercise[]) {
    this.exercises.set(
      `${userId}:${date}`,
      exercises.map((ex) => ({ userId, date, ex: clone({ ...ex, done: ex.done ?? false }) })),
    );
    return this.listExercises(userId, date);
  }
  async setExerciseDone(userId: string, id: string, done: boolean) {
    for (const rows of this.exercises.values()) {
      const r = rows.find((r) => r.userId === userId && r.ex.id === id);
      if (r) {
        r.ex.done = done;
        return clone(r.ex);
      }
    }
    return undefined;
  }

  async getJob(id: string) {
    const j = this.jobs.get(id);
    return j && clone(j);
  }
  async saveJob(job: Job) {
    this.jobs.set(job.id, clone(job));
    return clone(job);
  }
  async activeJobForSong(songId: string) {
    const j = [...this.jobs.values()].find((j) => j.songId === songId && (j.status === 'queued' || j.status === 'running'));
    return j && clone(j);
  }

  async listToolRuns(userId: string, limit = 100) {
    return [...this.toolRuns.values()].filter((r) => r.userId === userId).map(clone).sort(newestFirst).slice(0, limit);
  }
  async getToolRun(userId: string, id: string) {
    const r = this.toolRuns.get(id);
    return r && r.userId === userId ? clone(r) : undefined;
  }
  async createToolRun(run: StoredToolRun) {
    this.toolRuns.set(run.id, clone(run));
  }
  async updateToolRun(run: StoredToolRun) {
    if (!this.toolRuns.has(run.id)) return false;
    this.toolRuns.set(run.id, clone(run));
    return true;
  }
  async deleteToolRun(userId: string, id: string) {
    if (this.toolRuns.get(id)?.userId === userId) this.toolRuns.delete(id);
  }
}
