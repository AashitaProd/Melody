import type { ReactNode } from "react";
import Link from "next/link";
import { ArrowRight } from "lucide-react";
import { CreateArt, LyricsArt, PitchLaneArt } from "@/components/site/art";
import { cx } from "@/components/ui";
import { SITE_WITHOUT_OWN_VOICE, SITE_WITHOUT_SEARCH } from "@/components/catalog/available";
import { RangeKeyboard } from "./RangeKeyboard";

/*
 * Below the hero: the three things SongMate does, one calm row each (drawing on one side, a title and
 * one line on the other, alternating on wide screens), then the smaller features as a single quiet line.
 * The owner found the earlier seven-tile grid cluttered, so keep this to three rows.
 */

type Row = { href: string; title: string; line: string; art: ReactNode };

const ROWS: Row[] = [
  {
    href: "/app/search",
    title: SITE_WITHOUT_SEARCH ? "Sing a song" : "Sing any song",
    line: "A line follows your voice, and the words light up as you sing.",
    art: (
      <div className="space-y-8">
        <PitchLaneArt />
        <LyricsArt />
      </div>
    ),
  },
  {
    href: "/app/create",
    title: "Make your own",
    line: SITE_WITHOUT_OWN_VOICE ? "One thought becomes a song." : "One thought becomes a song, sung in your own voice if you like.",
    art: <CreateArt />,
  },
  {
    href: "/app/voice-test",
    title: "Fits your voice",
    line: "A short test finds the notes that suit you.",
    art: <RangeKeyboard />,
  },
];

const ALSO = [
  { href: "/app/search", label: "Duets" },
  { href: "/app/coach", label: "A score for every line" },
  { href: "/app/create", label: "Hindi, English, Tamil and more" },
];

export function FeatureTiles() {
  return (
    <section className="mx-auto max-w-5xl px-6 pb-24 sm:pb-32" aria-labelledby="features-title">
      <h2 id="features-title" className="sr-only">
        What SongMate does
      </h2>

      <div className="motion-always space-y-20 sm:space-y-28">
        {ROWS.map(({ href, title, line, art }, i) => (
          <Link key={title} href={href} className="group grid items-center gap-8 md:grid-cols-2 md:gap-16">
            <div className={cx("w-full", i % 2 === 1 && "md:order-2")} aria-hidden>
              {art}
            </div>
            <div>
              <h3 className="flex items-center gap-2 text-3xl font-bold tracking-[-0.03em] sm:text-4xl">
                {title}
                <ArrowRight
                  className="size-6 text-accent opacity-0 transition-all group-hover:translate-x-1 group-hover:opacity-100 group-focus-visible:opacity-100"
                  aria-hidden
                />
              </h3>
              <p className="mt-3 max-w-sm text-lg text-muted">{line}</p>
            </div>
          </Link>
        ))}
      </div>

      <p className="mt-24 flex flex-col items-center justify-center gap-x-3 gap-y-2 text-center text-muted sm:mt-32 sm:flex-row">
        {ALSO.map(({ href, label }, i) => (
          <span key={label} className="flex items-center gap-3">
            {i > 0 && <span className="hidden size-1 rounded-full bg-accent sm:block" aria-hidden />}
            <Link href={href} className="transition-colors hover:text-fg">
              {label}
            </Link>
          </span>
        ))}
      </p>
    </section>
  );
}
