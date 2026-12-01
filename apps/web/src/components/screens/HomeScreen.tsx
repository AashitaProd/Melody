"use client";

import Link from "next/link";
import { useMemo, useSyncExternalStore } from "react";
import { ArrowRight, CheckCircle2, Circle, Flame, Mic, Play, Plus, TrendingUp } from "lucide-react";
import { midiToName } from "@songmate/shared";
import { isApiError } from "@/lib/api";
import { useAccount, usePlan, useProgress, useSongs, useTakes } from "@/lib/data";
import { CHOICE_LABEL, formatDate, GENRE_LABEL, songDuration, voiceTypeLabel } from "@/lib/songs";
import { SongCover, EqBars } from "@/components/brand";
import { LineChart } from "@/components/charts";
import { PianoRange } from "@/components/PianoRange";
import { ErrorState, InlineError } from "@/components/ApiState";
import { Badge, Card, LinkButton, SectionTitle, Skeleton, cx } from "@/components/ui";
import { c, partColor } from "@/lib/theme";

const noop = () => () => {};
function greeting() {
  const h = new Date().getHours();
  return h < 5 ? "Late night session" : h < 12 ? "Good morning" : h < 17 ? "Good afternoon" : "Good evening";
}

export function HomeScreen() {
  const account = useAccount();
  const songsQ = useSongs();
  const takesQ = useTakes();
  const profile = account.data?.voiceProfile ?? null;
  // The plan needs a voice profile (the API answers 409 no_voice_profile without one).
  const planQ = usePlan(profile != null);
  const progressQ = useProgress();
  const hello = useSyncExternalStore(noop, greeting, () => "Hello");

  const songs = useMemo(() => songsQ.data ?? [], [songsQ.data]);
  const takes = takesQ.data ?? [];
  const plan = planQ.data ?? [];
  const progress = progressQ.data ?? [];
  const lastTake = takes[0];
  const lastSong = lastTake ? songs.find((s) => s.id === lastTake.songId) : songs.find((s) => s.status === "ready");
  const done = plan.filter((e) => e.done).length;
  const recent = useMemo(() => songs.slice(0, 6), [songs]);
  const accDelta = (progress.at(-1)?.accuracy ?? 0) - (progress[0]?.accuracy ?? 0);
  const noVoice = (account.data != null && !profile) || isApiError(planQ.error, "no_voice_profile");

  if (songsQ.error && account.error) {
    // Nothing loads: most likely the server is down. One clear message beats five.
    return <ErrorState error={songsQ.error} onRetry={() => Promise.all([songsQ.reload(), account.reload(), takesQ.reload(), planQ.reload(), progressQ.reload()])} />;
  }

  return (
    <div className="animate-fade-up space-y-8">
      <div className="flex flex-col gap-5 sm:flex-row sm:items-end sm:justify-between">
        <div>
          <p className="text-sm text-muted">{hello},</p>
          <h1 className="font-display text-3xl font-bold tracking-tight sm:text-4xl">
            {account.loading ? <Skeleton className="inline-block h-9 w-40 align-middle" /> : account.name}
          </h1>
        </div>
        <div className="flex items-center gap-3">
          {account.user && (
            <p className="flex items-center gap-1.5 text-sm text-muted">
              <Flame className="size-4 text-accent3" />
              <span>
                <span className="font-mono font-semibold text-fg tabular-nums">{account.user.streakDays}</span>-day streak
              </span>
            </p>
          )}
          <LinkButton href="/app/create" className="hidden sm:inline-flex">
            <Plus className="size-4" /> New song
          </LinkButton>
        </div>
      </div>

      {account.data && !profile && (
        <Link href="/app/voice-test" className="group flex items-center gap-4 rounded-xl border border-line bg-card px-5 py-4 transition-colors duration-150 hover:border-line-strong hover:bg-card-hover">
          <Mic className="size-5 shrink-0 text-accent" />
          <div className="min-w-0 flex-1">
            <p className="font-semibold">Find your voice in 2 minutes</p>
            <p className="text-sm text-muted">Take the voice test so songs are written in your key and coaching fits your range.</p>
          </div>
          <ArrowRight className="size-5 text-muted transition-colors group-hover:text-fg" />
        </Link>
      )}

      <div className="grid grid-cols-1 gap-5 lg:grid-cols-5">
        {/* Continue singing */}
        {songsQ.loading || (takesQ.loading && !takesQ.error) ? (
          <Skeleton className="h-64 lg:col-span-3" />
        ) : songsQ.error ? (
          <Card className="p-6 lg:col-span-3">
            <InlineError error={songsQ.error} onRetry={songsQ.reload} />
          </Card>
        ) : lastSong ? (
          <Card className="p-6 lg:col-span-3">
            <p className="mb-4 flex items-center gap-2 text-xs text-muted">
              <EqBars className="text-muted" /> Continue singing
            </p>
            <div className="flex items-center gap-5">
              <SongCover song={lastSong} size="lg" className="!size-28 sm:!size-32" />
              <div className="min-w-0">
                <h3 className="font-display line-clamp-2 text-2xl font-bold tracking-tight break-words">{lastSong.title}</h3>
                <p className="mt-1 text-sm text-muted">
                  {GENRE_LABEL[lastSong.genre]} · <span className="font-mono tabular-nums">{lastSong.key}</span> ·{" "}
                  <span className="font-mono tabular-nums">{songDuration(lastSong)}</span>
                </p>
                {lastTake?.score && lastTake.songId === lastSong.id && (
                  <p className="mt-3 text-sm">
                    Last take: <span className="font-mono font-semibold tabular-nums">{lastTake.score.overall}</span>
                    <span className="text-muted"> · {CHOICE_LABEL[lastTake.choice]}</span>
                  </p>
                )}
              </div>
            </div>
            <div className="mt-6 flex flex-wrap gap-3">
              {lastSong.status === "ready" ? (
                <LinkButton href={`/app/songs/${lastSong.id}/sing?part=${lastTake?.songId === lastSong.id ? lastTake.choice : ""}`}>
                  <Play className="size-4 fill-current" /> {lastTake?.songId === lastSong.id ? "Sing again" : "Start singing"}
                </LinkButton>
              ) : (
                <LinkButton href={lastSong.status === "draft" ? `/app/songs/${lastSong.id}/edit` : `/app/songs/${lastSong.id}/generating`}>
                  {lastSong.status === "draft" ? "Finish the lyrics" : "View progress"}
                </LinkButton>
              )}
              {lastTake && lastTake.songId === lastSong.id && (
                <LinkButton href={`/app/takes/${lastTake.id}`} variant="secondary">
                  Review last take
                </LinkButton>
              )}
            </div>
          </Card>
        ) : (
          <Card className="p-6 lg:col-span-3">
            <p className="font-semibold">No songs yet</p>
            <p className="mt-1 text-sm text-muted">Turn a thought into a song in under a minute.</p>
            <LinkButton href="/app/create" className="mt-4">
              Create your first song
            </LinkButton>
          </Card>
        )}

        {/* Daily plan */}
        <Card className="p-6 lg:col-span-2">
          <div className="mb-4 flex items-center justify-between">
            <div>
              <p className="text-xs text-muted">Today&apos;s plan</p>
              <p className="mt-1 font-display text-xl font-semibold tracking-tight">
                {planQ.data ? (
                  <>
                    <span className="font-mono tabular-nums">
                      {done}/{plan.length}
                    </span>{" "}
                    done
                  </>
                ) : noVoice ? (
                  "Not set up yet"
                ) : (
                  "…"
                )}
              </p>
            </div>
            <div className="size-10">
              <svg viewBox="0 0 36 36" className="size-10 -rotate-90" aria-hidden>
                <circle cx="18" cy="18" r="15" fill="none" className="stroke-line" strokeWidth="3" />
                <circle cx="18" cy="18" r="15" fill="none" style={{ stroke: c.success }} strokeWidth="3" strokeLinecap="round" strokeDasharray={94.2} strokeDashoffset={94.2 * (1 - done / Math.max(1, plan.length))} />
              </svg>
            </div>
          </div>
          {planQ.loading || account.loading ? (
            <div className="space-y-2.5">
              {[0, 1, 2].map((i) => (
                <Skeleton key={i} className="h-5 rounded-lg" />
              ))}
            </div>
          ) : noVoice ? (
            <p className="text-sm text-muted">Your daily plan is built from your voice profile. Take the 2-minute voice test to get one.</p>
          ) : planQ.error || account.error ? (
            <InlineError error={planQ.error ?? account.error} onRetry={() => Promise.all([account.reload(), planQ.reload()])} />
          ) : (
            <ul className="space-y-2.5">
              {plan.slice(0, 4).map((e) => (
                <li key={e.id} className="flex items-center gap-3 text-sm">
                  {e.done ? <CheckCircle2 className="size-5 shrink-0 text-success" /> : <Circle className="size-5 shrink-0 text-faint" />}
                  <span className={cx("flex-1 truncate", e.done && "text-muted line-through")}>{e.title}</span>
                  <span className="font-mono text-xs text-faint tabular-nums">{e.minutes} min</span>
                </li>
              ))}
            </ul>
          )}
          <LinkButton href={noVoice ? "/app/voice-test" : "/app/coach"} variant="secondary" size="sm" className="mt-5 w-full">
            {noVoice ? "Take the voice test" : "Open coach"} <ArrowRight className="size-4" />
          </LinkButton>
        </Card>
      </div>

      <div className="grid grid-cols-1 gap-5 lg:grid-cols-5">
        <Card className="p-6 lg:col-span-3">
          <div className="mb-2 flex items-start justify-between">
            <div>
              <p className="text-xs text-muted">Pitch accuracy, last 14 days</p>
              <p className="mt-1 font-mono text-2xl font-semibold tabular-nums">{progress.length ? `${progress.at(-1)?.accuracy}%` : "–"}</p>
            </div>
            {progress.length > 1 && (
              <Badge color={accDelta >= 0 ? c.success : c.warning}>
                <TrendingUp className="size-3.5" />
                <span className="font-mono tabular-nums">
                  {accDelta >= 0 ? "+" : ""}
                  {accDelta}
                </span>{" "}
                pts
              </Badge>
            )}
          </div>
          {progressQ.loading ? (
            <Skeleton className="h-[170px]" />
          ) : progressQ.error ? (
            <InlineError error={progressQ.error} onRetry={progressQ.reload} />
          ) : progress.length > 1 ? (
            <LineChart data={progress} value={(p) => p.accuracy} unit="%" label="Accuracy" height={170} color={c.accent} />
          ) : (
            <p className="py-10 text-center text-sm text-muted">Sing a few takes and your accuracy trend shows up here.</p>
          )}
        </Card>
        <Card className="flex flex-col p-6 lg:col-span-2">
          <p className="text-xs text-muted">Your voice</p>
          {account.loading ? (
            <Skeleton className="mt-3 h-24" />
          ) : account.error ? (
            <InlineError error={account.error} onRetry={account.reload} className="mt-3" />
          ) : profile ? (
            <>
              <p className="mt-1 font-display text-2xl font-bold tracking-tight">{voiceTypeLabel(profile)}</p>
              <p className="text-sm text-muted">
                Comfortable{" "}
                <span className="font-mono tabular-nums">
                  {midiToName(profile.comfortLowMidi)}–{midiToName(profile.comfortHighMidi)}
                </span>
              </p>
              <div className="mt-auto pt-5">
                <PianoRange low={profile.lowestMidi} high={profile.highestMidi} comfortLow={profile.comfortLowMidi} comfortHigh={profile.comfortHighMidi} height={70} />
              </div>
            </>
          ) : (
            <>
              <p className="mt-2 text-sm text-muted">No voice profile yet.</p>
              <LinkButton href="/app/voice-test" size="sm" className="mt-4 self-start">
                <Mic className="size-4" /> Take the voice test
              </LinkButton>
            </>
          )}
        </Card>
      </div>

      <section>
        <SectionTitle
          title="My songs"
          action={
            <Link href="/app/library" className="text-sm font-medium text-muted hover:text-fg">
              See all
            </Link>
          }
        />
        {songsQ.loading ? (
          <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
            {[0, 1, 2].map((i) => (
              <Skeleton key={i} className="h-[88px]" />
            ))}
          </div>
        ) : songsQ.error ? (
          <InlineError error={songsQ.error} onRetry={songsQ.reload} />
        ) : (
          <div className="scrollbar-none -mx-4 flex snap-x gap-4 overflow-x-auto px-4 pb-2 sm:mx-0 sm:grid sm:grid-cols-2 sm:overflow-visible sm:px-0 lg:grid-cols-3">
            {recent.map((s) => (
              <Link
                key={s.id}
                href={s.status === "draft" ? `/app/songs/${s.id}/edit` : s.status === "generating" ? `/app/songs/${s.id}/generating` : `/app/songs/${s.id}`}
                className="group w-64 shrink-0 snap-start rounded-xl border border-line bg-card p-3 transition-colors duration-150 hover:border-line-strong hover:bg-card-hover sm:w-auto"
              >
                <div className="flex items-center gap-3">
                  <SongCover song={s} />
                  <div className="min-w-0 flex-1">
                    <p className="truncate font-semibold">{s.title}</p>
                    <p className="truncate text-xs text-muted">
                      {GENRE_LABEL[s.genre]} · {formatDate(s.createdAt)}
                    </p>
                    <div className="mt-1.5 flex gap-1.5">
                      {s.status !== "ready" && <Badge color={c.warning}>{s.status === "draft" ? "Draft" : "Generating"}</Badge>}
                      {s.isDuet ? <Badge color={partColor.both}>Duet</Badge> : <Badge>Solo</Badge>}
                    </div>
                  </div>
                </div>
              </Link>
            ))}
            <Link
              href="/app/create"
              className="flex w-64 shrink-0 snap-start items-center justify-center gap-2 rounded-xl border border-dashed border-line p-3 text-sm font-medium text-muted transition-colors duration-150 hover:border-line-strong hover:text-fg sm:w-auto"
            >
              <Plus className="size-4" /> New song
            </Link>
          </div>
        )}
      </section>
    </div>
  );
}
