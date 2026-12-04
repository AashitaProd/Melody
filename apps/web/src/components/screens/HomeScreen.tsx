"use client";

import Link from "next/link";
import { useMemo, useSyncExternalStore } from "react";
import { ArrowRight, ChevronRight, Dumbbell, Flame, Play } from "lucide-react";
import { isApiError } from "@/lib/api";
import { useAccount, usePlan, useSongs, useTakes } from "@/lib/data";
import { useHydrated } from "@/lib/store";
import { CHOICE_LABEL, defaultChoice, songHref, songSubtitle, singHref } from "@/lib/songs";
import { ErrorState, InlineError } from "@/components/ApiState";
import { useSearchOff } from "@/components/catalog/session";
import { SongArt } from "@/components/songs/SongArt";
import { OwnVoiceBadge, StatusBadge } from "@/components/songs/SongRows";
import { relativeDate, songTarget, statusLabel } from "@/components/songs/songTarget";
import { CreateArt, PitchLaneArt } from "@/components/site/art";
import { Card, SectionTitle, Skeleton } from "@/components/ui";

const noop = () => () => {};
function greeting() {
  const h = new Date().getHours();
  return h < 5 ? "Late night session" : h < 12 ? "Good morning" : h < 17 ? "Good afternoon" : "Good evening";
}

const focusRing = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent";

const SING = { href: "/app/search", title: "Sing a song", art: <PitchLaneArt /> };
// "Create" rather than "Create a song": the create page makes a song or a shayari.
const CREATE = { href: "/app/create", title: "Create", art: <CreateArt /> };

export function HomeScreen() {
  const account = useAccount();
  const searchOff = useSearchOff();
  const songsQ = useSongs();
  const takesQ = useTakes();
  const hydrated = useHydrated();
  const profile = account.data?.voiceProfile ?? null;
  // The plan needs a voice profile (the API answers 409 no_voice_profile without one).
  const planQ = usePlan(profile != null);
  const hello = useSyncExternalStore(noop, greeting, () => "Hello");

  const songs = useMemo(() => songsQ.data ?? [], [songsQ.data]);
  // The newest take whose song can still be sung, else any song that is ready.
  const ready = songs.filter((s) => s.status === "ready");
  const lastTake = (takesQ.data ?? []).find((t) => ready.some((s) => s.id === t.songId));
  const lastSong = lastTake ? ready.find((s) => s.id === lastTake.songId) : ready[0];
  const recent = songs.slice(0, 6);
  const streak = account.user?.streakDays ?? 0;

  const plan = planQ.data;
  const noVoice = (account.data != null && !profile) || isApiError(planQ.error, "no_voice_profile");
  const planLine = plan?.length
    ? `${plan.filter((e) => e.done).length} of ${plan.length} done · ${plan.reduce((a, e) => a + e.minutes, 0)} min`
    : noVoice
      ? "Take the voice test to get a plan"
      : planQ.loading || account.loading
        ? "Loading your plan…"
        : "Warm-ups and exercises for your voice";

  if (songsQ.error && account.error) {
    // Nothing loads: most likely the server is down. One clear message beats five.
    return <ErrorState error={songsQ.error} onRetry={() => Promise.all([songsQ.reload(), account.reload(), takesQ.reload(), planQ.reload()])} />;
  }

  return (
    <div className="animate-fade-up mx-auto max-w-4xl space-y-8 sm:space-y-10">
      <header className="flex items-end justify-between gap-4">
        <div className="min-w-0">
          <p className="text-muted">{hello},</p>
          <h1 className="truncate text-[2.125rem] leading-[1.12] font-bold tracking-[-0.03em]">
            {account.loading ? <Skeleton className="inline-block h-9 w-40 align-middle" /> : account.name}
          </h1>
        </div>
        {streak > 0 && (
          <p className="flex shrink-0 items-center gap-1.5 pb-1 text-sm text-muted">
            <Flame className="size-4 text-accent3" aria-hidden />
            <span>
              <span className="font-semibold text-fg tabular-nums">{streak}</span>-day streak
            </span>
          </p>
        )}
      </header>

      {/* The two ways in, each with its landing-page animation and one word of text. */}
      <div className="motion-always grid gap-3 sm:grid-cols-2 sm:gap-4">
        {[SING, CREATE].map(({ href, title, art }) => (
          <Link key={href} href={href} className={`group flex flex-col overflow-hidden rounded-[24px] bg-card p-5 transition-colors duration-150 hover:bg-card-hover sm:p-6 ${focusRing}`}>
            <span className="flex min-h-24 items-center sm:min-h-32" aria-hidden>
              <span className="w-full">{art}</span>
            </span>
            <span className="mt-4 flex items-center justify-between gap-3">
              <span className="text-xl leading-tight font-bold tracking-[-0.02em] sm:text-2xl">{title}</span>
              <span className="grid size-10 shrink-0 place-items-center rounded-full bg-accent text-accent-ink transition-transform duration-150 group-hover:translate-x-0.5" aria-hidden>
                <ArrowRight className="size-5" strokeWidth={2.25} />
              </span>
            </span>
          </Link>
        ))}
      </div>

      {songsQ.loading || (takesQ.loading && !takesQ.error) ? (
        <Skeleton className="h-28 rounded-[24px]" />
      ) : songsQ.error ? (
        <InlineError error={songsQ.error} onRetry={songsQ.reload} />
      ) : (
        lastSong && (
          <Card className="flex items-center gap-4 p-4 sm:gap-5 sm:p-5">
            <Link href={songHref(lastSong)} className={`flex min-w-0 flex-1 items-center gap-4 rounded-[14px] sm:gap-5 ${focusRing}`}>
              <SongArt song={lastSong} className="!size-[84px] !rounded-[14px]" />
              <span className="min-w-0">
                <span className="block text-sm text-muted">{lastTake ? "Continue singing" : "Ready to sing"}</span>
                <span className="mt-0.5 line-clamp-2 text-lg leading-snug font-bold tracking-[-0.02em] break-words">{lastSong.title}</span>
                <span className="mt-0.5 line-clamp-2 text-sm text-muted">
                  {lastTake
                    ? [lastTake.score && `Score ${lastTake.score.overall}`, CHOICE_LABEL[lastTake.choice], hydrated && relativeDate(lastTake.createdAt)].filter(Boolean).join(" · ")
                    : songSubtitle(lastSong)}
                </span>
              </span>
            </Link>
            <Link
              href={singHref(lastSong, lastTake?.choice ?? defaultChoice(lastSong, profile))}
              aria-label={`Sing ${lastSong.title}`}
              className={`grid size-12 shrink-0 place-items-center rounded-full bg-accent text-accent-ink transition-colors duration-150 hover:bg-accent/90 ${focusRing}`}
            >
              <Play className="size-5 translate-x-px fill-current" aria-hidden />
            </Link>
          </Card>
        )
      )}
      {takesQ.error != null && !songsQ.error && <InlineError error={takesQ.error} onRetry={takesQ.reload} />}

      {!songsQ.error && (
        <section>
          <SectionTitle
            title="Your songs"
            action={
              songs.length > 0 && (
                <Link href="/app/library" className={`-my-2 inline-flex min-h-11 items-center rounded-lg text-[15px] font-medium text-accent hover:underline ${focusRing}`}>
                  See all
                </Link>
              )
            }
          />
          {songsQ.loading ? (
            <div className="grid grid-cols-3 gap-4 sm:grid-cols-6">
              {[0, 1, 2].map((i) => (
                <Skeleton key={i} className="aspect-square" />
              ))}
            </div>
          ) : recent.length === 0 ? (
            <p className="text-muted">{searchOff ? "Songs you make will show up here." : "Songs you make or find will show up here."}</p>
          ) : (
            <ul className="scrollbar-none -mx-4 flex snap-x scroll-px-4 gap-4 overflow-x-auto px-4 pb-2 sm:mx-0 sm:grid sm:grid-cols-3 sm:overflow-visible sm:px-0 md:grid-cols-6">
              {recent.map((s) => (
                <li key={s.id} className="w-32 shrink-0 snap-start sm:w-auto">
                  <Link href={songTarget(s)} className={`group block rounded-[14px] ${focusRing}`}>
                    <SongArt song={s} size="fill" className="!rounded-[14px]" />
                    <span className="mt-2 block truncate text-[15px] font-semibold group-hover:text-accent">{s.title}</span>
                    {statusLabel(s) || s.ownVoice ? (
                      <span className="mt-1 flex flex-wrap gap-1">
                        {statusLabel(s) ? <StatusBadge song={s} /> : <OwnVoiceBadge />}
                      </span>
                    ) : (
                      <span className="block truncate text-sm text-muted">{songSubtitle(s)}</span>
                    )}
                  </Link>
                </li>
              ))}
            </ul>
          )}
        </section>
      )}

      <Link href="/app/coach" className={`flex min-h-16 items-center gap-4 rounded-[24px] bg-card px-4 py-3.5 transition-colors duration-150 hover:bg-card-hover ${focusRing}`}>
        <Dumbbell className="size-5 shrink-0 text-muted" aria-hidden />
        <span className="min-w-0 flex-1">
          <span className="block font-semibold">Daily practice</span>
          <span className="block truncate text-sm text-muted">{planLine}</span>
        </span>
        <ChevronRight className="size-5 shrink-0 text-faint" aria-hidden />
      </Link>
    </div>
  );
}
