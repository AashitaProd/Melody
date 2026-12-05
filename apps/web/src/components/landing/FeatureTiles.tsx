import type { ReactNode } from "react";
import Link from "next/link";
import { ArrowRight } from "lucide-react";
import { CreateArt, LyricsArt, PitchLaneArt } from "@/components/site/art";
import { cx } from "@/components/ui";
import { SITE_WITHOUT_OWN_VOICE, SITE_WITHOUT_SEARCH } from "@/components/catalog/available";
import { RangeKeyboard } from "./RangeKeyboard";

/*
 * Below the hero: the three things SongMate does, each on its own full screen like the hero (a drawing,
 * then a big centred title, one line and a link), on alternating grey and white bands so each reads as
 * a separate page. Then the smaller features as one quiet line. The owner found the earlier seven-tile
 * grid cluttered and asked for this separation, so keep it to three.
 * Make your own sits on grey because its "rain on a Sunday" chip is page-coloured and needs a band behind it.
 */

type Page = { id: string; href: string; title: string; line: string; art: ReactNode; band: boolean };

const PAGES: Page[] = [
  {
    id: "sing",
    href: "/app/search",
    title: SITE_WITHOUT_SEARCH ? "Sing a song" : "Sing any song",
    line: "A line follows your voice, and the words light up as you sing.",
    art: (
      <div className="space-y-10 text-center [&_p]:mx-auto">
        <PitchLaneArt />
        <LyricsArt />
      </div>
    ),
    band: true,
  },
  {
    id: "voice",
    href: "/app/voice-test",
    title: "Fits your voice",
    line: "A short test finds the notes that suit you.",
    art: <RangeKeyboard />,
    band: false,
  },
  {
    id: "create",
    href: "/app/create",
    title: "Make your own",
    line: SITE_WITHOUT_OWN_VOICE ? "One thought becomes a song." : "One thought becomes a song, sung in your own voice if you like.",
    art: (
      <div className="[&>div]:items-center">
        <CreateArt />
      </div>
    ),
    band: true,
  },
];

const ALSO = [
  { href: "/app/search", label: "Duets" },
  { href: "/app/coach", label: "A score for every line" },
  { href: "/app/create", label: "Hindi, English, Tamil and more" },
];

export function FeatureTiles() {
  return (
    <>
      {PAGES.map(({ id, href, title, line, art, band }) => (
        <section
          key={id}
          aria-labelledby={`${id}-title`}
          className={cx("motion-always flex min-h-svh flex-col items-center justify-center px-6 py-24", band && "bg-card")}
        >
          <div className="w-full max-w-xl" aria-hidden>
            {art}
          </div>
          <h2 id={`${id}-title`} className="mt-16 text-center text-[2.5rem] leading-none font-bold tracking-[-0.04em] sm:text-6xl">
            {title}
          </h2>
          <p className="mt-5 max-w-md text-center text-lg text-balance text-muted">{line}</p>
          <Link href={href} className="group mt-8 inline-flex min-h-11 items-center gap-1.5 font-semibold text-accent">
            Try it
            <ArrowRight className="size-4 transition-transform group-hover:translate-x-1" aria-hidden />
          </Link>
        </section>
      ))}

      <p className="flex flex-col items-center justify-center gap-x-3 gap-y-2 px-6 pt-24 pb-16 text-center text-muted sm:flex-row sm:pt-32 sm:pb-20">
        {ALSO.map(({ href, label }, i) => (
          <span key={label} className="flex items-center gap-3">
            {i > 0 && <span className="hidden size-1 rounded-full bg-accent sm:block" aria-hidden />}
            <Link href={href} className="transition-colors hover:text-fg">
              {label}
            </Link>
          </span>
        ))}
      </p>
    </>
  );
}
