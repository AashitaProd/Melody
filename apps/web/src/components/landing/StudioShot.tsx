import type { ReactNode } from "react";
import { partColor, verdictColor } from "@/lib/theme";

type PartKey = keyof typeof partColor;

export function PartDot({ part }: { part: PartKey }) {
  return <span className="inline-block size-2 shrink-0 rounded-full" style={{ background: partColor[part] }} aria-hidden />;
}

/*
 * The pitch lane loops forever with plain SVG animation (SMIL), no JavaScript:
 * the score scrolls left by one PERIOD every LOOP seconds, the sung trace is clipped to the left
 * of the playhead so it "draws itself" as the notes pass, and the dot rides the trace at the playhead.
 * Everything is periodic in PERIOD, so the loop has no seam.
 */
const PERIOD = 400;
const LOOP = 12; // seconds per PERIOD of scroll
const PLAYHEAD = 286;
const SUNG_FROM = 166;
const SUNG_TO = 374;

const GUIDES = [
  { y: 22, note: "A4" },
  { y: 52, note: "F4" },
  { y: 82, note: "D4" },
  { y: 112, note: "B3" },
];
// Target notes as [x1, x2, y]. AI male phrase first, then the user's female phrase.
const AI_NOTES = [
  [30, 62, 104],
  [68, 98, 94],
  [104, 146, 104],
];
const YOUR_NOTES = [
  [166, 214, 62],
  [220, 260, 46],
  [266, 300, 36],
  [306, 372, 52],
];

/** keyTimes for an opacity that is on, fades out around `off`, and back in around `on` (off < on). */
const blink = (off: number, on: number) => [0, off - 0.006, off + 0.006, on - 0.006, on + 0.006, 1].map((t) => Math.round(t * 1e4) / 1e4).join(";");

const smooth = (t: number) => (t <= 0 ? 0 : t >= 1 ? 1 : t * t * (3 - 2 * t));

/** The sung pitch (SVG y) at score position u: scoops into the phrase, a touch sharp on the third note, vibrato on the last. */
function sungY(u: number) {
  let y = 62;
  y += (46.5 - 62) * smooth((u - 213) / 8);
  y += (34 - 46.5) * smooth((u - 259) / 8);
  y += (52.5 - 34) * smooth((u - 300) / 8);
  y += 6 * Math.exp(-(u - SUNG_FROM) / 5);
  y += 0.8 * Math.sin(u / 7);
  y += smooth((u - 325) / 20) * 1.6 * Math.sin((u - 325) / 3.2);
  return y;
}

const r1 = (n: number) => Math.round(n * 10) / 10;

const TRACE = (() => {
  const pts: string[] = [];
  for (let u = SUNG_FROM; u <= SUNG_TO; u += 2) pts.push(`${u} ${r1(sungY(u))}`);
  return `M${pts.join(" L")}`;
})();

/** Dot position at the playhead over one loop, sampled so it matches the 2-unit trace exactly. */
const DOT = (() => {
  const steps = PERIOD / 2;
  const values: string[] = [];
  const times: string[] = [];
  for (let i = 0; i <= steps; i++) {
    const f = i / steps;
    const u = (PLAYHEAD + f * PERIOD) % PERIOD;
    const y = sungY(Math.min(Math.max(u, SUNG_FROM), SUNG_TO));
    values.push(`0 ${r1(y)}`);
    times.push(String(Math.round(f * 1e4) / 1e4));
  }
  // Fraction of the loop at which score position u reaches the playhead.
  const at = (u: number) => Math.round((((u - PLAYHEAD + PERIOD) % PERIOD) / PERIOD) * 1e4) / 1e4;
  return { values: values.join(";"), times: times.join(";"), start: at(SUNG_FROM), end: at(SUNG_TO), sharpIn: at(268), sharpOut: at(300) };
})();

function Score() {
  return (
    <>
      {AI_NOTES.map(([x1, x2, y]) => (
        <line key={x1} x1={x1} x2={x2} y1={y} y2={y} className="stroke-male" strokeOpacity="0.45" strokeWidth="5" strokeLinecap="round" />
      ))}
      {YOUR_NOTES.map(([x1, x2, y]) => (
        <line key={x1} x1={x1} x2={x2} y1={y} y2={y} className="stroke-line-strong" strokeWidth="7" strokeLinecap="round" />
      ))}
    </>
  );
}

function Scroll({ children }: { children: ReactNode }) {
  return (
    <g>
      <animateTransform attributeName="transform" type="translate" from="0 0" to={`-${PERIOD} 0`} dur={`${LOOP}s`} repeatCount="indefinite" />
      {children}
      <g transform={`translate(${PERIOD} 0)`}>{children}</g>
    </g>
  );
}

/** A small eighth note (single) or a beamed pair, drawn in currentColor. */
function NoteGlyph({ beamed, className }: { beamed?: boolean; className?: string }) {
  return beamed ? (
    <svg viewBox="0 0 16 16" className={className} fill="currentColor" aria-hidden>
      <ellipse cx="3.6" cy="13.2" rx="2.7" ry="2" transform="rotate(-20 3.6 13.2)" />
      <ellipse cx="12.1" cy="11.7" rx="2.7" ry="2" transform="rotate(-20 12.1 11.7)" />
      <rect x="5.2" y="3.4" width="1.3" height="9.8" />
      <rect x="13.7" y="1.9" width="1.3" height="9.8" />
      <polygon points="5.2,3.4 15,1.6 15,4.1 5.2,5.9" />
    </svg>
  ) : (
    <svg viewBox="0 0 12 16" className={className} fill="currentColor" aria-hidden>
      <ellipse cx="4" cy="13" rx="3" ry="2.2" transform="rotate(-20 4 13)" />
      <rect x="5.8" y="1" width="1.3" height="12" />
      <path d="M7.1 1 C 8.4 3.2, 11.4 4.2, 10.4 8.2 C 10 6.3, 8.9 5.2, 7.1 5 Z" />
    </svg>
  );
}

/** Notes that drift up off the card and fade; CSS only, staggered so one is always in the air. */
const FLOATERS = [
  { pos: "-top-2 right-[18%]", size: "size-4", tone: "text-accent", beamed: false, delay: "0s", dur: "6s" },
  { pos: "top-[38%] -left-3", size: "size-3.5", tone: "text-faint", beamed: true, delay: "2.1s", dur: "6.6s" },
  { pos: "top-[30%] -right-1.5", size: "size-3", tone: "text-muted", beamed: false, delay: "3.9s", dur: "5.6s" },
  { pos: "-top-1 left-[30%]", size: "size-3.5", tone: "text-faint", beamed: true, delay: "4.8s", dur: "6.2s" },
];

/** The sing studio, mid-take and always playing: song header, live pitch lane, two lyric lines and the readout. */
export function StudioShot() {
  return (
    <div className="motion-always relative">
      {FLOATERS.map((n, i) => (
        <span
          key={i}
          className={`animate-note-float pointer-events-none absolute z-10 opacity-0 ${n.pos} ${n.tone}`}
          style={{ animationDelay: n.delay, animationDuration: n.dur }}
          aria-hidden
        >
          <NoteGlyph beamed={n.beamed} className={n.size} />
        </span>
      ))}

      <figure className="relative w-full overflow-hidden rounded-xl border border-line bg-card shadow-card" aria-label="SongMate sing studio, mid-take">
        <div className="flex items-center justify-between gap-4 border-b border-line px-4 py-3 sm:px-5">
          <div className="min-w-0">
            <p className="truncate font-display font-semibold tracking-tight">Saath Chalein</p>
            <p className="truncate text-xs text-muted">Bollywood duet · G major · you sing female</p>
          </div>
          <p className="flex shrink-0 items-center gap-2 font-mono text-xs text-muted tabular-nums">
            <span className="animate-live-dot size-1.5 rounded-full bg-accent" aria-hidden />
            1:12 / 3:10
          </p>
        </div>

        <div className="border-b border-line bg-elevated px-2 py-3 sm:px-3">
          <svg viewBox="0 0 400 130" className="block h-auto w-full" role="img" aria-label="Pitch trace: your sung line following the target melody as it scrolls past the playhead">
            <defs>
              <clipPath id="studio-lane">
                <rect x="22" y="0" width="378" height="130" />
              </clipPath>
              <clipPath id="studio-sung">
                <rect x="22" y="0" width={PLAYHEAD - 22} height="130" />
              </clipPath>
            </defs>
            {GUIDES.map((g) => (
              <g key={g.note}>
                <line x1="22" x2="396" y1={g.y} y2={g.y} className="stroke-line" strokeWidth="1" />
                <text x="0" y={g.y + 3} fontSize="9" className="fill-faint font-mono">
                  {g.note}
                </text>
              </g>
            ))}
            <g clipPath="url(#studio-lane)">
              <Scroll>
                <Score />
              </Scroll>
            </g>
            <g clipPath="url(#studio-sung)">
              <Scroll>
                <path d={TRACE} className="stroke-accent" fill="none" strokeWidth="2.25" strokeLinecap="round" strokeLinejoin="round" />
              </Scroll>
            </g>
            <line x1={PLAYHEAD} x2={PLAYHEAD} y1="6" y2="124" className="stroke-fg" strokeOpacity="0.25" strokeWidth="1" strokeDasharray="2 3" />
            <g transform={`translate(0 ${r1(sungY(PLAYHEAD))})`}>
              <animateTransform attributeName="transform" type="translate" values={DOT.values} keyTimes={DOT.times} dur={`${LOOP}s`} repeatCount="indefinite" />
              <animate
                attributeName="opacity"
                values="1;1;0;0;1;1"
                keyTimes={blink(DOT.end, DOT.start)}
                dur={`${LOOP}s`}
                repeatCount="indefinite"
              />
              <circle cx={PLAYHEAD} cy="0" r="3.5" className="fill-accent" />
              <text x={PLAYHEAD + 6} y="-8" fontSize="9" className="fill-muted font-mono">
                <animate
                  attributeName="opacity"
                  values="1;1;0;0;1;1"
                  keyTimes={blink(DOT.sharpOut, DOT.sharpIn)}
                  dur={`${LOOP}s`}
                  repeatCount="indefinite"
                />
                +12¢
              </text>
            </g>
          </svg>
        </div>

        <div className="space-y-3 px-4 py-4 sm:px-5">
          <div>
            <p className="flex items-center gap-1.5 text-xs text-faint">
              <PartDot part="male" /> AI · male
            </p>
            <p className="mt-0.5 font-display text-muted">Tu jo paas ho, sab kuch haseen</p>
          </div>
          <div>
            <p className="flex items-center gap-1.5 text-xs text-muted">
              <PartDot part="female" /> You · female
            </p>
            <p className="mt-0.5 font-display text-lg font-semibold tracking-tight sm:text-xl">
              Every moment feels <span className="text-faint">like a dream</span>
            </p>
          </div>
        </div>

        <div className="flex flex-wrap items-baseline justify-between gap-x-6 gap-y-1 border-t border-line px-4 py-3 font-mono text-xs tabular-nums sm:px-5">
          <span className="text-muted">
            note <span className="text-fg">A4</span> · target A4
          </span>
          <span className="flex gap-4 text-muted">
            <span>
              pitch <span className="text-fg">86</span>
            </span>
            <span>
              timing <span className="text-fg">91</span>
            </span>
            <span style={{ color: verdictColor.great }}>great</span>
          </span>
        </div>
      </figure>
    </div>
  );
}
