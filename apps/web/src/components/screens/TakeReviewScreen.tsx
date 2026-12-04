"use client";

import { useEffect, useLayoutEffect, useRef, useState, useSyncExternalStore, type ReactNode } from "react";
import Link from "next/link";
import { ChevronLeft, Mic, Repeat } from "lucide-react";
import { formatMs, type LineScore, type Song, type Take } from "@songmate/shared";
import { isApiError } from "@/lib/api";
import { useSongQuery, useTake } from "@/lib/data";
import { ErrorState } from "@/components/ApiState";
import { recordings } from "@/lib/recordings";
import { CHOICE_LABEL, formatDate, scoreColor, SECTION_LABEL, singHref, songHref, songSubtitle } from "@/lib/songs";
import { Card, EmptyState, LinkButton, PageSkeleton, PartDot, PartTag, ScoreRing, SectionTitle, StatBar } from "@/components/ui";
import { practiseQuery, shiftInRange } from "@/components/sing/key";
import { verdictColor } from "@/lib/theme";

const VERDICT_LABEL: Record<LineScore["verdict"], string> = {
  great: "Great",
  good: "Good",
  sharp: "Sharp",
  flat: "Flat",
  late: "Late",
  missed: "Missed",
};

const noop = () => () => {};

export function TakeReviewScreen({ id }: { id: string }) {
  const takeQ = useTake(id);
  const take = takeQ.data;
  if (take) return <WithTakeSong take={take} />;
  if (isApiError(takeQ.error, "not_found")) return <TakeNotFound />;
  if (takeQ.error) return <ErrorState error={takeQ.error} onRetry={takeQ.reload} title="Couldn't load this take" />;
  return <PageSkeleton />;
}

function WithTakeSong({ take }: { take: Take }) {
  const songQ = useSongQuery(take.songId);
  if (songQ.data) return <Review take={take} song={songQ.data} />;
  if (isApiError(songQ.error, "not_found")) return <TakeNotFound />;
  if (songQ.error) return <ErrorState error={songQ.error} onRetry={songQ.reload} title="Couldn't load the song for this take" />;
  return <PageSkeleton />;
}

function TakeNotFound() {
  return (
    <EmptyState
      icon={<Mic className="size-6" />}
      title="Take not found"
      body="This take may have been deleted along with its song."
      action={<LinkButton href="/app/library">Go to library</LinkButton>}
    />
  );
}

function headline(score: number): string {
  if (score >= 85) return "Stage ready!";
  if (score >= 70) return "Nice take!";
  if (score >= 50) return "Getting there";
  return "Warm-up done";
}

/** The score ring fills and counts up from 0 when the page opens. Screen readers get the final score only. */
function FillingScore({ score, size }: { score: number; size: number }) {
  const [shown, setShown] = useState(0);
  useEffect(() => {
    let raf = 0;
    const start = performance.now();
    const tick = (now: number) => {
      const t = Math.min(1, (now - start) / 1400);
      setShown(Math.round(score * (1 - (1 - t) ** 3)));
      if (t < 1) raf = requestAnimationFrame(tick);
    };
    raf = requestAnimationFrame(tick);
    return () => cancelAnimationFrame(raf);
  }, [score]);
  return (
    <div className="motion-always" role="img" aria-label={`Overall ${score} out of 100`}>
      <div aria-hidden>
        <ScoreRing score={shown} size={size} />
      </div>
    </div>
  );
}

function centsInfo(ls: LineScore): string {
  if (ls.verdict === "missed") return "not heard";
  const off = Math.round(ls.avgCentsOff);
  return Math.abs(off) <= 15 ? "right on pitch" : `${Math.abs(off)}¢ ${off > 0 ? "sharp" : "flat"} on average`;
}

function Review({ take, song }: { take: Take; song: Song }) {
  const score = take.score;
  const lineById = new Map(song.lines.map((l) => [l.id, l]));
  // Same part, same key as this take (the API stores the key with it).
  const again = singHref(song, take.choice, shiftInRange((take as Take & { transpose?: number }).transpose));
  // A line without notes can't be sung right or wrong, so it isn't shown as missed.
  const lines = (score?.lines ?? []).filter((ls) => lineById.get(ls.lineId)?.notes.length !== 0);
  const scored = !!score && lines.length > 0;
  const tricky = (score?.trickySpots ?? []).flatMap((lid) => {
    const line = lineById.get(lid);
    return line?.notes.length ? [{ line, ls: lines.find((x) => x.lineId === lid) }] : [];
  });
  const [title, sub] = scored ? [headline(score.overall), null] : ["No score for this take", score ? "No lines were scored." : "This take was not scored. Try singing it again."];

  return (
    <div className="animate-fade-up">
      <div className="mb-4 flex items-center gap-1">
        <Link href={songHref(song)} className="-ml-3 grid size-11 shrink-0 place-items-center rounded-full text-muted transition-colors duration-150 hover:bg-fg/[0.06] hover:text-fg" aria-label="Back to song">
          <ChevronLeft className="size-6" />
        </Link>
        <div className="min-w-0 flex-1">
          <p className="truncate font-bold tracking-[-0.01em]">{song.title}</p>
          <p className="truncate text-sm text-muted">{songSubtitle(song)}</p>
        </div>
        <span className="shrink-0 text-sm text-faint">{formatDate(take.createdAt)}</span>
      </div>

      <div className="grid grid-cols-1 gap-8 lg:grid-cols-[minmax(0,22rem)_minmax(0,1fr)] lg:items-start">
        <div className="space-y-3">
          <Card className="px-5 py-8 text-center">
            {scored && (
              <div className="mb-5 grid place-items-center">
                <FillingScore score={score.overall} size={188} />
              </div>
            )}
            <h1 className="text-[2rem] leading-[1.1] font-bold tracking-[-0.04em]">{title}</h1>
            {sub && <p className="mt-1.5 text-[15px] text-muted">{sub}</p>}
            <p className="mt-2 inline-flex items-center gap-1.5 text-sm text-muted tabular-nums">
              <PartDot part={take.choice === "solo" ? "both" : take.choice} className="size-1.5" />
              {CHOICE_LABEL[take.choice]} · {formatMs(take.durationMs)}
            </p>
            {scored && (
              <div className="mt-5 space-y-3.5 border-t border-line pt-5 text-left">
                <StatBar label="Pitch" value={score.pitch} />
                <StatBar label="Timing" value={score.timing} />
                <StatBar label="Stability" value={score.stability} />
              </div>
            )}
          </Card>
          <Recording take={take} />
          <LinkButton href={again} size="lg" className="w-full">
            <Mic className="size-5" /> Sing again
          </LinkButton>
        </div>

        {score && (
          <div className="space-y-8">
            {tricky.length > 0 && (
              <section>
                <SectionTitle title="Tricky spots" />
                <Rows>
                  {tricky.map(({ line, ls }) => (
                    <li key={line.id} className="px-4 py-4">
                      <div className="flex items-center gap-2 text-sm text-muted">
                        {song.isDuet && <PartTag part={line.part} />}
                        {SECTION_LABEL[line.section]}
                        {ls && (
                          <span className="ml-auto font-semibold tabular-nums" style={{ color: scoreColor(ls.accuracy) }}>
                            {ls.accuracy}%
                          </span>
                        )}
                      </div>
                      <p className="mt-2 text-[15px] font-medium">{line.text}</p>
                      <div className="mt-1 flex flex-wrap items-center justify-between gap-x-4">
                        <span className="text-sm text-muted tabular-nums">{ls && centsInfo(ls)}</span>
                        <Link href={again + practiseQuery(line.id)} className="inline-flex min-h-11 items-center gap-1.5 text-sm font-semibold text-accent hover:underline">
                          <Repeat className="size-4" /> Practice this line
                        </Link>
                      </div>
                    </li>
                  ))}
                </Rows>
              </section>
            )}

            {scored && score.tips.length > 0 && (
              <section>
                <SectionTitle title="Coach tips" />
                <Card className="p-4">
                  <ul className="space-y-2.5 text-[15px] leading-relaxed text-muted">
                    {score.tips.map((t) => (
                      <li key={t} className="flex gap-2.5">
                        <span className="mt-2.5 size-1 shrink-0 rounded-full bg-faint" />
                        {t}
                      </li>
                    ))}
                  </ul>
                </Card>
              </section>
            )}

            {scored && (
              <section>
                <SectionTitle title="Line by line" />
                <Rows>
                  {lines.map((ls) => (
                    <li key={ls.lineId}>
                      <Link href={again + practiseQuery(ls.lineId)} className="flex min-h-11 items-center gap-3 px-4 py-3 -outline-offset-2! transition-colors duration-150 hover:bg-card-hover">
                        <span className="min-w-0 flex-1">
                          <span className="block truncate text-[15px]">{lineById.get(ls.lineId)?.text ?? "Line"}</span>
                          <span className="block truncate text-sm text-muted tabular-nums">
                            {centsInfo(ls)} · timing {ls.timing}%
                          </span>
                        </span>
                        <span className="shrink-0 text-right">
                          <span className="block font-semibold tabular-nums" style={{ color: scoreColor(ls.accuracy) }}>
                            {ls.accuracy}%
                          </span>
                          <span className="block text-xs font-medium" style={{ color: verdictColor[ls.verdict] }}>
                            {VERDICT_LABEL[ls.verdict]}
                          </span>
                        </span>
                      </Link>
                    </li>
                  ))}
                </Rows>
              </section>
            )}
          </div>
        )}
      </div>
    </div>
  );
}

/** One grey card, thin dividers. */
function Rows({ children }: { children: ReactNode }) {
  return <ul className="divide-y divide-line overflow-hidden rounded-[24px] bg-card">{children}</ul>;
}

function Recording({ take }: { take: Take }) {
  // The recording blob only lives in this tab's memory; read it on the client only.
  const audioUrl = useSyncExternalStore(
    recordings.subscribe,
    () => recordings.get(take.id) ?? take.audioUrl ?? null,
    () => null,
  );
  const mounted = useSyncExternalStore(noop, () => true, () => false);
  const uploadFailed = useSyncExternalStore(recordings.subscribe, () => recordings.uploadState(take.id) === "failed", () => false);
  const [broken, setBroken] = useState<string | null>(null);
  // Next keeps the page alive (hidden) after leaving it: stop the sound.
  const audioRef = useRef<HTMLAudioElement | null>(null);
  useLayoutEffect(() => () => audioRef.current?.pause(), []);
  // Browser recordings often don't say how long they are, so the player shows no length until it has reached the end.
  const [known, setKnown] = useState<{ url: string; ms: number } | null>(null);
  const measuring = useRef(false);
  const onLoaded = (el: HTMLAudioElement) => {
    // Jumping past the end makes the browser work it out. Only for a recording in this tab: any other would have to be downloaded whole.
    if (el.duration !== Infinity || !audioUrl?.startsWith("blob:") || !el.paused) return;
    measuring.current = true;
    el.currentTime = 1e7;
  };
  const onDuration = (el: HTMLAudioElement) => {
    if (!audioUrl || !Number.isFinite(el.duration) || el.duration <= 0) return;
    setKnown({ url: audioUrl, ms: el.duration * 1000 });
    if (!measuring.current) return;
    measuring.current = false;
    el.currentTime = 0;
  };
  const length = known && known.url === audioUrl ? known.ms : take.durationMs;
  const playable = audioUrl && broken !== audioUrl;
  return (
    <Card className="p-4">
      <div className="flex items-baseline justify-between gap-3">
        <h2 className="text-base font-bold tracking-[-0.01em]">Play my take</h2>
        {playable && length > 0 && (
          <span className="text-sm text-muted tabular-nums">
            <span className="sr-only">Length </span>
            {formatMs(length)}
          </span>
        )}
      </div>
      {playable ? (
        <>
          <audio
            ref={audioRef}
            controls
            preload="metadata"
            src={audioUrl}
            onLoadedMetadata={(e) => {
              onDuration(e.currentTarget);
              onLoaded(e.currentTarget);
            }}
            onDurationChange={(e) => onDuration(e.currentTarget)}
            onError={() => setBroken(audioUrl)}
            className="mt-3 w-full"
          />
          {uploadFailed && <p className="mt-2 text-sm text-muted">We couldn&apos;t save this recording, so it only plays in this tab.</p>}
        </>
      ) : (
        <p className="mt-1 text-sm text-muted">
          {!mounted ? " " : audioUrl ? "This recording can't be played right now." : "No recording was saved for this take."}
        </p>
      )}
    </Card>
  );
}
