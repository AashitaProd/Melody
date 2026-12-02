import { midiToName, type Part } from "@songmate/shared";

/*
 * The pitch lane is drawn on a <canvas>, which can't read CSS variables. It always sits on a
 * data-theme="dark" surface, so these are the dark palette's values from globals.css.
 */
const DARK = { male: "#7aa5ff", female: "#f080b2", both: "#b39bf7", success: "#4fd08a", warning: "#e8b04b", danger: "#ff6b6b", muted: "#a1a1a6", text: "#f5f5f7" };

export type TraceStatus = "ok" | "near" | "off" | "free";
export interface TracePoint {
  t: number;
  midi: number;
  status: TraceStatus;
}
export interface LaneNote {
  midi: number;
  startMs: number;
  durMs: number;
  part: Part;
}

export const STATUS_HEX: Record<TraceStatus, string> = { ok: DARK.success, near: DARK.warning, off: DARK.danger, free: DARK.muted };

/** Cents off the target: within 50 counts as on pitch (as in scoring), within 150 is close (as on mobile). */
export function pitchStatus(cents: number): "ok" | "near" | "off" {
  const a = Math.abs(cents);
  return a <= 50 ? "ok" : a <= 150 ? "near" : "off";
}

const PAST_MS = 1800;
const VIEW_MS = 6000;
const MIN_SPAN = 14;

/** Low and high note of the lane (before transposing). A song without notes gets a plain singing range. */
export function laneSpan(notes: LaneNote[]): { lo: number; hi: number } {
  if (!notes.length) return { lo: 55, hi: 72 };
  let lo = Infinity;
  let hi = -Infinity;
  for (const n of notes) {
    lo = Math.min(lo, n.midi);
    hi = Math.max(hi, n.midi);
  }
  lo -= 3;
  hi += 3;
  const extra = Math.max(0, MIN_SPAN - (hi - lo)) / 2;
  return { lo: Math.floor(lo - extra), hi: Math.ceil(hi + extra) };
}

export interface LaneState {
  t: number;
  transpose: number;
  span: { lo: number; hi: number };
  userNotes: LaneNote[];
  partnerNotes: LaneNote[];
  loop: [number, number] | null;
  trace: TracePoint[];
}

export function drawLane(canvas: HTMLCanvasElement, s: LaneState) {
  const dpr = window.devicePixelRatio || 1;
  const w = canvas.clientWidth;
  const h = canvas.clientHeight;
  if (!w || !h) return;
  if (canvas.width !== Math.round(w * dpr) || canvas.height !== Math.round(h * dpr)) {
    canvas.width = Math.round(w * dpr);
    canvas.height = Math.round(h * dpr);
  }
  const g = canvas.getContext("2d");
  if (!g) return;
  g.setTransform(dpr, 0, 0, dpr, 0, 0);
  g.clearRect(0, 0, w, h);

  const { t, transpose } = s;
  const lo = s.span.lo + transpose;
  const hi = s.span.hi + transpose;
  const pad = 14;
  const rowH = (h - pad * 2) / Math.max(1, hi - lo);
  const y = (m: number) => h - pad - (m - lo) * rowH;
  const playX = w * 0.3;
  const pxPerMs = w / VIEW_MS;
  const x = (ms: number) => playX + (ms - t) * pxPerMs;

  // Only the octave lines, named: enough to read the height, nothing more.
  g.font = `10px ${getComputedStyle(canvas).fontFamily}`;
  g.lineWidth = 1;
  for (let m = Math.ceil(lo); m <= hi; m++) {
    const isC = ((m % 12) + 12) % 12 === 0;
    const isG = ((m % 12) + 12) % 12 === 7;
    if (!isC && !isG) continue;
    g.strokeStyle = isC ? "rgba(255,255,255,0.10)" : "rgba(255,255,255,0.04)";
    g.beginPath();
    g.moveTo(0, y(m));
    g.lineTo(w, y(m));
    g.stroke();
    g.fillStyle = DARK.muted;
    g.globalAlpha = 0.7;
    g.fillText(midiToName(m), 8, y(m) - 4);
    g.globalAlpha = 1;
  }

  if (s.loop) {
    g.fillStyle = "rgba(255,77,94,0.08)";
    g.fillRect(x(s.loop[0]), 0, (s.loop[1] - s.loop[0]) * pxPerMs, h);
  }

  const bar = (n: LaneNote, alpha: number, frac: number) => {
    const x0 = x(n.startMs);
    const x1 = x(n.startMs + n.durMs);
    if (x1 < 0 || x0 > w) return;
    const bh = Math.max(5, rowH * frac);
    g.globalAlpha = alpha;
    g.fillStyle = DARK[n.part];
    g.beginPath();
    g.roundRect(x0, y(n.midi + transpose) - bh / 2, Math.max(4, x1 - x0 - 2), bh, bh / 2);
    g.fill();
    g.globalAlpha = 1;
  };
  for (const n of s.partnerNotes) bar(n, 0.22, 0.45);
  for (const n of s.userNotes) bar(n, t >= n.startMs && t < n.startMs + n.durMs ? 1 : 0.5, 0.8);

  // What the user sang
  g.lineWidth = 3;
  g.lineCap = "round";
  for (let i = 1; i < s.trace.length; i++) {
    const a = s.trace[i - 1];
    const b = s.trace[i];
    if (b.t < t - PAST_MS - 200 || b.t - a.t > 160 || b.t < a.t || b.t > t + 100) continue;
    g.strokeStyle = STATUS_HEX[b.status];
    g.beginPath();
    g.moveTo(x(a.t), y(a.midi));
    g.lineTo(x(b.t), y(b.midi));
    g.stroke();
  }
  const last = s.trace.at(-1);
  if (last && Math.abs(last.t - t) < 260) {
    g.fillStyle = STATUS_HEX[last.status];
    g.beginPath();
    g.arc(x(last.t), y(last.midi), 6, 0, Math.PI * 2);
    g.fill();
  }

  g.fillStyle = DARK.text;
  g.globalAlpha = 0.7;
  g.fillRect(playX - 0.75, 0, 1.5, h);
  g.globalAlpha = 1;
}
