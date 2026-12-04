import type { Metadata } from "next";
import Link from "next/link";
import { Feather, Mic, Search } from "lucide-react";
import { Logo } from "@/components/brand";
import { ThemeToggle } from "@/components/ThemeToggle";
import { Card, LinkButton } from "@/components/ui";
import { partColor, verdictColor } from "@/lib/theme";
import { SITE_WITHOUT_OWN_VOICE, SITE_WITHOUT_SEARCH } from "@/components/catalog/available";
import { PartDot, StudioShot } from "@/components/landing/StudioShot";
import { RangeKeyboard } from "@/components/landing/RangeKeyboard";
import { InstallCard } from "@/components/pwa/InstallApp";

/** What the page says about singing: only with song search does it offer any song. */
const SING = SITE_WITHOUT_SEARCH
  ? {
      icon: Mic,
      title: "Sing a song",
      body: "Pick a song, then pick your part.",
      action: "Sing a song",
      headline: "Sing a song. Or make one of your own.",
      intro: "Pick a song and sing along, or turn a thought into a new one.",
      metaTitle: "SongMate · Sing a song, or make your own",
      metaDescription: "Sing along while your pitch is tracked, or turn a thought into a song of your own.",
    }
  : {
      icon: Search,
      title: "Sing any song",
      body: "Search by song or singer, then pick your part.",
      action: "Find a song",
      headline: "Sing any song. Or make one in your own voice.",
      intro: "Find a song you love and sing along, or turn a thought into a new one.",
      metaTitle: "SongMate · Sing any song, or make your own",
      metaDescription: "Search any song and sing along while your pitch is tracked, or turn a thought into a song sung in your own voice.",
    };

export const metadata: Metadata = {
  title: { absolute: SING.metaTitle },
  description: SING.metaDescription,
};

type PartKey = keyof typeof partColor;
type Verdict = keyof typeof verdictColor;

const WAYS = [
  {
    icon: SING.icon,
    title: SING.title,
    body: SING.body,
    points: ["The male part, the female part or both", "Lyrics scroll while a line follows your pitch", "Get a score when you finish"],
    href: "/app/search",
    action: SING.action,
  },
  {
    icon: Feather,
    title: "Make your own song",
    body: "Tell us a thought or a feeling. A sentence is enough.",
    points: ["Pick lyrics written for you, or write your own", "Hindi, English, Punjabi, Urdu, Tamil and more", SITE_WITHOUT_OWN_VOICE ? "Solo songs and duets" : "Have it sung in your own voice, if you want"],
    href: "/app/create",
    action: "Create a song",
  },
];

/** A made-up take that shows what feedback looks like (overall = 60% pitch + 25% timing + 15% stability, as in scoring.ts). */
const FEEDBACK: { line: string; part: PartKey; score: number; verdict: Verdict; note: string }[] = [
  { line: "Tu jo paas ho, sab kuch haseen", part: "both", score: 92, verdict: "great", note: "On pitch and on time. Keep it as it is." },
  { line: "Every moment feels like a dream", part: "female", score: 71, verdict: "sharp", note: "You push on “dream”. Let the note settle." },
  { line: "Saath chalein hum, door kahin", part: "both", score: 64, verdict: "late", note: "Breathe in one beat before the line." },
  { line: "Hold my hand through the night", part: "female", score: 58, verdict: "flat", note: "The long note drops. Give it more breath." },
];

const h2 = "text-3xl leading-[1.1] font-bold tracking-[-0.03em] text-balance sm:text-[2.75rem]";
const footLink = "inline-flex min-h-11 items-center rounded-lg transition-colors hover:text-fg";

export default function LandingPage() {
  return (
    <div className="overflow-x-clip">
      <header className="mx-auto flex max-w-6xl items-center justify-between gap-2 px-4 py-4 sm:gap-4 sm:px-6">
        <Logo />
        <nav className="flex items-center gap-1 sm:gap-2" aria-label="Main">
          <Link href="/signin" className={`px-2 text-sm whitespace-nowrap text-muted sm:px-3 ${footLink}`}>
            Sign in
          </Link>
          <ThemeToggle className="max-[359px]:hidden" />
          <LinkButton href="/app" variant="secondary" className="ml-1 !px-3 !text-sm sm:!px-4">
            Open app
          </LinkButton>
        </nav>
      </header>

      <main>
        <section className="mx-auto grid max-w-6xl grid-cols-1 items-center gap-12 px-4 pt-10 pb-14 sm:px-6 lg:grid-cols-[minmax(0,1fr)_minmax(0,1.05fr)] lg:gap-16 lg:pt-16 lg:pb-20">
          <div>
            <h1 className="text-[2.75rem] leading-[1.02] font-bold tracking-[-0.04em] text-balance sm:text-6xl lg:text-[4.25rem]">
              {SING.headline}
            </h1>
            <p className="mt-6 max-w-md text-lg leading-relaxed text-muted">{SING.intro} SongMate listens and helps you improve.</p>
            <div className="mt-8 flex flex-wrap gap-3">
              <LinkButton href="/app/search" size="lg">
                <SING.icon className="size-5" aria-hidden /> {SING.action}
              </LinkButton>
              <LinkButton href="/app/create" size="lg" variant="secondary">
                Create a song
              </LinkButton>
            </div>
            <p className="mt-6 text-sm text-muted">Free. Works in your browser, or save it to your phone as an app.</p>
            <InstallCard className="mt-6 max-w-md" />
          </div>

          <StudioShot />
        </section>

        <section className="mx-auto max-w-6xl px-4 py-16 sm:px-6" aria-label="What you can do">
          <div className="grid gap-4 md:grid-cols-2">
            {WAYS.map(({ icon: Icon, title, body, points, href, action }) => (
              <Card key={title} className="flex flex-col items-start p-6 sm:p-9">
                <Icon className="size-7 text-accent" aria-hidden />
                <h2 className="mt-5 text-2xl font-bold tracking-[-0.03em] sm:text-3xl">{title}</h2>
                <p className="mt-2 text-lg text-muted">{body}</p>
                <ul className="mt-6 mb-8 space-y-2.5">
                  {points.map((p) => (
                    <li key={p} className="flex gap-3">
                      <span className="mt-2.5 size-1.5 shrink-0 rounded-full bg-accent" aria-hidden />
                      {p}
                    </li>
                  ))}
                </ul>
                <LinkButton href={href} variant="secondary" className="mt-auto">
                  {action}
                </LinkButton>
              </Card>
            ))}
          </div>
        </section>

        <section id="voice" className="mx-auto grid max-w-6xl grid-cols-1 scroll-mt-8 items-center gap-10 px-4 py-16 sm:px-6 lg:grid-cols-[5fr_7fr] lg:gap-20">
          <div>
            <h2 className={h2}>Fits your voice</h2>
            <p className="mt-4 text-lg leading-relaxed text-muted">
              A short voice test finds the notes you can sing. SongMate uses it to suggest the right part and key, and you can always change the key yourself.
            </p>
            <LinkButton href="/app/voice-test" variant="secondary" className="mt-6">
              Take the voice test
            </LinkButton>
          </div>
          <div>
            <RangeKeyboard />
            <div className="mt-4 flex flex-wrap gap-x-6 gap-y-2 text-sm text-muted">
              <span className="inline-flex items-center gap-2">
                <span className="size-3 rounded-full bg-[var(--sm-key-comfort-b)]" aria-hidden /> Comfortable
              </span>
              <span className="inline-flex items-center gap-2">
                <span className="size-3 rounded-full border border-line-strong bg-[var(--sm-key-range)]" aria-hidden /> Within reach
              </span>
            </div>
          </div>
        </section>

        <section id="coach" className="mx-auto max-w-6xl scroll-mt-8 px-4 py-16 sm:px-6">
          <h2 className={h2}>Feedback on every line</h2>
          <p className="mt-4 max-w-xl text-lg leading-relaxed text-muted">See which lines landed and what to change. Then loop the hard ones, slowed down, until they stick.</p>

          <Card className="mt-8 overflow-hidden">
            <div className="flex items-center justify-between gap-6 px-5 pt-5 pb-3 sm:px-7">
              <p className="min-w-0">
                <span className="block text-lg font-bold tracking-tight">Saath Chalein</span>
                <span className="block text-sm text-muted tabular-nums">An example take: pitch 74, timing 86, stability 81</span>
              </p>
              <p className="shrink-0 text-right">
                <span className="block text-4xl font-bold tracking-tight tabular-nums">78</span>
                <span className="block text-sm text-muted">overall</span>
              </p>
            </div>
            <ul className="divide-y divide-line">
              {FEEDBACK.map((f) => (
                <li key={f.line} className="grid gap-x-8 gap-y-1 px-5 py-4 sm:px-7 lg:grid-cols-[minmax(0,1fr)_8rem_minmax(0,1fr)] lg:items-center">
                  <p className="flex items-center gap-3 font-semibold">
                    <PartDot part={f.part} />
                    <span className="min-w-0">{f.line}</span>
                  </p>
                  <p className="flex gap-2 text-sm tabular-nums">
                    <span className="font-semibold capitalize" style={{ color: verdictColor[f.verdict] }}>
                      {f.verdict}
                    </span>
                    <span className="text-muted">{f.score}%</span>
                  </p>
                  <p className="text-[15px] text-muted">{f.note}</p>
                </li>
              ))}
            </ul>
          </Card>
        </section>

        <section className="mx-auto max-w-6xl px-4 py-16 sm:px-6">
          <h2 className={h2}>Your voice stays yours</h2>
          <p className="mt-4 max-w-2xl text-lg leading-relaxed text-muted">
            The voice test records you only if you agree. We use that recording for coaching, and to sing songs in your own voice only when you choose that for a song. Delete it
            anytime from your profile.
          </p>
        </section>

        <section className="mx-auto max-w-6xl px-4 pt-8 pb-24 sm:px-6">
          <Card className="px-6 py-14 text-center sm:py-20">
            <h2 className={h2}>What will you sing first?</h2>
            <p className="mt-4 text-lg text-muted">Free while we&apos;re in early access.</p>
            <div className="mt-8 flex flex-wrap justify-center gap-3">
              <LinkButton href="/app/search" size="lg">
                {SING.action}
              </LinkButton>
              <LinkButton href="/app/create" size="lg" variant="secondary">
                Create a song
              </LinkButton>
            </div>
          </Card>
        </section>
      </main>

      <footer className="mx-auto flex max-w-6xl flex-col gap-2 px-4 pb-8 text-sm text-muted sm:flex-row sm:items-center sm:justify-between sm:px-6">
        <Logo />
        <nav className="flex gap-6" aria-label="Footer">
          <Link href="/app" className={footLink}>
            App
          </Link>
          <Link href="/app/coach" className={footLink}>
            Daily practice
          </Link>
          <Link href="/signin" className={footLink}>
            Sign in
          </Link>
        </nav>
      </footer>
    </div>
  );
}
