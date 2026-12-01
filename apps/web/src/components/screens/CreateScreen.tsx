"use client";

import { useEffect, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import Link from "next/link";
import { Check, Feather, Loader2, User, Users } from "lucide-react";
import { GENRES, LANGUAGES, MOODS, RHYTHMS, type CreateSongInput, type Genre, type Language, type Mood, type Rhythm } from "@songmate/shared";
import { isOutOfCredits, newIdempotencyKey } from "@/lib/api";
import { createDraft, creditsResetLabel, useAccount } from "@/lib/data";
import { InlineError } from "@/components/ApiState";
import { cap, GENRE_LABEL, RHYTHM_LABEL } from "@/lib/songs";
import { Button, Card, Chip, Notice, PageHeader, cx } from "@/components/ui";
import { c, partColor } from "@/lib/theme";

const PROMPTS = [
  "The first chai of the morning with my best friend before college",
  "Missing home on a rainy night in a new city",
  "Two strangers who keep meeting at the same metro station",
  "Finally believing in myself after a hard year",
];

const STEPS = ["Reading your thoughts…", "Writing lyrics…", "Assigning Male / Female parts…", "Fitting it to your voice…"];
const TEMPOS: { id: CreateSongInput["tempo"]; label: string; bpm: string }[] = [
  { id: "slow", label: "Slow", bpm: "~76 bpm" },
  { id: "medium", label: "Medium", bpm: "~96 bpm" },
  { id: "fast", label: "Fast", bpm: "~118 bpm" },
];

function Field({ label, hint, children }: { label: string; hint?: string; children: React.ReactNode }) {
  return (
    <div>
      <div className="mb-3 flex items-baseline justify-between">
        <h3 className="text-sm font-semibold">{label}</h3>
        {hint && <span className="text-xs text-faint">{hint}</span>}
      </div>
      {children}
    </div>
  );
}

export function CreateScreen() {
  const router = useRouter();
  const account = useAccount();
  const { billing, billingEnabled } = account;
  const profile = account.data?.voiceProfile ?? null;
  const [thoughts, setThoughts] = useState("");
  const [mood, setMood] = useState<Mood>("romantic");
  const [genre, setGenre] = useState<Genre>("pop");
  const [language, setLanguage] = useState<Language>("english");
  const [tempo, setTempo] = useState<CreateSongInput["tempo"]>("medium");
  const [isDuet, setDuet] = useState(true);
  const [rhythm, setRhythm] = useState<Rhythm>("auto");
  const [light, setLight] = useState(false);
  const [busyStep, setBusyStep] = useState<number | null>(null);
  const [error, setError] = useState<unknown>(null);
  const run = useRef(0);
  // Idempotency-Key for POST /api/songs/draft: one per submitted input, so "Retry" (or pressing
  // Generate again) after a failure can't create or pay for a second song. Editing the inputs makes a new one.
  const draftKey = useRef<{ input: string; key: string } | null>(null);

  // Credits come from GET /api/me and only matter while billing is on (otherwise SongMate is free).
  // If /api/me fails we still let people try; the server decides.
  const outOfError = isOutOfCredits(error);
  // A 402 refreshes /api/me (createDraft). If the fresh account says songs can be created again
  // (billing switched off, a top-up, Pro), drop the 402 so Generate isn't stuck until a reload.
  const [seenMe, setSeenMe] = useState(account.data);
  if (account.data !== seenMe) {
    setSeenMe(account.data);
    if (outOfError && account.canCreateSong === true) setError(null);
  }
  const outOfCredits = account.outOfCredits || outOfError;
  const canGenerate = thoughts.trim().length >= 3 && !outOfCredits && busyStep == null;
  const resetAt = creditsResetLabel(billing?.creditsResetAt);

  // The step list is just a progress animation: it advances on a timer and holds on the
  // last step until POST /api/songs/draft answers.
  useEffect(() => {
    if (busyStep == null || busyStep >= STEPS.length - 1) return;
    const t = setTimeout(() => setBusyStep(busyStep + 1), 900);
    return () => clearTimeout(t);
  }, [busyStep]);

  useEffect(() => () => void (run.current += 1), []);

  async function generate() {
    const id = ++run.current;
    setError(null);
    setBusyStep(0);
    const input = { thoughts: thoughts.trim(), mood, genre, language, tempo, isDuet, rhythm, light, ...(profile ? { voiceProfile: profile } : {}) };
    const sig = JSON.stringify(input);
    if (draftKey.current?.input !== sig) draftKey.current = { input: sig, key: newIdempotencyKey() };
    try {
      const song = await createDraft(input, { idempotencyKey: draftKey.current.key });
      if (id !== run.current) return;
      draftKey.current = null;
      router.push(`/app/songs/${song.id}/edit`);
    } catch (err) {
      if (id !== run.current) return;
      setError(err);
      setBusyStep(null);
    }
  }

  if (busyStep != null) {
    return (
      <div className="flex min-h-[60vh] items-center">
        <div className="w-full max-w-md">
          <h2 className="font-display text-2xl font-bold tracking-tight">Writing your song</h2>
          <p className="mt-1 truncate text-sm text-muted">“{thoughts.trim()}”</p>
          <ul className="mt-8 divide-y divide-line border-y border-line">
            {STEPS.map((s, i) => (
              <li key={s} className="flex items-center gap-3 py-3">
                {i < busyStep ? (
                  <Check className="size-5 text-success" />
                ) : i === busyStep ? (
                  <Loader2 className="size-5 animate-spin text-accent" />
                ) : (
                  <span className="size-5 rounded-full border-2 border-line-strong" />
                )}
                <span className={i <= busyStep ? "text-fg" : "text-faint"}>{s}</span>
              </li>
            ))}
          </ul>
        </div>
      </div>
    );
  }

  return (
    <div className="animate-fade-up">
      <PageHeader title="What's on your mind?" sub="A feeling, a memory, a story. Write it the way you'd tell a friend, and we'll turn it into a song." />

      <div className="grid gap-6 lg:grid-cols-[1fr_340px]">
        <div className="space-y-6">
          <Card className="p-5 sm:p-6">
            <label htmlFor="thoughts" className="sr-only">
              Your thoughts
            </label>
            <textarea
              id="thoughts"
              value={thoughts}
              onChange={(e) => setThoughts(e.target.value.slice(0, 400))}
              rows={6}
              placeholder="e.g. We met on a rainy evening in Mumbai and I can't stop thinking about it…"
              className="w-full resize-none bg-transparent font-display text-xl leading-relaxed placeholder:text-faint focus:outline-none sm:text-2xl"
            />
            <div className="mt-3 flex flex-wrap items-center justify-between gap-3 border-t border-line pt-4">
              <div className="scrollbar-none -mx-1 flex gap-2 overflow-x-auto px-1">
                {PROMPTS.map((p) => (
                  <button
                    key={p}
                    type="button"
                    onClick={() => setThoughts(p)}
                    className="shrink-0 rounded-md border border-line px-2.5 py-1.5 text-xs text-muted transition-colors duration-150 hover:border-line-strong hover:text-fg"
                  >
                    {p.length > 34 ? `${p.slice(0, 34)}…` : p}
                  </button>
                ))}
              </div>
              <span className="font-mono text-xs text-faint tabular-nums">{thoughts.length}/400</span>
            </div>
          </Card>

          <div className="space-y-7 px-1">
            <Field label="Mood">
              <div className="flex flex-wrap gap-2">
                {MOODS.map((m) => (
                  <Chip key={m} active={mood === m} onClick={() => setMood(m)} color={c.accent}>
                    {cap(m)}
                  </Chip>
                ))}
              </div>
            </Field>
            <Field label="Genre">
              <div className="flex flex-wrap gap-2">
                {GENRES.map((g) => (
                  <Chip key={g} active={genre === g} onClick={() => setGenre(g)} color={c.accent}>
                    {GENRE_LABEL[g]}
                  </Chip>
                ))}
              </div>
            </Field>
            <Field label="Rhythm" hint={rhythm === "auto" ? "Ghazals get a dadra or keherwa taal" : RHYTHM_LABEL[rhythm].beat}>
              <div className="flex flex-wrap gap-2">
                {RHYTHMS.map((r) => (
                  <Chip key={r} active={rhythm === r} onClick={() => setRhythm(r)} color={c.accent} title={RHYTHM_LABEL[r].beat}>
                    {RHYTHM_LABEL[r].label}
                    {r !== "auto" && <span className="font-mono text-[10px] text-faint tabular-nums">{RHYTHM_LABEL[r].beat}</span>}
                  </Chip>
                ))}
              </div>
            </Field>
            <Field label="Feel">
              <button
                type="button"
                role="switch"
                aria-checked={light}
                onClick={() => setLight(!light)}
                className={cx(
                  "flex w-full items-center gap-3 rounded-lg border p-3.5 text-left transition-colors duration-150 sm:max-w-md",
                  light ? "border-accent bg-card" : "border-line bg-elevated hover:border-line-strong",
                )}
              >
                <Feather className={cx("size-4 shrink-0", light ? "text-accent" : "text-faint")} />
                <span className="flex-1">
                  <span className="block text-sm font-semibold">Light &amp; soft</span>
                  <span className="block text-xs text-muted">Gentle vocals, a few instruments, little percussion. Works with any genre.</span>
                </span>
                <span className={cx("relative h-5 w-9 shrink-0 rounded-full transition-colors duration-150", light ? "bg-accent" : "bg-line-strong")}>
                  <span className={cx("absolute top-0.5 size-4 rounded-full bg-white shadow transition-transform duration-150", light ? "translate-x-4" : "translate-x-0.5")} />
                </span>
              </button>
            </Field>
            <div className="grid gap-7 sm:grid-cols-2">
              <Field label="Language">
                <div className="flex flex-wrap gap-2">
                  {LANGUAGES.map((l) => (
                    <Chip key={l} active={language === l} onClick={() => setLanguage(l)} color={c.accent}>
                      {cap(l)}
                    </Chip>
                  ))}
                </div>
              </Field>
              <Field label="Tempo">
                <div className="grid grid-cols-3 gap-1 rounded-lg border border-line bg-elevated p-1">
                  {TEMPOS.map((t) => (
                    <button
                      key={t.id}
                      type="button"
                      onClick={() => setTempo(t.id)}
                      aria-pressed={tempo === t.id}
                      className={cx("rounded-md py-2 text-sm transition-colors duration-150", tempo === t.id ? "bg-card font-semibold text-fg shadow-card" : "text-muted hover:text-fg")}
                    >
                      {t.label}
                      <span className="block font-mono text-[10px] text-faint tabular-nums">{t.bpm}</span>
                    </button>
                  ))}
                </div>
              </Field>
            </div>
          </div>
        </div>

        <div className="space-y-4 lg:sticky lg:top-10 lg:self-start">
          <Card className="divide-y divide-line">
            <div className="p-5">
            <h3 className="mb-3 text-sm font-semibold">Song type</h3>
            <div className="grid grid-cols-2 gap-2">
              {[
                { v: true, label: "Duet", sub: "Male + Female parts", icon: Users },
                { v: false, label: "Solo", sub: "One voice", icon: User },
              ].map(({ v, label, sub, icon: Icon }) => (
                <button
                  key={label}
                  type="button"
                  aria-pressed={isDuet === v}
                  onClick={() => setDuet(v)}
                  className={cx(
                    "rounded-lg border p-3.5 text-left transition-colors duration-150",
                    isDuet === v ? "border-accent bg-card" : "border-line bg-elevated hover:border-line-strong",
                  )}
                >
                  <p className="flex items-center gap-2 font-semibold">
                    <Icon className={cx("size-4", isDuet === v ? "text-accent" : "text-faint")} /> {label}
                  </p>
                  <p className="text-xs text-muted">{sub}</p>
                </button>
              ))}
            </div>
            {isDuet && (
              <div className="mt-4 flex items-center gap-3 text-xs text-muted">
                <span className="flex items-center gap-1.5">
                  <span className="size-2 rounded-full" style={{ background: partColor.male }} /> Male
                </span>
                <span className="flex items-center gap-1.5">
                  <span className="size-2 rounded-full" style={{ background: partColor.female }} /> Female
                </span>
                <span className="flex items-center gap-1.5">
                  <span className="size-2 rounded-full" style={{ background: partColor.both }} /> Both
                </span>
              </div>
            )}
            </div>

            <div className="p-5">
            <p className="text-sm text-muted">
              {profile ? (
                <>Your key will be fitted to your voice profile, so the melody sits in your comfortable range.</>
              ) : (
                <>
                  <Link href="/app/voice-test" className="font-semibold text-accent hover:underline">
                    Take the voice test
                  </Link>{" "}
                  so songs are written in your key.
                </>
              )}
            </p>
            <Button size="lg" className="mt-4 w-full" disabled={!canGenerate} onClick={() => void generate()}>
              Generate lyrics
            </Button>
            {billingEnabled && billing && !outOfCredits && (
              <p className="mt-3 text-center text-xs text-faint">
                {billing.unlimited
                  ? "Unlimited songs on Pro"
                  : `Uses ${billing.songCost} of your ${billing.songCredits} free song credit${billing.songCredits === 1 ? "" : "s"}`}
              </p>
            )}
            </div>
          </Card>
          {error != null && !outOfError && <InlineError error={error} onRetry={canGenerate ? generate : undefined} />}
          {outOfCredits && (
            <Notice tone="warn">
              You&apos;ve used today&apos;s free songs. {resetAt ? <>New ones arrive {resetAt}.</> : <>New ones arrive tomorrow.</>}{" "}
              {billingEnabled && (
                <Link href="/app/settings" className="font-semibold text-accent hover:underline">
                  See your credits
                </Link>
              )}
            </Notice>
          )}
          {thoughts.trim().length > 0 && thoughts.trim().length < 3 && <p className="text-center text-xs text-faint">Tell us a little more (3+ characters).</p>}
        </div>
      </div>
    </div>
  );
}
