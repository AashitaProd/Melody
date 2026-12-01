/**
 * Runs command-line tools (yt-dlp, ffmpeg) for the catalog. Always spawned with an argument array
 * and no shell, so search text and video ids can never be read as shell syntax.
 */
import { spawn } from 'node:child_process';

export interface RunResult {
  /** Exit code; null when killed (e.g. by the timeout). */
  code: number | null;
  stdout: string;
  stderr: string;
  timedOut: boolean;
}

export interface RunOptions {
  timeoutMs?: number;
  /** Called with each stdout line as it arrives (progress output). */
  onLine?: (line: string) => void;
}

export type ProcessRunner = (cmd: string, args: string[], opts?: RunOptions) => Promise<RunResult>;

/** Stop collecting output beyond this (a search answer is ~100 KB). */
const MAX_OUTPUT_CHARS = 20 * 1024 * 1024;

export const spawnRunner: ProcessRunner = (cmd, args, opts = {}) =>
  new Promise((resolve, reject) => {
    const child = spawn(cmd, args, { stdio: ['ignore', 'pipe', 'pipe'], shell: false });
    let stdout = '';
    let stderr = '';
    let partial = '';
    let timedOut = false;
    const timer = opts.timeoutMs
      ? setTimeout(() => {
          timedOut = true;
          child.kill('SIGKILL');
        }, opts.timeoutMs)
      : undefined;
    child.stdout.setEncoding('utf8');
    child.stderr.setEncoding('utf8');
    child.stdout.on('data', (chunk: string) => {
      if (stdout.length < MAX_OUTPUT_CHARS) stdout += chunk;
      if (!opts.onLine) return;
      partial += chunk;
      const lines = partial.split(/\r?\n|\r/);
      partial = lines.pop() ?? '';
      for (const l of lines) opts.onLine(l);
    });
    child.stderr.on('data', (chunk: string) => {
      if (stderr.length < MAX_OUTPUT_CHARS) stderr += chunk;
    });
    child.on('error', (err) => {
      clearTimeout(timer);
      reject(err);
    });
    child.on('close', (code) => {
      clearTimeout(timer);
      if (partial && opts.onLine) opts.onLine(partial);
      resolve({ code, stdout, stderr, timedOut });
    });
  });

/** Last non-empty stderr line, for error messages. */
export function lastErrorLine(stderr: string): string {
  const line = stderr
    .split(/\r?\n/)
    .map((l) => l.trim())
    .filter(Boolean)
    .at(-1);
  return (line ?? '').replace(/^ERROR:\s*/, '').slice(0, 200);
}
