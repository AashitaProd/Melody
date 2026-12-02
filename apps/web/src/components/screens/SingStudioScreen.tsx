"use client";

import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import {
  ArrowLeft,
  Bot,
  Flag,
  Headphones,
  Loader2,
  Mic,
  MicOff,
  Minus,
  Pause,
  Play,
  Plus,
  Repeat,
  RotateCcw,
  X,
} from "lucide-react";
import {
  colors,
  formatMs,
  isUserLine,
  midiToName,
  partColor as partHex,
  transposeKey,
  type Exercise,
  type PitchSample,
  type SingChoice,
  type Song,
} from "@songmate/shared";
import { api, errorMessage } from "@/lib/api";
import { afterTake, keys, useVoiceProfile } from "@/lib/data";
import { invalidate, peekQuery, setQueryData } from "@/lib/query";
import { localPrefs, useLocalPrefs } from "@/lib/store";
import { recordings } from "@/lib/recordings";
import { SongPlayer, type PlaybackSource, type StemsStatus } from "@/lib/audio/synth";
import { useMicPitch } from "@/lib/audio/useMicPitch";
import type { PitchFrame } from "@/lib/audio/mic";
import { CHOICE_LABEL, defaultChoice, suggestedTranspose } from "@/lib/songs";
import { WithSong } from "@/components/WithSong";
import { Button, Card, Notice, Toggle, cx } from "@/components/ui";
import { c as tc, partColor, tint } from "@/lib/theme";

const CHOICES: SingChoice[] = ["male", "female", "both", "solo"];
const PAST_MS = 1800;
const VIEW_MS = 6000;
const LEAD_IN_MS = 700;

type TraceStatus = "ok" | "near" | "off" | "free";
interface TracePoint {
  t: number;
  midi: number;
  status: TraceStatus;
}
const STATUS_COLOR: Record<TraceStatus, string> = {
  ok: colors.success,
  near: colors.warning,
  off: colors.danger,
  free: "#C9C9E0",
};

export function SingStudioScreen({ id, part, line, tempo, transpose }: { id: string; part?: string; line?: string; tempo?: string; transpose?: string }) {
  const key = transpose == null ? NaN : Number(transpose);
  return (
    <WithSong id={id}>
      {(song) => (
        <Studio
          key={song.id}
          song={song}
          initialChoice={CHOICES.includes(part as SingChoice) ? (part as SingChoice) : undefined}
          initialLoopLine={song.lines.some((l) => l.id === line) ? line : undefined}
          initialTranspose={Number.isInteger(key) ? Math.max(-6, Math.min(6, key)) : undefined}
          initialTempo={tempo ? Math.max(0.75, Math.min(1.25, Number(tempo) || 1)) : undefined}
        />
      )}
    </WithSong>
  );
}

function Studio({
  song,
  initialChoice,
  initialLoopLine,
  initialTempo,
  initialTranspose,
}: {
  song: Song;
  initialChoice?: SingChoice;
  initialLoopLine?: string;
  initialTempo?: number;
  /** An explicit key (e.g. a catalog version): wins over the remembered and the suggested one. */
  initialTranspose?: number;
}) {
  const router = useRouter();
  const profile = useVoiceProfile();
  const { transposeBySong } = useLocalPrefs();
  const [choice, setChoice] = useState<SingChoice>(() => {
    const c = initialChoice ?? defaultChoice(song, profile);
    return song.isDuet ? c : "solo";
  });
  const [transpose, setTranspose] = useState(() => initialTranspose ?? transposeBySong[song.id] ?? suggestedTranspose(song, choice, profile));
  const [tempo, setTempo] = useState(initialTempo ?? 1);
  const [guideOwn, setGuideOwn] = useState(false);
  const [click, setClick] = useState(false);
  const [loopLineId, setLoopLineId] = useState<string | null>(initialLoopLine ?? null);
  const [playing, setPlaying] = useState(false);
  const [pos, setPos] = useState(() => {
    const l = song.lines.find((x) => x.id === initialLoopLine);
    return l ? Math.max(0, l.startMs - LEAD_IN_MS) : 0;
  });
  const [showPhones, setShowPhones] = useState(true);
  const [notice, setNotice] = useState<string | null>(null);
  const [finishing, setFinishing] = useState(false);
  const [useStems, setUseStems] = useState(true);
  const [source, setSource] = useState<PlaybackSource | null>(null);
  const hasAudio = Boolean(song.audio?.instrumental);

  const playerRef = useRef<SongPlayer | null>(null);
  const posRef = useRef(pos);
  const samplesRef = useRef<PitchSample[]>([]);
  const traceRef = useRef<TracePoint[]>([]);
  const maxPosRef = useRef(0);
  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const lyricsRef = useRef<HTMLDivElement | null>(null);
  const recorderRef = useRef<MediaRecorder | null>(null);
  const chunksRef = useRef<Blob[]>([]);
  const finishRef = useRef<(auto: boolean) => void>(() => {});

  const loopLine = useMemo(() => song.lines.find((l) => l.id === loopLineId) ?? null, [song.lines, loopLineId]);
  const loopRange = useMemo<[number, number] | null>(() => (loopLine ? [Math.max(0, loopLine.startMs - LEAD_IN_MS), loopLine.endMs + 150] : null), [loopLine]);

  /** The user's target notes (untransposed) in time order. */
  const userNotes = useMemo(
    () => song.lines.filter((l) => isUserLine(l.part, choice)).flatMap((l) => l.notes.map((n) => ({ ...n, part: l.part }))),
    [song.lines, choice],
  );
  const partnerNotes = useMemo(
    () => song.lines.filter((l) => !isUserLine(l.part, choice)).flatMap((l) => l.notes.map((n) => ({ ...n, part: l.part }))),
    [song.lines, choice],
  );
  const midiSpan = useMemo(() => {
    const src = userNotes.length ? userNotes : partnerNotes;
    const ms = src.map((n) => n.midi);
    return { lo: Math.min(...ms) - 4, hi: Math.max(...ms) + 4 };
  }, [userNotes, partnerNotes]);

  const transposeRef = useRef(transpose);
  useEffect(() => {
    transposeRef.current = transpose;
  }, [transpose]);

  const targetAt = useCallback(
    (t: number) => {
      const n = userNotes.find((x) => t >= x.startMs && t < x.startMs + x.durMs);
      return n ? n.midi + transposeRef.current : null;
    },
    [userNotes],
  );

  // ---- mic → samples + trace ----
  const onFrame = useCallback(
    (f: PitchFrame) => {
      const p = playerRef.current;
      if (!p?.playing) return;
      const t = p.positionMs;
      samplesRef.current.push({ tMs: Math.round(t), hz: f.hz });
      if (f.midi == null) return;
      const target = targetAt(t);
      const ref = target ?? (midiSpan.lo + midiSpan.hi) / 2 + transposeRef.current;
      const folded = f.midi + 12 * Math.round((ref - f.midi) / 12);
      let status: TraceStatus = "free";
      if (target != null) {
        const cents = Math.abs(folded - target) * 100;
        status = cents <= 50 ? "ok" : cents <= 100 ? "near" : "off";
      }
      const tr = traceRef.current;
      tr.push({ t, midi: folded, status });
      if (tr.length > 600) tr.splice(0, tr.length - 600);
    },
    [targetAt, midiSpan],
  );
  const mic = useMicPitch(onFrame);

  const [stemsStatus, setStemsStatus] = useState<StemsStatus>("none");
  const newPlayer = (preferStems: boolean) => {
    const p: SongPlayer = new SongPlayer(
      song,
      { choice, transpose, tempo, guideOwn, click, preferStems },
      async (tr, te) => (await api.audioVariant(song.id, tr, te)).audio,
      () => setStemsStatus(p.stemsStatus),
    );
    return p;
  };
  const getPlayer = () => {
    if (!playerRef.current) playerRef.current = newPlayer(useStems);
    return playerRef.current;
  };

  // Start downloading the generated stems (in the suggested key) right away so the first play is quick.
  useEffect(() => {
    if (!hasAudio) return;
    if (!playerRef.current) playerRef.current = newPlayer(true);
    playerRef.current.preload();
    // Only on mount: later option changes go through updatePlayer().
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // ---- canvas ----
  const draw = useCallback(
    (t: number) => {
      const canvas = canvasRef.current;
      if (!canvas) return;
      const dpr = window.devicePixelRatio || 1;
      const cw = canvas.clientWidth;
      const ch = canvas.clientHeight;
      if (canvas.width !== Math.round(cw * dpr) || canvas.height !== Math.round(ch * dpr)) {
        canvas.width = Math.round(cw * dpr);
        canvas.height = Math.round(ch * dpr);
      }
      const g = canvas.getContext("2d");
      if (!g) return;
      g.setTransform(dpr, 0, 0, dpr, 0, 0);
      g.clearRect(0, 0, cw, ch);
      const tr = transposeRef.current;
      const lo = midiSpan.lo + tr;
      const hi = midiSpan.hi + tr;
      const pad = 14;
      const rowH = (ch - pad * 2) / (hi - lo);
      const y = (m: number) => ch - pad - (m - lo) * rowH;
      const playX = cw * 0.3;
      const pxPerMs = cw / VIEW_MS;
      const x = (ms: number) => playX + (ms - t) * pxPerMs;

      // grid
      g.font = `10px ${getComputedStyle(document.documentElement).getPropertyValue("--font-code").trim() || "ui-monospace"}, monospace`;
      for (let m = Math.ceil(lo); m <= hi; m++) {
        const isC = ((m % 12) + 12) % 12 === 0;
        g.strokeStyle = isC ? "rgba(255,255,255,0.10)" : "rgba(255,255,255,0.035)";
        g.beginPath();
        g.moveTo(0, y(m));
        g.lineTo(cw, y(m));
        g.stroke();
        if (isC || m === Math.ceil(lo) + 1) {
          g.fillStyle = "rgba(160,160,190,0.6)";
          g.fillText(midiToName(m), 6, y(m) - 3);
        }
      }

      // loop region
      if (loopRange) {
        g.fillStyle = "rgba(158,162,242,0.08)";
        g.fillRect(x(loopRange[0]), 0, (loopRange[1] - loopRange[0]) * pxPerMs, ch);
      }

      const bar = (n: { midi: number; startMs: number; durMs: number }, color: string, alpha: number, hFrac: number) => {
        const x0 = x(n.startMs);
        const x1 = x(n.startMs + n.durMs);
        if (x1 < 0 || x0 > cw) return;
        const h = Math.max(5, rowH * hFrac);
        g.globalAlpha = alpha;
        g.fillStyle = color;
        g.beginPath();
        g.roundRect(x0, y(n.midi + tr) - h / 2, Math.max(4, x1 - x0 - 2), h, h / 2);
        g.fill();
        g.globalAlpha = 1;
      };
      for (const n of partnerNotes) bar(n, partHex[n.part], 0.16, 0.45);
      for (const n of userNotes) {
        const active = t >= n.startMs && t < n.startMs + n.durMs;
        bar(n, partHex[n.part], active ? 1 : 0.55, 0.8);
        if (active) {
          g.shadowColor = partHex[n.part];
          g.shadowBlur = 16;
          bar(n, partHex[n.part], 0.5, 0.8);
          g.shadowBlur = 0;
        }
      }

      // live pitch trace
      const pts = traceRef.current;
      g.lineWidth = 3;
      g.lineCap = "round";
      for (let i = 1; i < pts.length; i++) {
        const a = pts[i - 1];
        const b = pts[i];
        if (b.t < t - PAST_MS - 200 || b.t - a.t > 160 || b.t < a.t || b.t > t + 100) continue;
        g.strokeStyle = STATUS_COLOR[b.status];
        g.beginPath();
        g.moveTo(x(a.t), y(a.midi));
        g.lineTo(x(b.t), y(b.midi));
        g.stroke();
      }
      const last = pts.at(-1);
      if (last && Math.abs(last.t - t) < 160) {
        g.fillStyle = STATUS_COLOR[last.status];
        g.shadowColor = STATUS_COLOR[last.status];
        g.shadowBlur = 14;
        g.beginPath();
        g.arc(x(last.t), y(last.midi), 6, 0, Math.PI * 2);
        g.fill();
        g.shadowBlur = 0;
      }

      // playhead (dark-theme accent; the canvas always sits on the dark stage)
      g.fillStyle = "rgba(240,112,63,0.85)";
      g.fillRect(playX - 1, 0, 2, ch);
    },
    [midiSpan, userNotes, partnerNotes, loopRange],
  );

  // ---- animation loop: clock, loop wrap, auto-finish, redraw ----
  useEffect(() => {
    let raf = 0;
    let lastUi = 0;
    const tick = (now: number) => {
      const p = playerRef.current;
      if (p?.playing) {
        const t = p.positionMs;
        posRef.current = t;
        maxPosRef.current = Math.max(maxPosRef.current, t);
        if (t >= p.endMs) {
          if (loopRange) {
            traceRef.current = [];
            void p.play(loopRange[0], loopRange[1]);
          } else {
            finishRef.current(true);
          }
        }
      }
      draw(posRef.current);
      if (now - lastUi > 80) {
        lastUi = now;
        setPos(posRef.current);
        if (p?.playing) setSource(p.source);
      }
      raf = requestAnimationFrame(tick);
    };
    raf = requestAnimationFrame(tick);
    return () => cancelAnimationFrame(raf);
  }, [draw, loopRange]);

  // ---- active line + karaoke scroll ----
  const activeIdx = useMemo(() => {
    let idx = -1;
    song.lines.forEach((l, i) => {
      if (pos >= l.startMs - 250) idx = i;
    });
    return idx;
  }, [pos, song.lines]);

  useEffect(() => {
    const box = lyricsRef.current;
    const el = box?.querySelector<HTMLElement>(`[data-line="${Math.max(0, activeIdx)}"]`);
    if (box && el) box.scrollTo({ top: el.offsetTop - box.clientHeight / 2 + el.clientHeight / 2, behavior: "smooth" });
  }, [activeIdx]);

  // ---- recording ----
  const startRecorder = () => {
    const stream = mic.getStream();
    if (!stream || typeof MediaRecorder === "undefined") return;
    if (recorderRef.current) {
      if (recorderRef.current.state === "paused") recorderRef.current.resume();
      return;
    }
    try {
      const rec = new MediaRecorder(stream);
      chunksRef.current = [];
      rec.ondataavailable = (e) => e.data.size && chunksRef.current.push(e.data);
      rec.start(1000);
      recorderRef.current = rec;
    } catch {
      // Recording is optional; scoring still works from live pitch.
    }
  };
  const stopRecorder = (): Promise<string | null> =>
    new Promise((resolve) => {
      const rec = recorderRef.current;
      recorderRef.current = null;
      if (!rec || rec.state === "inactive") return resolve(null);
      const timeout = setTimeout(() => resolve(null), 1500);
      rec.onstop = () => {
        clearTimeout(timeout);
        const blob = new Blob(chunksRef.current, { type: rec.mimeType || "audio/webm" });
        resolve(blob.size ? URL.createObjectURL(blob) : null);
      };
      rec.stop();
    });
  const discardRecorder = () => {
    const rec = recorderRef.current;
    recorderRef.current = null;
    chunksRef.current = [];
    if (rec && rec.state !== "inactive") {
      rec.onstop = null;
      rec.stop();
    }
  };

  // ---- transport ----
  const play = async () => {
    setNotice(null);
    if (!mic.listening) await mic.start();
    const p = getPlayer();
    let from = posRef.current;
    let to = song.durationMs;
    if (loopRange) {
      if (from < loopRange[0] || from >= loopRange[1]) from = loopRange[0];
      to = loopRange[1];
    } else if (from >= song.durationMs - 100) from = 0;
    try {
      await p.play(from, to);
    } catch {
      setNotice("Your browser blocked audio playback. Tap play again.");
      return;
    }
    startRecorder();
    setPlaying(true);
  };
  const pause = () => {
    playerRef.current?.pause();
    if (recorderRef.current?.state === "recording") recorderRef.current.pause();
    setPlaying(false);
  };
  const seek = (ms: number) => {
    posRef.current = ms;
    setPos(ms);
    traceRef.current = [];
    const p = playerRef.current;
    if (p) void p.seek(ms, loopRange ? loopRange[1] : song.durationMs);
  };
  const restart = () => {
    samplesRef.current = [];
    traceRef.current = [];
    maxPosRef.current = 0;
    discardRecorder();
    const start = loopRange ? loopRange[0] : 0;
    seek(start);
    if (playing) startRecorder();
  };

  const updatePlayer = (patch: Partial<{ transpose: number; tempo: number; guideOwn: boolean; click: boolean; choice: SingChoice; preferStems: boolean }>) => {
    const p = playerRef.current;
    if (!p) return;
    void p.update(patch);
    setStemsStatus(p.stemsStatus);
  };

  const toggleLoop = () => {
    if (loopLineId) {
      setLoopLineId(null);
      const p = playerRef.current;
      if (p?.playing) void p.play(p.positionMs, song.durationMs);
      return;
    }
    const t = posRef.current;
    const current =
      song.lines.find((l) => t >= l.startMs - LEAD_IN_MS && t < l.endMs && isUserLine(l.part, choice)) ??
      song.lines.find((l) => l.startMs >= t && isUserLine(l.part, choice)) ??
      song.lines[Math.max(0, activeIdx)];
    if (!current) return;
    setLoopLineId(current.id);
    const a = Math.max(0, current.startMs - LEAD_IN_MS);
    const b = current.endMs + 150;
    traceRef.current = [];
    const p = playerRef.current;
    if (p?.playing) void p.play(t >= a && t < b ? t : a, b);
    else seek(a);
  };

  const changeChoice = (c: SingChoice) => {
    setChoice(c);
    const shift = suggestedTranspose(song, c, profile);
    setTranspose(shift);
    samplesRef.current = [];
    traceRef.current = [];
    updatePlayer({ choice: c, transpose: shift });
  };

  const finish = async (auto: boolean) => {
    if (finishing) return;
    playerRef.current?.pause();
    setPlaying(false);
    const samples = samplesRef.current;
    const voiced = samples.filter((s) => s.hz != null).length;
    if (voiced < 8) {
      discardRecorder();
      setNotice(
        mic.error
          ? "We couldn't score this take because the microphone isn't available."
          : auto
            ? "The song finished, but we didn't hear any singing. Check your mic and try again."
            : "We didn't hear any singing yet. Sing along, then press Finish.",
      );
      if (auto) seek(loopRange ? loopRange[0] : 0);
      return;
    }
    setFinishing(true);
    setNotice(null);
    if (recorderRef.current?.state === "recording") recorderRef.current.pause();
    const durationMs = Math.round(Math.min(song.durationMs, maxPosRef.current));
    let take;
    try {
      // Samples are on the song timeline (ms from song start, tempo already undone by the player).
      take = await api.createTake({
        songId: song.id,
        choice,
        transpose: Math.max(-12, Math.min(12, Math.round(transpose))),
        samples: samples.slice(-90_000).map((s) => ({ tMs: Math.max(0, s.tMs), hz: s.hz != null && s.hz > 0 ? s.hz : null })),
        durationMs,
      });
    } catch (err) {
      // Keep the samples and the recording so the user can press Finish again.
      setNotice(`${errorMessage(err)} Your take is still here: press Finish to try again.`);
      setFinishing(false);
      return;
    }
    // Play the recording from this tab right away; upload it in the background (lib/recordings.ts).
    const url = await stopRecorder();
    if (url) {
      recordings.set(take.id, url);
      void recordings.upload(take.id).then((t) => t && afterTake(t));
    }
    mic.stop();
    afterTake(take);
    localPrefs.setTranspose(song.id, transpose);
    if (loopLine) {
      // Practising a line from the coach plan counts as doing that exercise.
      const plan = peekQuery<Exercise[]>(keys.plan) ?? [];
      const due = plan.filter((e) => e.lineId === loopLine.id && !e.done);
      if (due.length) {
        setQueryData<Exercise[]>(keys.plan, (prev) => prev?.map((e) => (due.some((d) => d.id === e.id) ? { ...e, done: true } : e)));
        void Promise.allSettled(due.map((e) => api.setExerciseDone(e.id, true))).then(() => invalidate(keys.plan));
      }
    }
    router.push(`/app/takes/${take.id}`);
  };
  useEffect(() => {
    finishRef.current = (auto) => void finish(auto);
  });

  // Space toggles play; cleanup on unmount.
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.code !== "Space" || (e.target as HTMLElement)?.closest("input,textarea,select,button")) return;
      e.preventDefault();
      document.getElementById("sm-play")?.click();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, []);
  useEffect(
    () => () => {
      playerRef.current?.dispose();
      const rec = recorderRef.current;
      if (rec && rec.state !== "inactive") rec.stop();
    },
    [],
  );

  // ---- derived UI ----
  const liveMidi = mic.frame.midi;
  const liveNote = userNotes.find((x) => pos >= x.startMs && pos < x.startMs + x.durMs);
  const liveTarget = liveNote ? liveNote.midi + transpose : null;
  const liveFolded = liveMidi != null && liveTarget != null ? liveMidi + 12 * Math.round((liveTarget - liveMidi) / 12) : null;
  const liveCents = liveFolded != null && liveTarget != null ? Math.round((liveFolded - liveTarget) * 100) : null;
  const liveColor = liveCents == null ? tc.text : Math.abs(liveCents) <= 50 ? tc.success : Math.abs(liveCents) <= 100 ? tc.warning : tc.danger;
  const nextMine = song.lines.find((l) => l.startMs > pos && isUserLine(l.part, choice));
  const inMine = song.lines.some((l) => pos >= l.startMs && pos < l.endMs && isUserLine(l.part, choice));
  const countdown = !inMine && nextMine && playing ? Math.ceil((nextMine.startMs - pos) / 1000 / tempo) : null;
  const choices = song.isDuet ? CHOICES : (["solo"] as SingChoice[]);

  return (
    <div className="animate-fade-up -mt-2 pb-24 lg:pb-0">
      {/* Header */}
      <div className="mb-5 flex flex-wrap items-center gap-3">
        <Link
          href={`/app/songs/${song.id}`}
          className="grid size-10 place-items-center rounded-lg border border-line bg-card text-muted transition-colors duration-150 hover:border-line-strong hover:text-fg"
          aria-label="Back to song"
        >
          <ArrowLeft className="size-5" />
        </Link>
        <div className="min-w-0 flex-1">
          <h1 className="truncate font-display text-xl font-bold tracking-tight sm:text-2xl">{song.title}</h1>
          <p className="text-xs text-muted">
            Key <span className="font-mono tabular-nums">{transposeKey(song.key, transpose)}</span> ·{" "}
            <span className="font-mono tabular-nums">{Math.round(song.bpm * tempo)}</span> bpm · {CHOICE_LABEL[choice]}
            {loopLine && <span className="text-accent"> · Looping one line</span>}
          </p>
        </div>
        <Button variant="secondary" onClick={() => void finish(false)} disabled={finishing}>
          {finishing ? <Loader2 className="size-4 animate-spin" /> : <Flag className="size-4" />} Finish
        </Button>
      </div>

      {showPhones && (
        <div className="mb-4 flex items-center gap-3 rounded-lg border border-line bg-card px-4 py-3 text-sm">
          <Headphones className="size-4 shrink-0 text-muted" />
          <span className="flex-1">
            <span className="font-semibold">Wear headphones</span>
            <span className="text-muted"> so the mic hears only you, not the AI partner.</span>
          </span>
          <button type="button" onClick={() => setShowPhones(false)} aria-label="Dismiss" className="text-faint transition-colors hover:text-fg">
            <X className="size-4" />
          </button>
        </div>
      )}
      {mic.error && (
        <Notice tone="error" className="mb-4">
          <span className="font-semibold">Mic unavailable.</span> <span className="text-muted">{mic.error} You can still listen and sing along, but we can&apos;t score this take.</span>
        </Notice>
      )}
      {notice && (
        <Notice tone="warn" className="mb-4">
          {notice}
        </Notice>
      )}

      <div className="grid gap-5 lg:grid-cols-[1fr_300px]">
        <div className="min-w-0 space-y-5">
          {/* Pitch canvas: always on the dark stage, since <canvas> draws with fixed colours */}
          <Card data-theme="dark" className="relative overflow-hidden p-0 text-fg">
            <canvas ref={canvasRef} className="block h-52 w-full sm:h-64" aria-label="Live pitch: target notes and your voice" role="img" />
            <div className="pointer-events-none absolute top-3 right-3 flex items-center gap-2 rounded-md border border-line bg-bg/90 px-2.5 py-1">
              {mic.listening ? <Mic className="size-3.5 text-success" /> : <MicOff className="size-3.5 text-faint" />}
              <span className="font-mono text-base font-semibold tabular-nums" style={{ color: liveColor }}>
                {liveMidi != null ? midiToName(liveMidi) : "–"}
              </span>
              {liveCents != null && (
                <span className="font-mono text-xs tabular-nums" style={{ color: liveColor }}>
                  {liveCents > 0 ? "+" : ""}
                  {liveCents}¢
                </span>
              )}
            </div>
            <div className="pointer-events-none absolute bottom-2 left-3 flex gap-3 text-[11px] text-muted">
              <span className="flex items-center gap-1">
                <span className="size-2 rounded-full bg-success" /> on pitch
              </span>
              <span className="flex items-center gap-1">
                <span className="size-2 rounded-full bg-warning" /> close
              </span>
              <span className="flex items-center gap-1">
                <span className="size-2 rounded-full bg-danger" /> off
              </span>
            </div>
          </Card>

          {/* Karaoke lyrics */}
          <Card data-theme="dark" className="relative overflow-hidden p-0 text-fg">
            <div className="pointer-events-none absolute inset-x-0 top-0 z-10 h-16 bg-gradient-to-b from-card to-transparent" />
            <div className="pointer-events-none absolute inset-x-0 bottom-0 z-10 h-16 bg-gradient-to-t from-card to-transparent" />
            {countdown != null && countdown <= 4 && countdown > 0 && (
              <div className="absolute top-3 left-1/2 z-20 -translate-x-1/2 rounded-md bg-accent px-2.5 py-1 text-xs font-semibold text-accent-ink">
                Your line in <span className="font-mono tabular-nums">{countdown}</span>…
              </div>
            )}
            <div ref={lyricsRef} className="scrollbar-none relative h-72 overflow-y-auto px-5 py-24 sm:h-80 sm:px-8">
              {song.lines.map((l, i) => {
                const mine = isUserLine(l.part, choice);
                const active = i === activeIdx && pos < l.endMs + 300;
                const progress = active ? Math.max(0, Math.min(1, (pos - l.startMs) / (l.endMs - l.startMs - 200))) : 0;
                const color = song.isDuet ? partColor[l.part] : tc.text;
                const looping = l.id === loopLineId;
                return (
                  <button
                    type="button"
                    key={l.id}
                    data-line={i}
                    onClick={() => seek(Math.max(0, l.startMs - LEAD_IN_MS))}
                    className={cx(
                      "block w-full rounded-lg px-3 py-2.5 text-left transition-opacity duration-200",
                      active ? "" : "opacity-70 hover:opacity-90",
                      looping && "ring-1 ring-accent/60",
                    )}
                  >
                    <span className="mb-1 flex items-center gap-2 text-[11px] font-medium">
                      {mine ? (
                        <span className="flex items-center gap-1.5" style={{ color }}>
                          <span className="size-1.5 rounded-full" style={{ background: color }} /> Your part
                        </span>
                      ) : (
                        <span className="flex items-center gap-1 text-faint">
                          <Bot className="size-3" /> AI {l.part === "both" ? "" : l.part}
                        </span>
                      )}
                      {looping && <Repeat className="size-3 text-accent" />}
                    </span>
                    <span
                      className={cx("block font-display leading-snug font-semibold", active ? "text-2xl sm:text-3xl" : "text-lg sm:text-xl")}
                      style={
                        active
                          ? {
                              backgroundImage: `linear-gradient(90deg, ${color} ${progress * 100}%, ${tint(tc.text, 55)} ${progress * 100}%)`,
                              WebkitBackgroundClip: "text",
                              backgroundClip: "text",
                              color: "transparent",
                            }
                          : { color: mine ? color : tc.muted }
                      }
                    >
                      {l.text}
                    </span>
                  </button>
                );
              })}
            </div>
          </Card>
        </div>

        {/* Controls */}
        <div className="space-y-4">
          <Card className="space-y-5 p-5">
            {choices.length > 1 && (
              <div>
                <p className="mb-2 text-xs text-muted">I&apos;m singing</p>
                <div className="grid grid-cols-4 gap-1 rounded-lg border border-line bg-elevated p-1">
                  {choices.map((c) => (
                    <button
                      key={c}
                      type="button"
                      onClick={() => changeChoice(c)}
                      aria-pressed={choice === c}
                      className={cx(
                        "rounded-md py-1.5 text-xs font-semibold capitalize transition-colors duration-150",
                        choice === c ? "bg-card text-fg shadow-card" : "text-muted hover:text-fg",
                      )}
                      style={choice === c && c !== "solo" ? { color: partColor[c] } : undefined}
                    >
                      {c}
                    </button>
                  ))}
                </div>
              </div>
            )}
            <div>
              <div className="mb-2 flex items-center justify-between">
                <p className="text-xs text-muted">Key</p>
                <span className="font-mono text-sm font-semibold tabular-nums">{transposeKey(song.key, transpose)}</span>
              </div>
              <div className="flex items-center gap-2">
                <Button
                  variant="secondary"
                  size="sm"
                  aria-label="Transpose down"
                  disabled={transpose <= -6}
                  onClick={() => {
                    setTranspose(transpose - 1);
                    updatePlayer({ transpose: transpose - 1 });
                  }}
                >
                  <Minus className="size-4" />
                </Button>
                <span className="flex-1 text-center font-mono text-sm tabular-nums">
                  {transpose > 0 ? "+" : ""}
                  {transpose} st
                </span>
                <Button
                  variant="secondary"
                  size="sm"
                  aria-label="Transpose up"
                  disabled={transpose >= 6}
                  onClick={() => {
                    setTranspose(transpose + 1);
                    updatePlayer({ transpose: transpose + 1 });
                  }}
                >
                  <Plus className="size-4" />
                </Button>
              </div>
            </div>
            <div>
              <div className="mb-2 flex items-center justify-between">
                <label htmlFor="tempo" className="text-xs text-muted">
                  Tempo
                </label>
                <span className="font-mono text-sm tabular-nums">{tempo.toFixed(2)}×</span>
              </div>
              <input
                id="tempo"
                type="range"
                min={0.75}
                max={1.25}
                step={0.05}
                value={tempo}
                onChange={(e) => {
                  const v = Number(e.target.value);
                  setTempo(v);
                  updatePlayer({ tempo: v });
                }}
                className="sm-range w-full"
              />
            </div>
            <div className="flex flex-col gap-3">
              <Toggle
                checked={guideOwn}
                onChange={(v) => {
                  setGuideOwn(v);
                  updatePlayer({ guideOwn: v });
                }}
                label="Guide vocal for my part"
              />
              <Toggle
                checked={click}
                onChange={(v) => {
                  setClick(v);
                  updatePlayer({ click: v });
                }}
                label="Metronome click"
              />
              {hasAudio && (
                <Toggle
                  checked={useStems}
                  onChange={(v) => {
                    setUseStems(v);
                    updatePlayer({ preferStems: v });
                  }}
                  label="Use generated track"
                />
              )}
            </div>
            {hasAudio && useStems && stemsStatus === "loading" && (transpose !== 0 || tempo !== 1) && (
              <p className="text-xs text-faint">
                Preparing the generated track in {transposeKey(song.key, transpose)} at {tempo.toFixed(2)}×. The built-in synth plays until it&apos;s ready.
              </p>
            )}
            {hasAudio && useStems && stemsStatus === "failed" && (
              <p className="text-xs text-faint">Couldn&apos;t prepare the generated track at this key and speed, so the built-in synth is playing.</p>
            )}
            {playing && source && (
              <p className="text-xs text-faint">Playing: {source === "stems" ? "generated track" : "built-in synth"}</p>
            )}
            <Button variant={loopLineId ? "primary" : "secondary"} className="w-full" onClick={toggleLoop}>
              <Repeat className="size-4" /> {loopLineId ? "Stop looping line" : "A-B loop this line"}
            </Button>
          </Card>
          <p className="hidden px-1 text-xs text-faint lg:block">Tip: press Space to play or pause. Click any lyric line to jump to it.</p>
        </div>
      </div>

      {/* Transport */}
      <div className="fixed inset-x-0 bottom-0 z-40 border-t border-line bg-bg px-4 pt-3 pb-[max(0.75rem,env(safe-area-inset-bottom))] lg:static lg:mt-5 lg:rounded-xl lg:border lg:bg-card lg:px-6 lg:py-4">
        <div className="mx-auto flex max-w-6xl items-center gap-3 sm:gap-5">
          <button type="button" onClick={restart} aria-label="Restart" className="grid size-11 shrink-0 place-items-center rounded-full text-muted transition-colors duration-150 hover:bg-fg/5 hover:text-fg">
            <RotateCcw className="size-5" />
          </button>
          <button
            id="sm-play"
            type="button"
            onClick={() => (playing ? pause() : void play())}
            aria-label={playing ? "Pause" : "Play"}
            disabled={finishing || mic.status === "starting"}
            className={cx(
              "grid size-14 shrink-0 place-items-center rounded-full bg-accent text-accent-ink transition-colors duration-150 hover:bg-accent/90 active:scale-[0.98]",
              playing && "animate-pulse-ring",
            )}
          >
            {mic.status === "starting" ? <Loader2 className="size-6 animate-spin" /> : playing ? <Pause className="size-6 fill-current" /> : <Play className="ml-0.5 size-6 fill-current" />}
          </button>
          <span className="w-10 shrink-0 text-right font-mono text-xs text-muted tabular-nums">{formatMs(pos)}</span>
          <input
            type="range"
            min={0}
            max={song.durationMs}
            step={100}
            value={Math.min(pos, song.durationMs)}
            onChange={(e) => seek(Number(e.target.value))}
            aria-label="Song position"
            className="sm-range min-w-0 flex-1"
            style={{ background: `linear-gradient(90deg, ${tc.accent} ${(pos / song.durationMs) * 100}%, ${tc.border} ${(pos / song.durationMs) * 100}%)` }}
          />
          <span className="w-10 shrink-0 font-mono text-xs text-muted tabular-nums">{formatMs(song.durationMs)}</span>
          <button
            type="button"
            onClick={toggleLoop}
            aria-label="Toggle A-B loop"
            aria-pressed={!!loopLineId}
            className={cx(
              "grid size-11 shrink-0 place-items-center rounded-full transition-colors duration-150",
              loopLineId ? "bg-accent/10 text-accent" : "text-muted hover:bg-fg/5 hover:text-fg",
            )}
          >
            <Repeat className="size-5" />
          </button>
        </div>
      </div>
    </div>
  );
}
