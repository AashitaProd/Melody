/**
 * Generation history: every set of lyric or shayari suggestions the AI wrote for someone, so they can
 * go back to a take they did not pick at the time.
 */

export type GenerationKind = 'lyrics' | 'shayari';

/** GET /api/history */
export interface Generation {
  id: string;
  kind: GenerationKind;
  /** The validated request body of the suggest call. */
  prompt: Record<string, unknown>;
  /** Exactly what the suggest endpoint returned (minus generationId), e.g. `{ suggestions: [...] }`. */
  output: unknown;
  /** The song it was for, if any. */
  songId: string | null;
  archived: boolean;
  createdAt: string;
}

/** GET /api/history: newest first, at most this many per page; ask for more with `before`. */
export const HISTORY_PAGE_SIZE = 100;

export interface HistoryPage {
  generations: Generation[];
}
