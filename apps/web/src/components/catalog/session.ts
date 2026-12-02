/** Catalog state kept for this tab: found songs, the last search, and imports in progress. */
import type { CatalogHit, CatalogImportResult } from "@songmate/shared";
import { api, getToken } from "@/lib/api";
import { importCatalogSong } from "@/lib/data";

const MAX_SEARCHES = 20;
const searches = new Map<string, CatalogHit[]>();
const hits = new Map<string, CatalogHit>();
let lastQuery = "";

/** GET /api/catalog/search. Answers are kept for the session, so Back shows results at once. */
export async function searchCatalog(q: string, signal: AbortSignal): Promise<CatalogHit[]> {
  const known = searches.get(q);
  if (known) return known;
  const found = await api.searchCatalog(q, signal);
  searches.set(q, found);
  if (searches.size > MAX_SEARCHES) searches.delete(searches.keys().next().value!);
  for (const h of found) hits.set(h.videoId, h);
  return found;
}

/** The search result for a video, if it was found in this tab. */
export const hitFor = (videoId: string): CatalogHit | undefined => hits.get(videoId);

export function rememberQuery(q: string) {
  lastQuery = q;
}

/** The Search page as the user left it. */
export const searchHref = () => (lastQuery ? `/app/search?q=${encodeURIComponent(lastQuery)}` : "/app/search");

const importing = new Map<string, Promise<CatalogImportResult>>();
const jobs = new Map<string, string>();

/**
 * Starts the import of a video. The server makes a new song for every request, so while one is
 * on its way this returns the same promise instead of sending another.
 */
export function importOnce(videoId: string): Promise<CatalogImportResult> {
  const key = `${getToken() ?? ""}:${videoId}`;
  const running = importing.get(key);
  if (running) return running;
  const started = importCatalogSong(videoId)
    .then((r) => {
      jobs.set(r.song.id, r.jobId);
      return r;
    })
    .finally(() => importing.delete(key));
  importing.set(key, started);
  return started;
}

/** The job importing a song, when the import was started in this tab. */
export const jobFor = (songId: string): string | undefined => jobs.get(songId);

export function forgetJob(songId: string) {
  jobs.delete(songId);
}
