"use client";

import { useEffect, useState } from "react";
import { useRouter } from "next/navigation";
import { Check, Loader2, Mic2, Music, RefreshCw, Scissors } from "lucide-react";
import type { Song } from "@songmate/shared";
import { api, ApiError, errorMessage, type JobView } from "@/lib/api";
import { cacheSong, keys } from "@/lib/data";
import { invalidate } from "@/lib/query";
import { WithSong } from "@/components/WithSong";
import { SongCover, EqBars } from "@/components/brand";
import { Button, LinkButton, Notice, cx } from "@/components/ui";

const STEPS = [
  { id: "composing", label: "Composing music", sub: "Instrumental in your key", icon: Music },
  { id: "recording_voices", label: "Recording AI voices", sub: "Male + female guide vocals", icon: Mic2 },
  { id: "splitting_parts", label: "Splitting parts", sub: "One vocal track per part", icon: Scissors },
] as const;

const POLL_MS = 1000;

export function GeneratingScreen({ id, jobId }: { id: string; jobId?: string }) {
  return <WithSong id={id}>{(song) => <Generating key={jobId ?? "none"} song={song} initialJobId={jobId} />}</WithSong>;
}

type Phase =
  | { kind: "idle" } // draft song, nothing started yet
  | { kind: "starting" }
  | { kind: "polling"; jobId: string }
  | { kind: "failed"; message: string }
  | { kind: "error"; error: unknown }; // couldn't start the job

function Generating({ song, initialJobId }: { song: Song; initialJobId?: string }) {
  const router = useRouter();
  // With no ?job= we either resume (a generating song: POST generate returns its running job)
  // or wait for the user to start (a draft).
  const [phase, setPhase] = useState<Phase>(() =>
    initialJobId ? { kind: "polling", jobId: initialJobId } : song.status === "generating" ? { kind: "starting" } : { kind: "idle" },
  );
  const [job, setJob] = useState<JobView | null>(null);
  const [netError, setNetError] = useState<unknown>(null);

  // A ready song has nothing to generate.
  useEffect(() => {
    if (!initialJobId && song.status === "ready") router.replace(`/app/songs/${song.id}`);
  }, [initialJobId, song.status, song.id, router]);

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
          timer = setTimeout(() => router.replace(`/app/songs/${song.id}`), 500);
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
          setPhase({ kind: "starting" });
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
  }, [pollId, song.id, router]);

  const done = job?.status === "done";
  const stepIndex = done ? STEPS.length : job ? Math.max(0, STEPS.findIndex((s) => s.id === job.step)) : 0;
  const progress = done ? 1 : (job?.progress ?? 0) / 100;
  const active = phase.kind === "polling" || phase.kind === "starting";

  return (
    <div className="flex min-h-[60vh] items-center">
      <div className="w-full max-w-md">
        <SongCover song={song} size="lg" className="mb-8" />
        <p className="flex items-center gap-2 text-xs text-muted">
          {active && <EqBars className="text-muted" />} {done ? "Ready" : phase.kind === "failed" || phase.kind === "error" ? "Stopped" : phase.kind === "idle" ? "Lyrics ready" : "Generating"}
        </p>
        <h1 className="mt-1 font-display text-3xl font-bold tracking-tight">{song.title}</h1>

        {phase.kind === "idle" ? (
          <div className="mt-8 space-y-3">
            <p className="text-sm text-muted">Music hasn&apos;t been generated for these lyrics yet.</p>
            <div className="flex flex-wrap gap-2">
              <Button onClick={() => setPhase({ kind: "starting" })}>Create music</Button>
              <LinkButton href={`/app/songs/${song.id}/edit`} variant="secondary">
                Back to lyrics
              </LinkButton>
            </div>
          </div>
        ) : phase.kind === "failed" || phase.kind === "error" ? (
          <div className="mt-8 space-y-4">
            <Notice tone="error">{phase.kind === "failed" ? phase.message : errorMessage(phase.error)}</Notice>
            <div className="flex flex-wrap gap-2">
              <Button
                onClick={() => {
                  setJob(null);
                  setPhase({ kind: "starting" });
                }}
              >
                <RefreshCw className="size-4" /> Try again
              </Button>
              <LinkButton href={`/app/songs/${song.id}/edit`} variant="secondary">
                Back to lyrics
              </LinkButton>
            </div>
          </div>
        ) : (
          <>
            <div className="mt-6 h-1 overflow-hidden rounded-full bg-line" role="progressbar" aria-valuemin={0} aria-valuemax={100} aria-valuenow={Math.round(progress * 100)}>
              <div className="h-full rounded-full bg-accent transition-[width] duration-700" style={{ width: `${Math.max(3, progress * 100)}%` }} />
            </div>
            <p className="mt-2 font-mono text-xs text-faint tabular-nums">{Math.round(progress * 100)}%</p>
            <ul className="mt-6 divide-y divide-line border-y border-line">
              {STEPS.map((s, i) => {
                const Icon = s.icon;
                const state = i < stepIndex ? "done" : i === stepIndex ? "active" : "todo";
                return (
                  <li key={s.id} className="flex items-center gap-3 py-3.5">
                    <span className={cx("shrink-0", state === "done" ? "text-success" : state === "active" ? "text-accent" : "text-faint")}>
                      {state === "done" ? <Check className="size-4" /> : state === "active" ? <Loader2 className="size-4 animate-spin" /> : <Icon className="size-4" />}
                    </span>
                    <div>
                      <p className={cx("font-semibold", state === "todo" && "text-faint")}>{s.label}</p>
                      <p className="text-xs text-muted">{s.sub}</p>
                    </div>
                  </li>
                );
              })}
            </ul>
            {netError != null && (
              <Notice tone="warn" className="mt-4">
                {errorMessage(netError)} Still trying…
              </Notice>
            )}
          </>
        )}
      </div>
    </div>
  );
}
