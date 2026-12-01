import Link from "next/link";
import type { Song } from "@songmate/shared";
import { cx } from "./ui";
import { partColor } from "@/lib/theme";

/* Bars as [x, y, height, loop seconds, delay]: each breathes on its own clock so the mark never looks mechanical. */
const LOGO_BARS = [
  [1, 6, 4, 1.5, 0],
  [5, 2.5, 11, 1.2, -0.35],
  [9, 4.5, 7, 1.35, -0.8],
  [13, 6.5, 3, 1.6, -0.2],
] as const;

/**
 * Small solid waveform glyph, drawn in currentColor. The bars rise and fall like a slow equaliser,
 * always (it is marked `motion-always`, so the reduced-motion rule in globals.css leaves it running).
 * Bars scale around their own centre and peak at 1.25x, so they stay inside the 16x16 box.
 */
function LogoMark({ className }: { className?: string }) {
  return (
    <svg viewBox="0 0 16 16" className={cx("motion-always", className)} fill="currentColor" aria-hidden>
      {LOGO_BARS.map(([x, y, h, dur, delay]) => (
        <rect
          key={x}
          x={x}
          y={y}
          width="2"
          height={h}
          rx="1"
          className="animate-logo-bar origin-center [transform-box:fill-box]"
          style={{ animationDuration: `${dur}s`, animationDelay: `${delay}s` }}
        />
      ))}
    </svg>
  );
}

export function Logo({ href = "/", compact }: { href?: string; compact?: boolean }) {
  return (
    <Link href={href} className="inline-flex items-center gap-2 text-fg" aria-label="SongMate home">
      <LogoMark className="size-[18px] text-accent" />
      {!compact && <span className="font-display text-lg font-bold tracking-tight">SongMate</span>}
    </Link>
  );
}

/** Animated equaliser bars used as a decorative "music is playing" motif. */
export function EqBars({ count = 5, className, color }: { count?: number; className?: string; color?: string }) {
  return (
    <span className={cx("inline-flex h-4 items-end gap-[3px]", className)} aria-hidden>
      {Array.from({ length: count }, (_, i) => (
        <span
          key={i}
          className="animate-eq w-[3px] origin-bottom rounded-full"
          style={{ height: "100%", background: color ?? "currentColor", animationDelay: `${(i * 0.17) % 0.9}s` }}
        />
      ))}
    </span>
  );
}

/** Deterministic 0..1 values from a string (stable per song, no Math.random during render). */
function seeded(key: string, n: number): number[] {
  let h = 2166136261;
  for (let i = 0; i < key.length; i++) h = Math.imul(h ^ key.charCodeAt(i), 16777619);
  return Array.from({ length: n }, () => {
    h = Math.imul(h ^ (h >>> 15), 2246822507);
    h = Math.imul(h ^ (h >>> 13), 3266489909);
    return ((h ^= h >>> 16) >>> 0) / 4294967295;
  });
}

/**
 * Square artwork for a song: a flat tile in the song's mood colour (deepened so white type reads
 * in both themes), the title's initial, and a short waveform strip unique to the song.
 */
export function SongCover({ song, size = "md", className }: { song: Song; size?: "sm" | "md" | "lg" | "fill"; className?: string }) {
  const [a] = song.coverGradient;
  const dims = { sm: "size-12 rounded-md", md: "size-16 rounded-lg", lg: "size-40 rounded-xl sm:size-52", fill: "aspect-square w-full rounded-lg" }[size];
  const big = size === "lg" || size === "fill";
  const initial = (song.title.trim()[0] ?? "S").toUpperCase();
  const bars = seeded(song.id, big ? 28 : 12);
  return (
    <div
      className={cx("relative shrink-0 overflow-hidden text-white", dims, className)}
      style={{ background: `color-mix(in oklab, ${a} 72%, #1b1916)` }}
      aria-hidden
    >
      <span
        className={cx(
          "absolute font-display leading-none font-bold tracking-tight text-white/90",
          big ? "top-3 left-4 text-6xl sm:text-7xl" : size === "md" ? "top-1.5 left-2 text-2xl" : "top-1 left-1.5 text-lg",
        )}
      >
        {initial}
      </span>
      <div className={cx("absolute right-0 left-0 flex items-end", big ? "bottom-4 h-10 gap-[3px] px-4" : "bottom-1.5 h-3 gap-px px-1.5")}>
        {bars.map((v, i) => (
          <span key={i} className="flex-1 rounded-full bg-white/45" style={{ height: `${20 + v * 80}%` }} />
        ))}
      </div>
      {song.isDuet && (
        <div className={cx("absolute flex gap-1", big ? "top-4 right-4" : "top-1 right-1")}>
          <span className={cx("rounded-full ring-1 ring-white/70", big ? "size-2.5" : "size-1.5")} style={{ background: partColor.male }} />
          <span className={cx("rounded-full ring-1 ring-white/70", big ? "size-2.5" : "size-1.5")} style={{ background: partColor.female }} />
        </div>
      )}
    </div>
  );
}
