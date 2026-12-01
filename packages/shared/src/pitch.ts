/**
 * YIN pitch detection (de Cheveigné & Kawahara, 2002), tuned for singing voice.
 * Pure TypeScript so it runs in the browser (Web Audio), on React Native, or in Node.
 */
export interface PitchOptions {
  /** Lower = stricter. 0.10–0.20 works well for voice. */
  threshold?: number;
  minHz?: number;
  maxHz?: number;
  /** RMS below this is treated as silence. */
  silenceRms?: number;
}

export interface PitchResult {
  hz: number | null;
  /** 0..1, higher = more confident. */
  clarity: number;
  rms: number;
}

export function rms(buf: ArrayLike<number>): number {
  let sum = 0;
  for (let i = 0; i < buf.length; i++) sum += buf[i] * buf[i];
  return Math.sqrt(sum / buf.length);
}

export function detectPitch(buf: Float32Array, sampleRate: number, opts: PitchOptions = {}): PitchResult {
  const threshold = opts.threshold ?? 0.15;
  const minHz = opts.minHz ?? 70;
  const maxHz = opts.maxHz ?? 1100;
  const silenceRms = opts.silenceRms ?? 0.01;

  const level = rms(buf);
  if (level < silenceRms) return { hz: null, clarity: 0, rms: level };

  const maxTau = Math.min(Math.floor(sampleRate / minHz), Math.floor(buf.length / 2));
  const minTau = Math.max(2, Math.floor(sampleRate / maxHz));
  const W = buf.length - maxTau;
  if (W <= 0) return { hz: null, clarity: 0, rms: level };

  // Difference function
  const d = new Float32Array(maxTau + 1);
  for (let tau = 1; tau <= maxTau; tau++) {
    let sum = 0;
    for (let i = 0; i < W; i++) {
      const delta = buf[i] - buf[i + tau];
      sum += delta * delta;
    }
    d[tau] = sum;
  }

  // Cumulative mean normalised difference
  const cmnd = new Float32Array(maxTau + 1);
  cmnd[0] = 1;
  let running = 0;
  for (let tau = 1; tau <= maxTau; tau++) {
    running += d[tau];
    cmnd[tau] = running === 0 ? 1 : (d[tau] * tau) / running;
  }

  // Absolute threshold: first dip below threshold, then walk to its local minimum
  let tauEst = -1;
  for (let tau = minTau; tau <= maxTau; tau++) {
    if (cmnd[tau] < threshold) {
      while (tau + 1 <= maxTau && cmnd[tau + 1] < cmnd[tau]) tau++;
      tauEst = tau;
      break;
    }
  }
  if (tauEst === -1) return { hz: null, clarity: 0, rms: level };

  // Parabolic interpolation for sub-sample accuracy
  let better = tauEst;
  if (tauEst > 1 && tauEst < maxTau) {
    const s0 = cmnd[tauEst - 1];
    const s1 = cmnd[tauEst];
    const s2 = cmnd[tauEst + 1];
    const denom = 2 * (2 * s1 - s2 - s0);
    if (denom !== 0) better = tauEst + (s2 - s0) / denom;
  }

  const hz = sampleRate / better;
  if (hz < minHz || hz > maxHz) return { hz: null, clarity: 0, rms: level };
  return { hz, clarity: 1 - cmnd[tauEst], rms: level };
}

/** Median smoothing over the last few readings to remove octave jumps/jitter. */
export class PitchSmoother {
  private history: number[] = [];
  private size: number;
  constructor(size = 5) {
    this.size = size;
  }
  push(hz: number | null): number | null {
    if (hz == null) {
      this.history = [];
      return null;
    }
    this.history.push(hz);
    if (this.history.length > this.size) this.history.shift();
    const sorted = [...this.history].sort((a, b) => a - b);
    return sorted[Math.floor(sorted.length / 2)];
  }
}
