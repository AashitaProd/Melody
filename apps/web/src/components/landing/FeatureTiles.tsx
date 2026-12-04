import type { ReactNode } from "react";
import Link from "next/link";
import { AudioLines, Feather, Gauge, Languages, Mic, Search, Type, Users, type LucideIcon } from "lucide-react";
import { CreateArt, DuetArt, LanguagesArt, LyricsArt, PitchLaneArt, ScoreArt } from "@/components/site/art";
import { cx } from "@/components/ui";
import { SITE_WITHOUT_OWN_VOICE, SITE_WITHOUT_SEARCH } from "@/components/catalog/available";
import { RangeKeyboard } from "./RangeKeyboard";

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
