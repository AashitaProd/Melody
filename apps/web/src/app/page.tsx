import type { Metadata } from "next";
import type { ReactNode } from "react";
import Link from "next/link";
import { ArrowRight } from "lucide-react";
import { Logo } from "@/components/brand";
import { ThemeToggle } from "@/components/ThemeToggle";
import { LinkButton } from "@/components/ui";
import { partColor, verdictColor } from "@/lib/theme";
import { PartDot, StudioShot } from "@/components/landing/StudioShot";
import { RangeKeyboard } from "@/components/landing/RangeKeyboard";

export const metadata: Metadata = {
  title: { absolute: "SongMate · Turn your thoughts into a song" },
  description: "Write a song from a feeling, sing it as a duet with an AI partner, and get better every day with a pitch coach that listens.",
};

type PartKey = keyof typeof partColor;
type Verdict = keyof typeof verdictColor;

const STEPS: { label: string; title: string; body: string; detail: ReactNode }[] = [
  {
    label: "Step 1 · write",
    title: "Say what's on your mind",
    body: "Type a thought or a feeling, then pick a mood, a genre and a language. A sentence is enough.",
    detail: (
      <>
        <span className="text-fg">&ldquo;missing home on a rainy evening&rdquo;</span>
        <span className="mt-1 block text-faint">wistful · Bollywood · Hinglish</span>
      </>
    ),
  },
  {
    label: "Step 2 · generate",
    title: "Get a finished song",
    body: "SongMate writes the lyrics, splits them into duet parts and composes the melody and backing track in your key.",
    detail: (
      <>
        <span className="text-fg">Saath Chalein</span>
        <span className="mt-1 block text-faint">G major · 92 bpm · 3:10 · 12 lines</span>
      </>
    ),
  },
  {
    label: "Step 3 · sing",
    title: "Sing the duet with an AI partner",
    body: "Choose the male part, the female part or both. Your partner sings the rest while the lyrics scroll and a pitch line follows your voice.",
    detail: (
      <span className="flex flex-wrap gap-x-4 gap-y-1">
        {(["male", "female", "both"] as const).map((p) => (
          <span key={p} className="inline-flex items-center gap-1.5">
            <PartDot part={p} /> {p}
          </span>
        ))}
      </span>
    ),
  },
  {
    label: "Step 4 · coach",
    title: "Get coached on every take",
    body: "Each take gets a score, a verdict for every line and a short practice plan built around the spots you found hard.",
    detail: (
      <>
        <span className="text-fg">overall = pitch 60% + timing 25% + stability 15%</span>
        <span className="mt-1 block text-faint">on pitch within ±50 cents</span>
      </>
    ),
  },
];

const FEEDBACK: { line: string; part: PartKey; score: number; verdict: Verdict; measure: string; note: string }[] = [
  { line: "Tu jo paas ho, sab kuch haseen", part: "both", score: 92, verdict: "great", measure: "+4¢", note: "On pitch and on time. Keep this one as it is." },
  { line: "Every moment feels like a dream", part: "female", score: 71, verdict: "sharp", measure: "+38¢", note: "You push on “dream”. Relax your throat and let the note settle." },
  { line: "Saath chalein hum, door kahin", part: "both", score: 64, verdict: "late", measure: "420 ms", note: "Breathe in one beat before the line so the first word lands on time." },
  { line: "Hold my hand through the night", part: "female", score: 58, verdict: "flat", measure: "−34¢", note: "The long note drops. Support it with more breath and think up as you hold." },
];

export default function LandingPage() {
  return (
    <div className="overflow-x-clip">
      <header className="mx-auto flex max-w-6xl items-center justify-between gap-4 px-4 py-5 sm:px-6">
        <Logo />
        <nav className="flex items-center gap-1 sm:gap-5" aria-label="Main">
          <a href="#how" className="hidden text-sm text-muted transition-colors hover:text-fg md:block">
            How it works
          </a>
          <a href="#voice" className="hidden text-sm text-muted transition-colors hover:text-fg md:block">
            Your voice
          </a>
          <a href="#coach" className="hidden text-sm text-muted transition-colors hover:text-fg md:block">
            Coaching
          </a>
          <Link href="/signin" className="px-2 text-sm text-muted transition-colors hover:text-fg">
            Sign in
          </Link>
          <ThemeToggle />
          <LinkButton href="/app" size="sm" className="ml-1">
            Open app
          </LinkButton>
        </nav>
      </header>

      <main>
        {/* Hero */}
        <section className="mx-auto grid max-w-6xl items-center gap-12 px-4 pt-10 pb-20 sm:px-6 lg:grid-cols-[1fr_1.05fr] lg:gap-16 lg:pt-20 lg:pb-28">
          <div>
            <h1 className="font-display text-[2.6rem] leading-[1.02] font-bold tracking-tight text-balance sm:text-6xl lg:text-[4.25rem]">
              Turn your thoughts into a song, then sing it as a duet.
            </h1>
            <p className="mt-6 max-w-md text-lg leading-relaxed text-muted">
              Type a feeling. SongMate writes the song, sings the other part with you, and scores your pitch and timing against your own vocal range.
            </p>
            <div className="mt-9 flex flex-wrap items-center gap-x-6 gap-y-4">
              <LinkButton href="/app/create" size="lg">
                Write my first song
              </LinkButton>
              <Link href="/app/voice-test" className="group inline-flex items-center gap-1.5 text-sm font-medium text-fg transition-colors hover:text-accent">
                Find my vocal range first
                <ArrowRight className="size-4 transition-transform group-hover:translate-x-0.5" />
              </Link>
            </div>
            <p className="mt-8 text-sm text-faint">Works in your browser. Free, no download.</p>
          </div>

          <StudioShot />
        </section>

        {/* How it works */}
        <section id="how" className="mx-auto max-w-6xl scroll-mt-8 px-4 py-20 sm:px-6">
          <div className="grid gap-4 md:grid-cols-[1fr_1.4fr] md:items-end">
            <h2 className="font-display text-3xl font-bold tracking-tight sm:text-4xl">From a feeling to a finished duet</h2>
            <p className="max-w-md text-muted md:justify-self-end">Four steps, all in the browser: your mic, the backing track and the pitch analysis.</p>
          </div>
          <ol className="mt-12 border-b border-line">
            {STEPS.map((s) => (
              <li key={s.label} className="grid gap-3 border-t border-line py-8 md:grid-cols-[10rem_1fr_16rem] md:gap-10">
                <p className="font-mono text-xs text-muted md:pt-1.5">{s.label}</p>
                <div>
                  <h3 className="font-display text-xl font-semibold tracking-tight sm:text-2xl">{s.title}</h3>
                  <p className="mt-2 max-w-xl leading-relaxed text-muted">{s.body}</p>
                </div>
                <div className="font-mono text-xs leading-relaxed text-muted md:pt-1.5">{s.detail}</div>
              </li>
            ))}
          </ol>
        </section>

        {/* Knows your voice */}
        <section id="voice" className="mx-auto grid max-w-6xl scroll-mt-8 gap-12 px-4 py-20 sm:px-6 lg:grid-cols-[5fr_7fr] lg:gap-20">
          <div>
            <h2 className="font-display text-3xl font-bold tracking-tight sm:text-4xl">Knows your voice</h2>
            <p className="mt-4 leading-relaxed text-muted">
              A two-minute voice test measures the lowest and highest notes you can sing. Every song is moved to sit in the part of your range that feels easy, and you can still
              shift it a semitone at a time.
            </p>
            <dl className="mt-8 divide-y divide-line border-y border-line text-sm">
              <div className="flex items-baseline justify-between py-3">
                <dt className="text-muted">Comfortable</dt>
                <dd className="font-mono tabular-nums">C4 – C5</dd>
              </div>
              <div className="flex items-baseline justify-between py-3">
                <dt className="text-muted">Reachable</dt>
                <dd className="font-mono tabular-nums">A3 – E5</dd>
              </div>
              <div className="flex items-baseline justify-between py-3">
                <dt className="text-muted">Saath Chalein</dt>
                <dd className="font-mono tabular-nums">A major → G major, −2</dd>
              </div>
            </dl>
          </div>

          <div className="lg:pt-2">
            <RangeKeyboard />
            <div className="mt-5 flex flex-wrap gap-x-6 gap-y-2 text-xs text-muted">
              <span className="inline-flex items-center gap-2">
                <span className="size-2.5 rounded-sm bg-[var(--sm-key-comfort-b)]" /> Comfortable, where most of the melody sits
              </span>
              <span className="inline-flex items-center gap-2">
                <span className="size-2.5 rounded-sm bg-[var(--sm-key-range)]" /> Reachable, for the odd high or low note
              </span>
            </div>
          </div>
        </section>

        {/* Coaching */}
        <section id="coach" className="mx-auto max-w-6xl scroll-mt-8 px-4 py-20 sm:px-6">
          <div className="grid gap-4 md:grid-cols-[1fr_1.4fr] md:items-end">
            <h2 className="font-display text-3xl font-bold tracking-tight sm:text-4xl">Feedback on every line</h2>
            <p className="max-w-md text-muted md:justify-self-end">
              Your pitch is read 25 times a second. After each take the coach tells you which lines landed and what to change on the rest.
            </p>
          </div>

          <div className="mt-12 rounded-xl border border-line bg-card">
            <div className="flex flex-wrap items-baseline justify-between gap-x-6 gap-y-2 border-b border-line px-5 py-4">
              <p className="text-sm">
                <span className="font-semibold">Saath Chalein</span> <span className="text-muted">· take 3 · female part</span>
              </p>
              <p className="flex gap-5 font-mono text-xs text-muted tabular-nums">
                <span>
                  overall <span className="text-fg">78</span>
                </span>
                <span>pitch 74</span>
                <span>timing 86</span>
                <span>stability 81</span>
              </p>
            </div>
            <ul className="divide-y divide-line">
              {FEEDBACK.map((f) => (
                <li key={f.line} className="grid gap-x-6 gap-y-1.5 px-5 py-4 sm:grid-cols-[minmax(0,1fr)_9rem] lg:grid-cols-[minmax(0,1fr)_9rem_minmax(0,1.1fr)]">
                  <p className="flex items-center gap-2.5 font-display font-medium">
                    <PartDot part={f.part} />
                    <span className="truncate">{f.line}</span>
                  </p>
                  <p className="flex items-baseline gap-3 font-mono text-xs tabular-nums sm:justify-end lg:justify-start">
                    <span className="font-semibold" style={{ color: verdictColor[f.verdict] }}>
                      {f.verdict}
                    </span>
                    <span className="text-muted">{f.score}%</span>
                    <span className="text-faint">{f.measure}</span>
                  </p>
                  <p className="text-sm text-muted sm:col-span-2 lg:col-span-1">{f.note}</p>
                </li>
              ))}
            </ul>
            <p className="border-t border-line px-5 py-4 text-sm text-muted">
              <span className="text-fg">Today&apos;s practice:</span> loop line 4 at 0.85× for four minutes, then sing it once at full speed.
            </p>
          </div>

          <dl className="mt-16 grid gap-8 text-sm sm:grid-cols-3">
            <div className="border-t border-line pt-4">
              <dt className="font-semibold">Your language</dt>
              <dd className="mt-1 text-muted">Write in English, Hindi, Hinglish or Punjabi, from Bollywood to lo-fi.</dd>
            </div>
            <div className="border-t border-line pt-4">
              <dt className="font-semibold">Loop the hard bits</dt>
              <dd className="mt-1 text-muted">Repeat any line at 0.85× until it sticks, then take it at full speed.</dd>
            </div>
            <div className="border-t border-line pt-4">
              <dt className="font-semibold">Your voice stays yours</dt>
              <dd className="mt-1 text-muted">Voice data is used only for coaching, with your consent, and you can delete it anytime.</dd>
            </div>
          </dl>
        </section>

        {/* Closing CTA */}
        <section className="mx-auto max-w-6xl px-4 pt-12 pb-24 sm:px-6">
          <div className="border-t border-line pt-14">
            <h2 className="max-w-2xl font-display text-3xl font-bold tracking-tight sm:text-5xl">What&apos;s on your mind? Let&apos;s make it a song.</h2>
            <p className="mt-4 max-w-lg text-muted">Free while we&apos;re in early access. Bring headphones and your voice.</p>
            <div className="mt-8 flex flex-wrap items-center gap-x-6 gap-y-4">
              <LinkButton href="/app/create" size="lg">
                Start writing
              </LinkButton>
              <Link href="/app" className="group inline-flex items-center gap-1.5 text-sm font-medium text-fg transition-colors hover:text-accent">
                Explore the app
                <ArrowRight className="size-4 transition-transform group-hover:translate-x-0.5" />
              </Link>
            </div>
          </div>
        </section>
      </main>

      <footer className="border-t border-line">
        <div className="mx-auto flex max-w-6xl flex-col gap-4 px-4 py-8 text-sm text-faint sm:flex-row sm:items-center sm:justify-between sm:px-6">
          <div className="flex items-center gap-4">
            <Logo />
            <p>Made for singers of every level.</p>
          </div>
          <nav className="flex gap-5" aria-label="Footer">
            <Link href="/app" className="transition-colors hover:text-fg">
              App
            </Link>
            <Link href="/app/coach" className="transition-colors hover:text-fg">
              Coach
            </Link>
            <Link href="/signin" className="transition-colors hover:text-fg">
              Sign in
            </Link>
          </nav>
        </div>
      </footer>
    </div>
  );
}
