/** Studio tools: work done on a finished song, an uploaded recording, or an earlier result. */

export type ToolId = 'master' | 'stems' | 'singer' | 'extend' | 'remix' | 'replace' | 'midi' | 'song';

/** What a tool works on. `name` is filled in by the server. */
export type ToolSource =
  | { kind: 'song'; songId: string; name?: string }
  | { kind: 'upload'; uploadId: string; name?: string }
  | { kind: 'run'; runId: string; output: string; name?: string };

export type ToolRunStatus = 'queued' | 'running' | 'done' | 'failed';

/** One file a tool made. */
export interface ToolOutput {
  /** Short id, unique within the run: "master", "vocals", "midi". */
  id: string;
  label: string;
  kind: 'audio' | 'midi';
  url: string;
  durationMs?: number;
}

export interface ToolRun {
  id: string;
  tool: ToolId;
  source: ToolSource;
  params: Record<string, unknown>;
  status: ToolRunStatus;
  /** 0..100 */
  progress: number;
  /** What is happening now, in words: "Measuring loudness". */
  step: string;
  error?: string;
  outputs: ToolOutput[];
  /** Facts about the result, such as loudness before and after. */
  info?: Record<string, unknown>;
  /** The song this run made (tool `song`). */
  songId?: string;
  createdAt: string;
  updatedAt: string;
}

export interface ToolUpload {
  uploadId: string;
  name: string;
  durationMs: number;
  url: string;
}

/** A tool this server can or cannot run right now. */
export interface ToolStatus {
  id: ToolId;
  available: boolean;
  /** Why not, when unavailable. */
  reason?: string;
}

// ---------- mastering ----------

export const MASTER_PRESETS = ['balanced', 'warm', 'bright', 'punchy', 'vocal'] as const;
export type MasterPreset = (typeof MASTER_PRESETS)[number];

/** Target loudness in LUFS. */
export const MASTER_LOUDNESS = { streaming: -14, loud: -11, club: -9 } as const;
export type MasterLoudness = keyof typeof MASTER_LOUDNESS;

/** Loudness of one piece of audio. */
export interface LoudnessInfo {
  /** Integrated loudness, LUFS. */
  lufs: number;
  /** True peak, dBTP. */
  peakDb: number;
  /** Loudness range, LU. */
  range: number;
}

export interface MasterInfo {
  before: LoudnessInfo;
  after: LoudnessInfo;
}
