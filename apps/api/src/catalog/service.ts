/**
 * Catalog songs: existing songs found on YouTube and imported for karaoke.
 * PRIVATE TESTING ONLY: downloading from YouTube breaks its terms and the songs' copyright; licences
 * are needed before any public launch.
 *
 * Import pipeline (runs as an `import_catalog` job, see jobs.ts): yt-dlp download on this machine →
 * ffmpeg to FLAC → stem-split `POST /split-audio?f0=1` on the GPU box → synced lyrics from LRCLIB →
 * line parts from the vocal f0 (male below ~165 Hz) → melody notes from the f0 → a ready Song.
 */
import type { CatalogHit, CatalogImportResult } from '../shared.ts';

export interface CatalogService {
  /** Up to 10 hits for a search, songs first (Bollywood by default). */
  search(q: string): Promise<CatalogHit[]>;
  /** Creates the song (status `generating`) and starts its import job. */
  importSong(userId: string, videoId: string): Promise<CatalogImportResult>;
  /**
   * Runs the import of the user's ready catalog song again in place (fresh lyrics, times, words
   * and audio under the same song id). The song stays as it is until the new import is saved.
   */
  reimportSong(userId: string, songId: string): Promise<CatalogImportResult>;
}
