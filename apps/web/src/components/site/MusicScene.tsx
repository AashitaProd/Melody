import { NoteGlyph } from "@/components/landing/SoundWaveHero";
import { cx } from "@/components/ui";

/*
 * A calm, wordless music scene for the public sign-in and not-found pages: sine waves sliding through a
 * coral disc whose bars bounce like a level meter, rings spreading from it and (when `notes`) notes rising off it.
 * Same keyframes as the landing hero (wave-slide, ring-out, note-rise, eq in globals.css). It is wrapped in
 * `.motion-always`, so it keeps moving under reduced motion, as the owner wants. Colours are theme variables.
 */

/** One wavelength is 240px, the distance `wave-slide` moves per loop, so the slide never shows a seam. */
const WAVE_W = 2880;
const wave = (amp: number, mid: number) => {
  let d = `M0 ${mid} Q60 ${mid - amp} 120 ${mid}`;
  for (let x = 240; x <= WAVE_W; x += 120) d += ` T${x} ${mid}`;
  return d;
};

const WAVES = [
  { amp: 0.36, color: "var(--sm-accent)", width: 2.5, opacity: 0.9, secs: 7, offset: 0 },
  { amp: 0.2, color: "var(--sm-accent2)", width: 2, opacity: 0.6, secs: 10, offset: -60 },
  { amp: 0.46, color: "var(--sm-accent3)", width: 1.5, opacity: 0.4, secs: 14, offset: -150 },
];

const NOTES = [
  { dx: -150, size: 22, color: "var(--sm-accent)", delay: 0 },
  { dx: 120, size: 20, color: "var(--sm-accent2)", delay: -1.6 },
  { dx: -50, size: 26, color: "var(--sm-accent3)", delay: -3.2 },
  { dx: 180, size: 22, color: "var(--sm-accent)", delay: -4.8 },
  { dx: 60, size: 24, color: "var(--sm-accent2)", delay: -6.4 },
];

const BARS = [
  { h: 0.55, delay: -0.2 },
  { h: 0.9, delay: -0.7 },
  { h: 1, delay: -0.1 },
  { h: 0.75, delay: -0.5 },
  { h: 0.5, delay: -0.9 },
];

export function MusicScene({ height = 240, disc = "md", notes = false, className }: { height?: number; disc?: "sm" | "md"; notes?: boolean; className?: string }) {
  const mid = height / 2;
  const band = Math.min(height, 260); // wave amplitudes follow the band, not a tall card
  const small = disc === "sm";
  const box = small ? "size-16 -left-8 -top-8" : "size-24 -left-12 -top-12";
  return (
    <div className={cx("motion-always relative w-full overflow-hidden", className)} style={{ height }} aria-hidden>
      {WAVES.map((w) => (
        <div
          key={w.secs}
          className="absolute top-0 [animation:wave-slide_linear_infinite]"
          style={{ left: w.offset, width: WAVE_W, animationDuration: `${w.secs}s` }}
        >
          <svg width={WAVE_W} height={height} viewBox={`0 0 ${WAVE_W} ${height}`}>
            <path d={wave(w.amp * band, mid)} fill="none" stroke={w.color} strokeOpacity={w.opacity} strokeWidth={w.width} strokeLinecap="round" />
          </svg>
        </div>
      ))}

      <div className="absolute top-1/2 left-1/2 size-0">
        {[0, -1.5, -3].map((d) => (
          <span key={d} className={cx("absolute rounded-full border-2 border-accent [animation:ring-out_4.5s_ease-out_infinite]", box)} style={{ animationDelay: `${d}s` }} />
        ))}
        {notes &&
          NOTES.map((n, i) => (
            <span
              key={i}
              className="absolute -top-10 -left-3 opacity-0 [animation:note-rise_8s_ease-out_infinite]"
              style={{ color: n.color, animationDelay: `${n.delay}s`, ["--dx" as string]: `${n.dx}px` }}
            >
              <NoteGlyph size={n.size} />
            </span>
          ))}
        <span
          className={cx(
            "absolute flex items-center justify-center rounded-full bg-accent shadow-[0_8px_30px_color-mix(in_oklab,var(--sm-accent)_35%,transparent)]",
            small ? "gap-[3px]" : "gap-1",
            box,
          )}
        >
          {BARS.map((b, i) => (
            <span
              key={i}
              className={cx("rounded-full bg-accent-ink [animation:eq_1.6s_ease-in-out_infinite]", small ? "w-[3px]" : "w-1")}
              style={{ height: `${b.h * (small ? 26 : 38)}px`, animationDelay: `${b.delay}s` }}
            />
          ))}
        </span>
      </div>
    </div>
  );
}
