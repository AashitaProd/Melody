import type { ReactNode } from "react";
import { cx } from "@/components/ui";

/*
 * The landing hero's look around the voice test's record button: sine waves slide through it and rings spread
 * from it, coral while waiting, red and quicker while recording. Same keyframes (wave-slide, ring-out); the
 * decoration is aria-hidden and in `.motion-always`, as the owner wants. The button itself is the child.
 */
const WAVE_W = 2880; // one wavelength is 240px, the distance `wave-slide` moves per loop: no seam
const H = 176;
const wave = (amp: number) => {
  let d = `M0 ${H / 2} Q60 ${H / 2 - amp} 120 ${H / 2}`;
  for (let x = 240; x <= WAVE_W; x += 120) d += ` T${x} ${H / 2}`;
  return d;
};

const WAVES = [
  { amp: 52, color: "var(--sm-accent)", width: 2.5, opacity: 0.9, secs: 5, offset: 0 },
  { amp: 30, color: "var(--sm-accent2)", width: 2, opacity: 0.6, secs: 8, offset: -60 },
  { amp: 68, color: "var(--sm-accent3)", width: 1.5, opacity: 0.4, secs: 11, offset: -150 },
];

export function MicStage({ listening, children }: { listening: boolean; children: ReactNode }) {
  return (
    <div className="motion-always relative w-full overflow-hidden" style={{ height: H }}>
      <div className={cx("absolute inset-0 transition-opacity duration-300", listening ? "opacity-100" : "opacity-45")} aria-hidden>
        {WAVES.map((w) => (
          <div
            key={w.secs}
            className="absolute top-0 [animation:wave-slide_linear_infinite]"
            style={{ left: w.offset, width: WAVE_W, animationDuration: `${listening ? w.secs / 2 : w.secs}s` }}
          >
            <svg width={WAVE_W} height={H} viewBox={`0 0 ${WAVE_W} ${H}`}>
              <path d={wave(w.amp)} fill="none" stroke={w.color} strokeOpacity={w.opacity} strokeWidth={w.width} strokeLinecap="round" />
            </svg>
          </div>
        ))}
      </div>
      <div className="absolute top-1/2 left-1/2 size-0">
        {[0, -1, -2].map((d) => (
          <span
            key={d}
            className={cx(
              "absolute -top-9 -left-9 size-18 rounded-full border-2 [animation:ring-out_3s_ease-out_infinite]",
              listening ? "border-danger" : "border-accent",
            )}
            style={{ animationDuration: listening ? "1.8s" : "3s", animationDelay: `${listening ? d * 0.6 : d}s` }}
            aria-hidden
          />
        ))}
        <div className="absolute -top-9 -left-9">{children}</div>
      </div>
    </div>
  );
}
