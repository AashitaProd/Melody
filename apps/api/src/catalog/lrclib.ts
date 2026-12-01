/**
 * Synced lyrics from LRCLIB (https://lrclib.net, free and open, no key). Requests carry only a
 * generic User-Agent and the song's title, artist and length: no user data.
 */

type Fetch = typeof fetch;

/** One timed lyric line. Empty `text` marks where the previous line stops (a gap in the LRC). */
export interface LrcEntry {
  startMs: number;
  text: string;
}

export interface ParsedLrc {
  /** Sorted by time; includes empty gap markers. */
  entries: LrcEntry[];
  /** Lines that looked timed but whose timestamp could not be read (some LRCLIB uploads write "[00:1555]"). */
  malformed: number;
}

const TAG_RE = /^\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]/;
/** Lines that are only music cues ("♪", "(Music)", "[Instrumental]"). */
const CUE_RE = /^[\s♪♫♬*~.()-]*$|^\(?\s*(music|instrumental|interlude|humming|chorus|intro|outro)\s*\)?$/i;

export const MAX_LINE_CHARS = 200;

/** Collapses spaces, drops word-level <mm:ss.xx> tags and trims to 200 characters at a word break. */
export function cleanLyricText(text: string): string {
  let t = text
    .replace(/<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
  if (CUE_RE.test(t)) return '';
  if (t.length > MAX_LINE_CHARS) {
    const cut = t.slice(0, MAX_LINE_CHARS);
    const space = cut.lastIndexOf(' ');
    t = (space > MAX_LINE_CHARS * 0.6 ? cut.slice(0, space) : cut).trim();
  }
  return t;
}

/** Parses LRC text: multiple timestamps per line, [offset:±ms], word tags; metadata tags are skipped. */
export function parseLrc(lrc: string): ParsedLrc {
  const entries: LrcEntry[] = [];
  let offsetMs = 0;
  let malformed = 0;
  for (const raw of lrc.split(/\r?\n/)) {
    let line = raw.trim();
    if (!line) continue;
    const off = /^\[offset:\s*([+-]?\d+)\s*\]$/i.exec(line);
    if (off) {
      offsetMs = Number(off[1]);
      continue;
    }
    const times: number[] = [];
    for (;;) {
      const m = TAG_RE.exec(line);
      if (!m) break;
      const frac = m[3] ? Number(`0.${m[3]}`) * 1000 : 0;
      times.push(Number(m[1]) * 60_000 + Number(m[2]) * 1000 + Math.round(frac));
      line = line.slice(m[0].length).trimStart();
    }
    if (!times.length) {
      // [ar:…], [ti:…] and other metadata, or a broken timestamp like [00:1555].
      if (/^\[\d+:\d+/.test(line)) malformed++;
      continue;
    }
    const text = cleanLyricText(line);
    for (const t of times) entries.push({ startMs: Math.max(0, t - offsetMs), text });
  }
  entries.sort((a, b) => a.startMs - b.startMs);
  // Same time twice: keep the one with text.
  const out: LrcEntry[] = [];
  for (const e of entries) {
    const last = out.at(-1);
    if (last && last.startMs === e.startMs) {
      if (!last.text) out[out.length - 1] = e;
      continue;
    }
    out.push(e);
  }
  return { entries: out, malformed };
}

// ---------- client ----------

export interface LrcCandidate {
  id: number;
  trackName: string;
  artistName: string;
  durationMs: number;
  /** LRC text. */
  synced: string;
}

interface LrcLibRecord {
  id?: number;
  trackName?: string;
  artistName?: string;
  duration?: number;
  instrumental?: boolean;
  syncedLyrics?: string | null;
}

/** Lowercase letters and digits only, brackets dropped: "Tum Hi Ho (From "Aashiqui 2")" → "tum hi ho". */
export function normaliseName(s: string): string {
  return s
    .toLowerCase()
    .replace(/\([^)]*\)|\[[^\]]*\]/g, ' ')
    .replace(/[^\p{L}\p{N}]+/gu, ' ')
    .trim();
}

/** 0..1: how alike two song titles are (word overlap; spacing differences like "tumhi"/"tum hi" count as equal). */
export function titleSimilarity(a: string, b: string): number {
  const na = normaliseName(a);
  const nb = normaliseName(b);
  if (!na || !nb) return 0;
  const ca = na.replace(/ /g, '');
  const cb = nb.replace(/ /g, '');
  if (ca === cb) return 1;
  if (ca.length >= 4 && cb.length >= 4 && (ca.includes(cb) || cb.includes(ca))) return 0.8;
  const wa = new Set(na.split(' '));
  const wb = new Set(nb.split(' '));
  const common = [...wa].filter((w) => wb.has(w)).length;
  return common / Math.max(wa.size, wb.size);
}

export interface LyricsSource {
  /** Synced-lyrics candidates for a song, best guess first. Empty when there are none. */
  find(title: string, artist: string, durationMs: number): Promise<LrcCandidate[]>;
}

export interface LrcLibOptions {
  baseUrl?: string;
  fetch?: Fetch;
  timeoutMs?: number;
  /** How many candidates to return (the importer picks the one that fits the audio best). */
  maxCandidates?: number;
}

export const LRCLIB_USER_AGENT = 'SongMate/0.1 (private test)';

export class LrcLib implements LyricsSource {
  private baseUrl: string;
  private fetch: Fetch;

  constructor(private opts: LrcLibOptions = {}) {
    this.baseUrl = (opts.baseUrl ?? 'https://lrclib.net').replace(/\/+$/, '');
    this.fetch = opts.fetch ?? globalThis.fetch;
  }

  private async search(params: Record<string, string>): Promise<LrcLibRecord[]> {
    const res = await this.fetch(`${this.baseUrl}/api/search?${new URLSearchParams(params)}`, {
      headers: { 'user-agent': LRCLIB_USER_AGENT, accept: 'application/json' },
      signal: AbortSignal.timeout(this.opts.timeoutMs ?? 15_000),
    });
    if (!res.ok) throw new Error(`LRCLIB search failed (HTTP ${res.status}).`);
    const body = (await res.json()) as unknown;
    return Array.isArray(body) ? (body as LrcLibRecord[]) : [];
  }

  async find(title: string, artist: string, durationMs: number): Promise<LrcCandidate[]> {
    const known = artist && !/^unknown artist$/i.test(artist);
    const firstArtist = artist.split(/\s*[,&]\s*/)[0];
    const queries: Record<string, string>[] = [
      ...(known ? [{ track_name: title, artist_name: firstArtist }] : []),
      ...(known ? [{ q: `${title} ${firstArtist}` }] : []),
      { track_name: title },
      // Free-text search also finds "Tum Hi Ho (From "Aashiqui 2")" for a title like "Tum Hi Ho Aashiqui 2".
      { q: title },
    ];
    const seen = new Map<number, LrcCandidate & { score: number }>();
    let failures = 0;
    for (const q of queries) {
      let records: LrcLibRecord[];
      try {
        records = await this.search(q);
      } catch (err) {
        failures++;
        console.warn('[catalog] LRCLIB:', err instanceof Error ? err.message : err);
        continue;
      }
      for (const r of records) {
        if (!r.id || seen.has(r.id) || r.instrumental || !r.syncedLyrics?.trim() || !r.trackName) continue;
        const sim = titleSimilarity(r.trackName, title);
        if (sim < 0.5) continue;
        const recordMs = (r.duration ?? 0) * 1000;
        // Video versions often run longer (film dialogue, intros); lyrics of a much shorter edit don't fit.
        const diff = recordMs ? Math.abs(recordMs - durationMs) : 60_000;
        const parsed = parseLrc(r.syncedLyrics);
        const good = parsed.entries.filter((e) => e.text).length;
        if (good < 4) continue;
        const score = sim * 2 - Math.min(diff, 120_000) / 60_000 - parsed.malformed / Math.max(1, good) + (artist && titleSimilarity(r.artistName ?? '', firstArtist) > 0.5 ? 0.3 : 0);
        seen.set(r.id, { id: r.id, trackName: r.trackName, artistName: r.artistName ?? '', durationMs: Math.round(recordMs), synced: r.syncedLyrics, score });
      }
      // Enough good matches from the precise query: skip the looser ones.
      if ([...seen.values()].filter((c) => c.score > 1).length >= 3) break;
    }
    if (failures === queries.length) throw new Error('Could not reach LRCLIB for the lyrics. Try again in a moment.');
    return [...seen.values()]
      .sort((a, b) => b.score - a.score)
      .slice(0, this.opts.maxCandidates ?? 6)
      .map(({ score: _score, ...c }) => c);
  }
}
