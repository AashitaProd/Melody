/**
 * The song clock of a Web Audio player, as the singer hears it.
 *
 * `AudioContext.currentTime` runs ahead of the speakers: what it says is being rendered now is
 * heard `baseLatency + outputLatency` seconds later (a few ms on a laptop, 150–300 ms on Bluetooth
 * headphones). Lyrics and pitch samples go by what is heard, so the delay is taken off. At another
 * speed the song moves `tempo` song-ms per wall-clock ms.
 */

/** What an AudioContext reports about its delay (Safari has no outputLatency; old browsers neither). */
export interface OutputLatency {
  baseLatency?: number;
  outputLatency?: number;
}

/** More than this is a browser reporting nonsense, not a real output. */
const MAX_DELAY_SEC = 1;

/** Seconds from `currentTime` to the sound reaching the ears, as far as the browser knows. */
export function outputDelaySec(ctx: OutputLatency): number {
  const part = (v: number | undefined) => (typeof v === 'number' && Number.isFinite(v) && v > 0 ? v : 0);
  return Math.min(MAX_DELAY_SEC, part(ctx.baseLatency) + part(ctx.outputLatency));
}

/**
 * Song position (ms) being heard when the context clock reads `nowSec`: playback of song time
 * `songStartMs` was scheduled at context time `startSec`, at `tempo` × speed. Before that sound is
 * heard the position stays at `songStartMs`.
 */
export function heardSongMs({ songStartMs, startSec, nowSec, delaySec, tempo }: { songStartMs: number; startSec: number; nowSec: number; delaySec: number; tempo: number }): number {
  return songStartMs + Math.max(0, nowSec - delaySec - startSec) * 1000 * tempo;
}
