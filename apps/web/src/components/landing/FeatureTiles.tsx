import type { ReactNode } from "react";
import Link from "next/link";
import { AudioLines, Feather, Gauge, Languages, Mic, Search, Type, Users, type LucideIcon } from "lucide-react";
import { cx } from "@/components/ui";
import { partColor, verdictColor } from "@/lib/theme";
import { SITE_WITHOUT_OWN_VOICE, SITE_WITHOUT_SEARCH } from "@/components/catalog/available";
import { RangeKeyboard } from "./RangeKeyboard";

/* ---------- pitch lane: notes scroll left, the sung part turns coral, a dot rides the melody ---------- */

/** Notes as [x, width, y] inside one 400px period. The `lane-dot` keyframe in globals.css is timed to these with the playhead at 120. */
const NOTES = [
  [10, 70, 56],
  [90, 50, 36],
  [150, 80, 20],
  [240, 60, 44],
  [310, 80, 30],
] as const;
const PERIOD = 400;
const PLAYHEAD = 120;
const LANE_W = PERIOD * 4;

function LaneNotes({ fill }: { fill: string }) {
  return (
    <svg width={LANE_W} height="80" viewBox={`0 0 ${LANE_W} 80`} aria-hidden>
      {[0, 1, 2, 3].flatMap((k) => NOTES.map(([x, w, y]) => <rect key={`${k}-${x}`} x={x + k * PERIOD} y={y} width={w} height="10" rx="5" fill={fill} />))}
    </svg>
  );
}

function PitchLaneArt() {
  const scroll = "absolute top-0 left-0 [animation:lane-scroll_8s_linear_infinite]";
  return (
    <div className="relative h-20 w-full overflow-hidden">
      <div className={scroll} style={{ width: LANE_W }}>
        <LaneNotes fill="var(--sm-borderStrong)" />
      </div>
      <div className="absolute inset-y-0 left-0 overflow-hidden" style={{ width: PLAYHEAD }}>
        <div className={scroll} style={{ width: LANE_W }}>
          <LaneNotes fill="var(--sm-accent)" />
        </div>
      </div>
      <span className="absolute inset-y-1 w-0.5 rounded bg-accent/40" style={{ left: PLAYHEAD - 1 }} />
      <span
        className="absolute top-0 size-3 rounded-full bg-accent shadow-[0_0_0_5px_color-mix(in_oklab,var(--sm-accent)_20%,transparent)] [animation:lane-dot_8s_linear_infinite]"
        style={{ left: PLAYHEAD - 6 }}
      />
    </div>
  );
}

/* ---------- lyrics: the sung colour sweeps across the line ---------- */

function LyricsArt() {
  const line = "Tu jo paas ho";
  return (
    <div className="w-full text-[1.75rem] leading-tight font-bold tracking-[-0.02em]">
      <p className="relative w-fit whitespace-nowrap">
        <span className="text-faint/80">{line}</span>
        <span className="absolute inset-0 text-accent [animation:lyric-sweep_5s_linear_infinite]">{line}</span>
      </p>
      <p className="mt-1 text-faint/55">sab kuch haseen</p>
    </div>
  );
}

/* ---------- create: one thought in, lyric lines out ---------- */

function CreateArt() {
  return (
    <div className="flex w-full flex-col gap-3">
      <p className="flex w-fit items-center gap-2 rounded-full bg-bg px-4 py-2 text-[15px] font-medium shadow-card">
        <Feather className="size-4 text-accent" aria-hidden /> rain on a Sunday
      </p>
      {[78, 62, 70].map((w, i) => (
        <span
          key={w}
          className="h-2.5 rounded-full opacity-0 [animation:line-in_6s_ease-out_infinite]"
          style={{ width: `${w}%`, background: i === 1 ? "var(--sm-accent2)" : "var(--sm-accent)", animationDelay: `${0.8 + i * 0.6}s` }}
        />
      ))}
    </div>
  );
}

/* ---------- duet: two parts take turns ---------- */

function wavePath(amp: number, width: number) {
  let d = `M0 30 Q60 ${30 - amp} 120 30`;
  for (let x = 240; x <= width; x += 120) d += ` T${x} 30`;
  return d;
}

function DuetArt() {
  const parts = [
    { color: partColor.male, delay: "0s" },
    { color: partColor.female, delay: "-3s" },
  ];
  return (
    <div className="w-full space-y-1 overflow-hidden">
      {parts.map((p) => (
        <div key={p.color} className="h-[60px] [animation:duet-turn_6s_ease-in-out_infinite]" style={{ animationDelay: p.delay }}>
          <div className="w-[1440px] [animation:wave-slide_5s_linear_infinite]">
            <svg width="1440" height="60" viewBox="0 0 1440 60" aria-hidden>
              <path d={wavePath(22, 1440)} fill="none" stroke={p.color} strokeWidth="3" strokeLinecap="round" />
            </svg>
          </div>
        </div>
      ))}
    </div>
  );
}

/* ---------- score: the ring fills to 78 ---------- */

function ScoreArt() {
  const chips = [
    { label: "great", color: verdictColor.great },
    { label: "late", color: verdictColor.late },
    { label: "sharp", color: verdictColor.sharp },
  ];
  return (
    <div className="flex items-center gap-6">
      <div className="relative size-28">
        <svg viewBox="0 0 100 100" className="size-full -rotate-90" aria-hidden>
          <circle cx="50" cy="50" r="44" fill="none" stroke="var(--sm-border)" strokeWidth="8" />
          <circle
            cx="50"
            cy="50"
            r="44"
            fill="none"
            stroke="var(--sm-accent)"
            strokeWidth="8"
            strokeLinecap="round"
            strokeDasharray="276.5"
            className="[animation:ring-fill_5s_ease-in-out_infinite]"
          />
        </svg>
        <span className="absolute inset-0 grid place-items-center text-3xl font-bold tabular-nums">78</span>
      </div>
      <ul className="space-y-2 text-sm font-semibold">
        {chips.map((c) => (
          <li key={c.label} className="flex items-center gap-2" style={{ color: c.color }}>
            <span className="size-2 rounded-full" style={{ background: c.color }} />
            {c.label}
          </li>
        ))}
      </ul>
    </div>
  );
}

/* ---------- languages: the word "song" in turn ---------- */

const SONG_WORDS = ["गाना", "Song", "ਗੀਤ", "பாடல்", "گانا"];

function LanguagesArt() {
  return (
    <div className="relative h-14 w-full">
      {SONG_WORDS.map((w, i) => (
        <span
          key={w}
          lang={["hi", "en", "pa", "ta", "ur"][i]}
          className="absolute inset-0 flex items-center text-5xl font-bold text-accent opacity-0 [animation:word-swap_10s_ease-in-out_infinite]"
          style={{ animationDelay: `${i * 2}s` }}
        >
          {w}
        </span>
      ))}
    </div>
  );
}

/* ---------- the tiles ---------- */

type Tile = { href: string; icon: LucideIcon; title: string; line: string; art: ReactNode; wide?: boolean };

const TILES: Tile[] = [
  {
    href: "/app/search",
    icon: SITE_WITHOUT_SEARCH ? Mic : Search,
    title: SITE_WITHOUT_SEARCH ? "Sing a song" : "Sing any song",
    line: "A line follows your voice.",
    art: <PitchLaneArt />,
    wide: true,
  },
  { href: "/app/search", icon: Type, title: "Word by word", line: "Lyrics light up as you sing.", art: <LyricsArt /> },
  {
    href: "/app/create",
    icon: Feather,
    title: "Make your own",
    line: SITE_WITHOUT_OWN_VOICE ? "One thought becomes a song." : "Sung in your own voice, if you like.",
    art: <CreateArt />,
  },
  { href: "/app/voice-test", icon: AudioLines, title: "Fits your voice", line: "A short test finds your notes.", art: <RangeKeyboard />, wide: true },
  { href: "/app/search", icon: Users, title: "Duets", line: "His part, her part, or both.", art: <DuetArt /> },
  { href: "/app/coach", icon: Gauge, title: "A score per line", line: "And what to fix next.", art: <ScoreArt /> },
  { href: "/app/create", icon: Languages, title: "Your language", line: "Hindi, English, Tamil and more.", art: <LanguagesArt /> },
];

export function FeatureTiles() {
  return (
    <section className="mx-auto max-w-6xl px-4 pb-20 sm:px-6" aria-labelledby="features-title">
      <h2 id="features-title" className="sr-only">
        What SongMate does
      </h2>
      <div className="motion-always grid gap-4 md:grid-cols-2 lg:grid-cols-3">
        {TILES.map(({ href, icon: Icon, title, line, art, wide }) => (
          <Link
            key={title}
            href={href}
            className={cx("group flex flex-col overflow-hidden rounded-[24px] bg-card p-6 transition-colors hover:bg-card-hover sm:p-7", wide && "md:col-span-2", "md:last:col-span-2 lg:last:col-span-1")}
          >
            <div className="flex min-h-36 items-center" aria-hidden>
              <div className="w-full">{art}</div>
            </div>
            <h3 className="mt-6 flex items-center gap-2.5 text-xl font-bold tracking-[-0.02em]">
              <Icon className="size-5 text-accent" aria-hidden />
              {title}
            </h3>
            <p className="mt-1 text-[15px] text-muted">{line}</p>
          </Link>
        ))}
      </div>
    </section>
  );
}
