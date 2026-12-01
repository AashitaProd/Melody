"use client";

import { useMemo, useSyncExternalStore } from "react";
import Link from "next/link";
import { ArrowLeft, Mic, Repeat, Target } from "lucide-react";
import { type LineScore, type Song, type Take } from "@songmate/shared";
import { isApiError } from "@/lib/api";
import { useSongQuery, useTake } from "@/lib/data";
import { ErrorState } from "@/components/ApiState";
import { recordings } from "@/lib/recordings";
import { CHOICE_LABEL, formatDate, scoreColor } from "@/lib/songs";
import { SongCover } from "@/components/brand";
import { Card, EmptyState, LinkButton, Notice, PageSkeleton, ScoreRing, StatBar } from "@/components/ui";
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

function headline(score: number) {
  if (score >= 85) return "Stage ready!";
  if (score >= 70) return "Really solid take";
  if (score >= 55) return "Good progress";
  return "Great start. Keep going!";
}

function Review({ take, song }: { take: Take; song: Song }) {
  // The recording blob only lives in this tab's memory; read it on the client only.
  const audioUrl = useSyncExternalStore(
    noop,
    () => recordings.get(take.id) ?? take.audioUrl ?? null,
    () => null,
  );
  const uploadFailed = useSyncExternalStore(recordings.subscribe, () => recordings.uploadState(take.id) === "failed", () => false);
  const score = take.score;
  const lineById = useMemo(() => new Map(song.lines.map((l) => [l.id, l])), [song.lines]);
  const part = take.choice;

  if (!score) {
    return <EmptyState icon={<Mic className="size-6" />} title="Not scored yet" body="This take has no analysis yet." action={<LinkButton href={`/app/songs/${song.id}`}>Back to song</LinkButton>} />;
  }

  const tricky = score.trickySpots.map((lid) => ({ lid, line: lineById.get(lid), ls: score.lines.find((x) => x.lineId === lid) })).filter((t) => t.line);
  const tips = score.tips.length ? score.tips : ["Keep a steady breath under long notes, and listen to the first note of each line before you come in."];

  return (
    <div className="animate-fade-up">
      <Link href={`/app/songs/${song.id}`} className="mb-6 inline-flex items-center gap-1.5 text-sm text-muted hover:text-fg">
        <ArrowLeft className="size-4" /> {song.title}
      </Link>

      {/* Score hero */}
      <Card className="mb-6 p-6 sm:p-8">
        <div className="flex flex-col items-center gap-8 md:flex-row md:items-center">
          <ScoreRing score={score.overall} size={180} />
          <div className="w-full flex-1">
            <div className="mb-1 flex items-center gap-3">
              <SongCover song={song} size="sm" />
              <div className="min-w-0">
                <p className="truncate text-sm font-semibold">{song.title}</p>
                <p className="text-xs text-muted">
                  {CHOICE_LABEL[part]} · {formatDate(take.createdAt)}
                </p>
              </div>
            </div>
            <h1 className="mt-4 font-display text-3xl font-bold tracking-tight sm:text-4xl">{headline(score.overall)}</h1>
            <div className="mt-6 grid gap-4 sm:grid-cols-3">
              <StatBar label="Pitch" value={score.pitch} />
              <StatBar label="Timing" value={score.timing} />
              <StatBar label="Stability" value={score.stability} />
            </div>
          </div>
        </div>
      </Card>

      <div className="mb-8 flex flex-wrap gap-3">
        <LinkButton href={`/app/songs/${song.id}/sing?part=${part}`} size="lg">
          <Mic className="size-5" /> Sing again
        </LinkButton>
        {tricky[0] && (
          <LinkButton href={`/app/songs/${song.id}/sing?part=${part}&line=${tricky[0].lid}&tempo=0.85`} size="lg" variant="secondary">
            <Target className="size-5" /> Practice hardest line
          </LinkButton>
        )}
      </div>

      <div className="grid gap-6 lg:grid-cols-[1fr_360px]">
        <div className="space-y-6">
          {/* Per-line */}
          <Card className="p-5 sm:p-6">
            <h2 className="mb-2 font-display text-lg font-semibold tracking-tight">Line by line</h2>
            {score.lines.length === 0 ? (
              <Notice>Detailed line analysis isn&apos;t available for this take. Sing it again to get a line-by-line breakdown.</Notice>
            ) : (
              <ul className="divide-y divide-line">
                {score.lines.map((ls) => {
                  const line = lineById.get(ls.lineId);
                  const c = verdictColor[ls.verdict];
                  return (
                    <li key={ls.lineId} className="flex items-center gap-3 py-3">
                      <span className="h-8 w-0.5 shrink-0 rounded-full" style={{ background: c }} />
                      <div className="min-w-0 flex-1">
                        <p className="truncate text-[15px]">{line?.text ?? "Line"}</p>
                        <p className="font-mono text-xs text-muted tabular-nums">
                          {ls.verdict === "missed" ? "Not heard" : `${ls.avgCentsOff > 0 ? "+" : ""}${Math.round(ls.avgCentsOff)}¢ ${Math.abs(ls.avgCentsOff) <= 10 ? "· centred" : ls.avgCentsOff > 0 ? "· sharp" : "· flat"}`} · timing {ls.timing}
                        </p>
                      </div>
                      <span className="text-xs font-medium" style={{ color: c }}>
                        {VERDICT_LABEL[ls.verdict]}
                      </span>
                      <span className="w-9 text-right font-mono font-semibold tabular-nums" style={{ color: scoreColor(ls.accuracy) }}>
                        {ls.accuracy}
                      </span>
                    </li>
                  );
                })}
              </ul>
            )}
          </Card>
        </div>

        <aside className="lg:self-start">
          <Card className="divide-y divide-line">
          <section className="p-5">
            <h3 className="mb-3 text-sm font-semibold">Play my take</h3>
            {audioUrl ? (
              <>
                <audio controls src={audioUrl} className="w-full" />
                {uploadFailed && <p className="mt-2 text-xs text-muted">We couldn&apos;t save this recording to your account, so it only plays in this tab.</p>}
              </>
            ) : (
              // No recording: none was made, or its upload failed in another tab.
              <p className="text-sm text-muted">The recording is only kept in the browser tab you sang in. Sing again to hear yourself back.</p>
            )}
          </section>

          {tricky.length > 0 && (
            <section className="p-5">
              <h3 className="mb-1 text-sm font-semibold">Tricky spots</h3>
              <ul className="divide-y divide-line">
                {tricky.map(({ lid, line, ls }) => (
                  <li key={lid} className="py-3">
                    <p className="text-sm">“{line!.text}”</p>
                    {ls && <p className="mt-0.5 font-mono text-xs text-muted tabular-nums">{ls.verdict === "missed" ? "Not heard" : `${ls.avgCentsOff > 0 ? "+" : ""}${Math.round(ls.avgCentsOff)}¢ off on average`}</p>}
                    <LinkButton href={`/app/songs/${song.id}/sing?part=${part}&line=${lid}&tempo=0.85`} variant="ghost" size="sm" className="-ml-2 mt-1 text-accent">
                      <Repeat className="size-4" /> Practice this line
                    </LinkButton>
                  </li>
                ))}
              </ul>
            </section>
          )}

          <section className="p-5">
            <h3 className="mb-3 text-sm font-semibold">Coach tips</h3>
            {/* Tips come from take.score.tips (POST /api/takes adds AI tips when the server's AI is on).
                TODO(api): richer per-take LLM feedback (e.g. GET /api/takes/{id}/feedback) isn't available yet. */}
            <ul className="space-y-2 text-sm leading-relaxed text-muted">
              {tips.map((t) => (
                <li key={t} className="flex gap-2">
                  <span className="mt-2 size-1 shrink-0 rounded-full bg-faint" />
                  {t}
                </li>
              ))}
            </ul>
          </section>
          </Card>
        </aside>
      </div>
    </div>
  );
}
