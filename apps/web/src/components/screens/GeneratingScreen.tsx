"use client";

import { useEffect, useState } from "react";
import { useRouter } from "next/navigation";
import { Check, Loader2, RefreshCw } from "lucide-react";
import type { Song } from "@songmate/shared";
import { api, ApiError, errorMessage, type JobView } from "@/lib/api";
import { cacheSong, keys } from "@/lib/data";
import { invalidate } from "@/lib/query";
import { isCatalog, songHref, songSubtitle } from "@/lib/songs";
import { WithSong } from "@/components/WithSong";
import { SongCover, EqBars } from "@/components/brand";
import { Button, Card, LinkButton, Notice, cx } from "@/components/ui";
import { NotifyWhenReady } from "@/components/pwa/Notifications";

interface Step {
  id: string;
  label: string;
  sub: string;
}

/** Every job step in the order the server runs them. `converting_voice` is sent for own-voice songs. */
const JOB_ORDER: readonly string[] = ["downloading", "composing", "recording_voices", "splitting_parts", "converting_voice", "done"];

/** The steps this song goes through (port of generationSteps in apps/mobile/lib/ui/screens/generating_screen.dart). */
function stepsFor(song: Song): Step[] {
  if (isCatalog(song))
    return [
      { id: "downloading", label: "Downloading the song", sub: "Fetching the original track" },
      { id: "splitting_parts", label: "Splitting parts", sub: "Vocals and music on their own tracks" },
    ];
  const steps = [
    { id: "composing", label: "Composing music", sub: "Instrumental in your key" },
    song.isDuet
      ? { id: "recording_voices", label: "Recording AI voices", sub: "Male + female guide vocals" }
      : { id: "recording_voices", label: "Recording AI voice", sub: "A guide vocal to sing along with" },
    { id: "splitting_parts", label: "Splitting parts", sub: song.isDuet ? "One vocal track per part" : "Vocals and music on their own tracks" },
  ];
  if (song.ownVoice) steps.push({ id: "converting_voice", label: "Singing it in your voice", sub: "Using your voice recording" });
  return steps;
}

/** How many of `steps` are behind the job: the index of the running one. */
const stepIndexOf = (steps: Step[], jobStep: string) => Math.min(steps.length - 1, steps.filter((s) => JOB_ORDER.indexOf(s.id) < JOB_ORDER.indexOf(jobStep)).length);

const POLL_MS = 1000;

export function GeneratingScreen({ id, jobId }: { id: string; jobId?: string }) {
  return <WithSong id={id}>{(song) => <Generating key={jobId ?? "none"} song={song} initialJobId={jobId} />}</WithSong>;
}

type Phase =
  | { kind: "idle" } // draft song, nothing started yet
  | { kind: "starting" }
  | { kind: "polling"; jobId: string }
  | { kind: "watching" } // a catalog import whose job we don't know: follow the song itself
  | { kind: "failed"; message: string }
  | { kind: "error"; error: unknown }; // couldn't start the job

function Generating({ song, initialJobId }: { song: Song; initialJobId?: string }) {
  const router = useRouter();
  const catalog = isCatalog(song);
  const home = catalog ? songHref(song) : `/app/songs/${song.id}`;
  // With no ?job= we either resume (a generating song: POST generate returns its running job)
  // or wait for the user to start (a draft). An existing song has no lyrics to generate from.
  const [phase, setPhase] = useState<Phase>(() =>
    initialJobId
      ? { kind: "polling", jobId: initialJobId }
      : song.status !== "generating"
        ? { kind: "idle" }
        : { kind: catalog ? "watching" : "starting" },
  );
  const [job, setJob] = useState<JobView | null>(null);
  const [netError, setNetError] = useState<unknown>(null);

  // A ready song has nothing to generate.
  useEffect(() => {
    if (!initialJobId && song.status === "ready") router.replace(home);
  }, [initialJobId, song.status, home, router]);

  // Start (or resume) the job.
  useEffect(() => {
    if (phase.kind !== "starting") return;
    let cancelled = false;
    api
      .generate(song.id)
      .then((r) => {
        if (cancelled) return;
        invalidate(keys.songs);
        setPhase({ kind: "polling", jobId: r.jobId });
      })
      .catch((err) => !cancelled && setPhase({ kind: "error", error: err }));
    return () => {
      cancelled = true;
    };
  }, [phase.kind, song.id]);

  // Poll GET /api/jobs/:id about once a second until done/failed.
  const pollId = phase.kind === "polling" ? phase.jobId : null;
  useEffect(() => {
    if (!pollId) return;
    const ctrl = new AbortController();
    let timer: ReturnType<typeof setTimeout> | undefined;
    const tick = async () => {
      try {
        const j = await api.getJob(pollId, ctrl.signal);
        if (ctrl.signal.aborted) return;
        setJob(j);
        setNetError(null);
        if (j.status === "done") {
          if (j.song) cacheSong(j.song);
          invalidate(keys.songs, keys.song(song.id), keys.me);
          timer = setTimeout(() => router.replace(home), 500);
          return;
        }
        if (j.status === "failed") {
          invalidate(keys.song(song.id), keys.songs);
          setPhase({ kind: "failed", message: j.error || "Music generation failed." });
          return;
        }
      } catch (err) {
        if (ctrl.signal.aborted) return;
        if (err instanceof ApiError && err.status === 404) {
          // Unknown job (server restarted, or another account): ask the server for the song's job instead.
          setPhase({ kind: catalog ? "watching" : "starting" });
          return;
        }
        // Transient problem (network, 5xx): keep polling, but say so. Back off on Retry-After.
        setNetError(err);
        timer = setTimeout(tick, err instanceof ApiError && err.retryAfterSec ? err.retryAfterSec * 1000 : POLL_MS * 2);
        return;
      }
      timer = setTimeout(tick, POLL_MS);
    };
    void tick();
    return () => {
      ctrl.abort();
      clearTimeout(timer);
    };
  }, [pollId, song.id, home, catalog, router]);

  // Watch an import through its song.
  useEffect(() => {
    if (phase.kind !== "watching") return;
    let cancelled = false;
    let timer: ReturnType<typeof setTimeout> | undefined;
    const tick = async () => {
      try {
        const s = await api.getSong(song.id);
        if (cancelled) return;
        setNetError(null);
        if (s.status !== "generating") {
          cacheSong(s);
          if (s.status === "ready") router.replace(home);
          else setPhase({ kind: "failed", message: "The song could not be downloaded." });
          return;
        }
      } catch (err) {
        if (cancelled) return;
        setNetError(err);
      }
      timer = setTimeout(tick, POLL_MS * 2);
    };
    void tick();
    return () => {
      cancelled = true;
      clearTimeout(timer);
    };
  }, [phase.kind, song.id, home, router]);

  const steps = stepsFor(song);
  const done = job?.status === "done";
  const stepIndex = done ? steps.length : job ? stepIndexOf(steps, job.step) : 0;
  const progress = done ? 1 : (job?.progress ?? 0) / 100;
  const stopped = phase.kind === "failed" || phase.kind === "error" || (phase.kind === "idle" && catalog);
  const idle = phase.kind === "idle" && !catalog;
  const status = done ? "Your song is ready" : stopped ? "We couldn't finish your song" : idle ? "Your lyrics are ready" : "Making your song";

  return (
    <div className="mx-auto flex min-h-[65vh] max-w-md animate-fade-up flex-col justify-center">
      <SongCover song={song} size="lg" className="mx-auto mb-6 size-32! sm:size-40!" />
      <div className="text-center">
        <p role="status" className="inline-flex items-center gap-2 text-[15px] text-muted">
          {!done && !stopped && !idle && <EqBars className="text-accent" />}
          {status}
        </p>
        <h1 className="mt-1 text-[2.125rem] leading-[1.12] font-bold tracking-[-0.03em] text-balance">{song.title}</h1>
        <p className="mt-2 text-muted">{catalog ? songSubtitle(song) : `${song.key} · ${song.bpm} bpm`}</p>
      </div>

      {idle ? (
        <div className="mt-8 space-y-2">
          <Button size="lg" className="w-full" onClick={() => setPhase({ kind: "starting" })}>
            Create music
          </Button>
          <LinkButton href={`/app/songs/${song.id}/edit`} variant="ghost" className="w-full">
            Back to lyrics
          </LinkButton>
        </div>
      ) : stopped ? (
        <div className="mt-8 space-y-2">
          <Notice tone="error" className="mb-4">
            {phase.kind === "failed" ? phase.message : phase.kind === "error" ? errorMessage(phase.error) : "The song could not be downloaded."}
          </Notice>
          {catalog ? (
            <LinkButton href={home} size="lg" className="w-full">
              Go back
            </LinkButton>
          ) : (
            <>
              <Button
                size="lg"
                className="w-full"
                onClick={() => {
                  setJob(null);
                  setPhase({ kind: "starting" });
                }}
              >
                <RefreshCw className="size-5" /> Try again
              </Button>
              <LinkButton href={`/app/songs/${song.id}/edit`} variant="ghost" className="w-full">
                Back to lyrics
              </LinkButton>
            </>
          )}
        </div>
      ) : (
        <>
          <div
            className="mt-8 h-1.5 overflow-hidden rounded-full bg-line"
            role="progressbar"
            aria-label="Progress"
            aria-valuemin={0}
            aria-valuemax={100}
            aria-valuenow={Math.round(progress * 100)}
          >
            <div className="h-full rounded-full bg-accent transition-[width] duration-700" style={{ width: `${Math.max(3, progress * 100)}%` }} />
          </div>
          <Card className="mt-6">
            <ol className="divide-y divide-line px-4">
              {steps.map((s, i) => {
                const state = i < stepIndex ? "done" : i === stepIndex ? "active" : "todo";
                return (
                  <li key={s.id} aria-current={state === "active" ? "step" : undefined} className="flex items-center gap-3.5 py-3.5">
                    <span className={cx("grid size-5 shrink-0 place-items-center", state === "done" ? "text-success" : "text-accent")}>
                      {state === "done" ? (
                        <Check className="size-5" />
                      ) : state === "active" ? (
                        <Loader2 className="size-5 animate-spin" />
                      ) : (
                        <span className="size-2 rounded-full bg-line-strong" />
                      )}
                    </span>
                    <div>
                      <p className={cx("text-[15px] font-semibold", state === "todo" && "text-muted")}>{s.label}</p>
                      <p className="text-[13px] text-muted">{s.sub}</p>
                    </div>
                  </li>
                );
              })}
            </ol>
          </Card>
          {netError != null ? (
            <Notice tone="warn" className="mt-4">
              {errorMessage(netError)} Still trying…
            </Notice>
          ) : (
            <p className="mt-4 text-center text-[13px] text-muted">This usually takes under a minute.</p>
          )}
          {!done && <NotifyWhenReady className="mt-4" />}
        </>
      )}
    </div>
  );
}
