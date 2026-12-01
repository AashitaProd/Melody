"use client";

import { useCallback, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { ArrowLeft, ArrowRight, Check, Info, Loader2, Mic, MicOff, RotateCcw, ShieldCheck, Square } from "lucide-react";
import { midiToName, mockProfile, VOICE_TYPE_RANGES, type PitchSample, type VoiceProfile } from "@songmate/shared";
import { api, isApiError, type MeResponse } from "@/lib/api";
import { keys, useVoiceProfile } from "@/lib/data";
import { invalidate, setQueryData } from "@/lib/query";
import { InlineError } from "@/components/ApiState";
import { useMicPitch } from "@/lib/audio/useMicPitch";
import type { PitchFrame } from "@/lib/audio/mic";
import { PianoRange } from "@/components/PianoRange";
import { PitchMeter } from "@/components/PitchMeter";
import { Button, Card, Notice, cx } from "@/components/ui";

type Step = "intro" | "consent" | "range" | "result";
const STEPS: Step[] = ["intro", "consent", "range", "result"];
const PHRASE = "I'm singing in my own voice, and I'm ready to make music with SongMate.";
const CONSENT_NEEDED_MS = 2500;
/** A note counts as "stable" after this many consecutive frames on the same semitone (~240 ms). */
const STABLE_FRAMES = 6;
/** POST /api/voice/analyze accepts at most this many samples. */
const MAX_SAMPLES = 90_000;

interface RangeCapture {
  low: number | null;
  high: number | null;
  deviations: number[];
}

export function VoiceTestScreen() {
  const router = useRouter();
  const profile = useVoiceProfile();
  const [step, setStep] = useState<Step>("intro");
  const [agreed, setAgreed] = useState(false);
  const [voicedMs, setVoicedMs] = useState(0);
  const [range, setRange] = useState<RangeCapture>({ low: null, high: null, deviations: [] });
  const [result, setResult] = useState<VoiceProfile | null>(null);
  const [isSample, setIsSample] = useState(false);
  const [analyzing, setAnalyzing] = useState(false);
  const [analyzeError, setAnalyzeError] = useState<unknown>(null);
  const [saving, setSaving] = useState(false);
  const [saveError, setSaveError] = useState<unknown>(null);
  const mode = useRef<"consent" | "range" | null>(null);
  /** Raw pitch track of the range slide, sent to POST /api/voice/analyze. */
  const samples = useRef<PitchSample[]>([]);
  const rangeStart = useRef(0);
  const run = useRef<{ midi: number; count: number; cents: number[] }>({ midi: -1, count: 0, cents: [] });

  const onFrame = useCallback((f: PitchFrame) => {
    if (mode.current === "consent") {
      if (f.hz != null) setVoicedMs((v) => Math.min(CONSENT_NEEDED_MS, v + 40));
      return;
    }
    if (mode.current !== "range") return;
    if (samples.current.length < MAX_SAMPLES) samples.current.push({ tMs: Math.max(0, Math.round(performance.now() - rangeStart.current)), hz: f.hz != null && f.hz > 0 ? f.hz : null });
    if (f.midi == null || f.midi < 33 || f.midi > 96) {
      run.current = { midi: -1, count: 0, cents: [] };
      return;
    }
    const nearest = Math.round(f.midi);
    const r = run.current;
    if (nearest === r.midi) {
      r.count++;
      r.cents.push((f.midi - nearest) * 100);
    } else {
      run.current = { midi: nearest, count: 1, cents: [(f.midi - nearest) * 100] };
    }
    if (run.current.count === STABLE_FRAMES) {
      const cents = run.current.cents;
      const mean = cents.reduce((a, b) => a + b, 0) / cents.length;
      const sd = Math.sqrt(cents.reduce((a, b) => a + (b - mean) ** 2, 0) / cents.length);
      setRange((prev) => ({
        low: prev.low == null ? nearest : Math.min(prev.low, nearest),
        high: prev.high == null ? nearest : Math.max(prev.high, nearest),
        deviations: [...prev.deviations.slice(-80), sd],
      }));
    }
  }, []);

  const mic = useMicPitch(onFrame);

  const go = (s: Step) => {
    mic.stop();
    mode.current = null;
    setStep(s);
  };

  const listen = async (m: "consent" | "range") => {
    mode.current = m;
    if (m === "range") {
      run.current = { midi: -1, count: 0, cents: [] };
      samples.current = [];
      rangeStart.current = performance.now();
      setAnalyzeError(null);
      setRange({ low: null, high: null, deviations: [] });
    } else setVoicedMs(0);
    const ok = await mic.start();
    if (!ok) mode.current = null;
  };

  // The server works out range, comfort zone, voice type and stability from the raw pitch track.
  const finishRange = async () => {
    mic.stop();
    mode.current = null;
    setAnalyzing(true);
    setAnalyzeError(null);
    try {
      const a = await api.analyzeVoice(samples.current);
      setResult({ ...a.profile, accuracy: profile?.accuracy ?? a.profile.accuracy, consentVerified: agreed && voicedMs >= CONSENT_NEEDED_MS });
      setIsSample(false);
      setSaveError(null);
      setStep("result");
    } catch (err) {
      setAnalyzeError(err);
    } finally {
      setAnalyzing(false);
    }
  };

  const applySample = () => {
    mic.stop();
    mode.current = null;
    // A made-up profile for trying the app without a mic. It isn't the user's voice, so no consent.
    setResult({ ...mockProfile, consentVerified: false, updatedAt: new Date().toISOString() });
    setIsSample(true);
    setSaveError(null);
    setStep("result");
  };

  // PUT /api/profile/voice. userId/updatedAt are set by the server.
  const save = async () => {
    if (!result) return;
    setSaving(true);
    setSaveError(null);
    try {
      const saved = await api.saveVoiceProfile({
        lowestMidi: result.lowestMidi,
        highestMidi: result.highestMidi,
        comfortLowMidi: result.comfortLowMidi,
        comfortHighMidi: result.comfortHighMidi,
        voiceType: result.voiceType,
        stability: result.stability,
        accuracy: result.accuracy,
        consentVerified: result.consentVerified,
      });
      setQueryData<MeResponse>(keys.me, (prev) => (prev ? { ...prev, voiceProfile: saved } : prev));
      invalidate(keys.me, keys.plan, keys.progress);
      router.push("/app/profile");
    } catch (err) {
      setSaveError(err);
      setSaving(false);
    }
  };

  const idx = STEPS.indexOf(step);
  const live = mic.frame.midi;
  const consentOk = voicedMs >= CONSENT_NEEDED_MS;

  return (
    <div className="animate-fade-up mx-auto max-w-2xl">
      <div className="mb-8 flex items-center gap-2" aria-label={`Step ${idx + 1} of ${STEPS.length}`}>
        {STEPS.map((s, i) => (
          <div key={s} className={cx("h-1.5 flex-1 rounded-full transition-colors", i <= idx ? "bg-accent" : "bg-line")} />
        ))}
      </div>

      {mic.error && (
        <Notice tone="error" className="mb-6">
          <p className="font-semibold">Mic unavailable</p>
          <p className="text-muted">{mic.error}</p>
          <button type="button" onClick={applySample} className="mt-2 font-semibold text-accent hover:underline">
            Continue with a sample voice profile instead
          </button>
        </Notice>
      )}

      {step === "intro" && (
        <Card className="p-7 sm:p-10">
          <h1 className="font-display text-3xl font-bold tracking-tight sm:text-4xl">Let&apos;s find your voice</h1>
          <p className="mt-3 text-muted">
            Two quick steps, about 2 minutes. We use this to write songs in your key, pick the right duet part, and tailor your coaching.
          </p>
          <ol className="mt-7 divide-y divide-line border-y border-line">
            {[
              ["Consent check", "Read and sing a short phrase so we know the voice is yours."],
              ["Range slide", "Glide from your lowest to your highest note on “ooo”."],
              ["Your profile", "See your range and voice type. You can retake it any time."],
            ].map(([t, d], i) => (
              <li key={t} className="flex gap-4 py-3.5">
                <span className="w-4 shrink-0 pt-px font-mono text-sm text-faint tabular-nums">{i + 1}</span>
                <div>
                  <p className="font-semibold">{t}</p>
                  <p className="text-sm text-muted">{d}</p>
                </div>
              </li>
            ))}
          </ol>
          <Notice className="mt-7">Find a quiet spot. Headphones help, but aren&apos;t required for this test.</Notice>
          <div className="mt-8 flex flex-wrap items-center gap-3">
            <Button size="lg" onClick={() => go("consent")}>
              Start <ArrowRight className="size-5" />
            </Button>
            <Button variant="ghost" onClick={applySample}>
              No mic? Use a sample profile
            </Button>
          </div>
        </Card>
      )}

      {step === "consent" && (
        <Card className="p-7 sm:p-10">
          <p className="text-xs text-muted">Step 1 of 2: consent</p>
          <h2 className="mt-1 font-display text-2xl font-bold tracking-tight sm:text-3xl">Read &amp; sing this phrase</h2>
          <p className="mt-2 text-sm text-muted">Any melody is fine. We only check that a live voice is singing it.</p>
          <blockquote className="mt-6 border-l-2 border-line-strong py-1 pl-5 font-display text-xl leading-relaxed font-medium sm:text-2xl">“{PHRASE}”</blockquote>

          <div className="mt-6 flex items-center gap-4">
            <button
              type="button"
              onClick={() => (mic.listening ? go("consent") : listen("consent"))}
              className={cx(
                "grid size-16 shrink-0 place-items-center rounded-full text-accent-ink transition-colors duration-150 active:scale-[0.98]",
                mic.listening ? "animate-pulse-ring bg-danger" : "bg-accent hover:bg-accent/90",
              )}
              aria-label={mic.listening ? "Stop recording" : "Record phrase"}
            >
              {mic.listening ? <Square className="size-6 fill-current" /> : <Mic className="size-7" />}
            </button>
            <div className="min-w-0 flex-1">
              <p className="text-sm font-medium">
                {consentOk ? "Voice verified" : mic.listening ? (mic.frame.hz ? "Hearing you…" : "Listening… start singing") : mic.status === "starting" ? "Opening mic…" : "Tap to record"}
              </p>
              <div className="mt-2 h-2 overflow-hidden rounded-full bg-line">
                <div className="h-full rounded-full bg-success transition-[width]" style={{ width: `${(voicedMs / CONSENT_NEEDED_MS) * 100}%` }} />
              </div>
            </div>
          </div>

          <label className="mt-7 flex cursor-pointer items-start gap-3 rounded-lg border border-line bg-elevated p-4 text-sm">
            <input type="checkbox" checked={agreed} onChange={(e) => setAgreed(e.target.checked)} className="mt-0.5 size-4 accent-accent" />
            <span>
              <span className="font-semibold">This is my own voice.</span>{" "}
              <span className="text-muted">
                I agree that SongMate stores my voice profile (range, stability) to personalise songs and coaching. I can delete it any time from my profile.
              </span>
            </span>
          </label>

          <div className="mt-8 flex flex-wrap items-center justify-between gap-3">
            <Button variant="ghost" onClick={() => go("intro")}>
              <ArrowLeft className="size-4" /> Back
            </Button>
            <Button size="lg" disabled={!agreed || !consentOk} onClick={() => go("range")}>
              Next: range slide <ArrowRight className="size-5" />
            </Button>
          </div>
          {!consentOk && mic.listening && <p className="mt-3 text-right text-xs text-faint">Keep singing until the bar fills.</p>}
        </Card>
      )}

      {step === "range" && (
        <Card className="p-6 sm:p-10">
          <p className="text-xs text-muted">Step 2 of 2: range</p>
          <h2 className="mt-1 font-display text-2xl font-bold tracking-tight sm:text-3xl">Slide from your lowest to highest note</h2>
          <p className="mt-2 text-sm text-muted">
            Sing “ooo”, start low and glide up slowly. Hold each end for a moment. Don&apos;t strain; stop where it stops feeling easy.
          </p>

          <div className="mt-6 grid place-items-center">
            <PitchMeter
              note={live != null ? midiToName(live) : null}
              cents={live != null ? (live - Math.round(live)) * 100 : null}
              caption={mic.listening ? "sing ooo…" : "mic off"}
            />
          </div>

          <div className="mt-6 grid grid-cols-2 divide-x divide-line border-y border-line">
            <div className="py-3 pr-4">
              <p className="text-xs text-muted">Lowest stable</p>
              <p className="font-mono text-2xl font-semibold tabular-nums">{range.low != null ? midiToName(range.low) : "–"}</p>
            </div>
            <div className="py-3 pl-4">
              <p className="text-xs text-muted">Highest stable</p>
              <p className="font-mono text-2xl font-semibold tabular-nums">{range.high != null ? midiToName(range.high) : "–"}</p>
            </div>
          </div>
          <div className="mt-5">
            <PianoRange low={range.low} high={range.high} current={live} from={36} to={84} />
          </div>

          <div className="mt-8 flex flex-wrap items-center justify-between gap-3">
            <Button variant="ghost" onClick={() => go("consent")}>
              <ArrowLeft className="size-4" /> Back
            </Button>
            <div className="flex flex-wrap gap-3">
              {mic.listening ? (
                <Button variant="secondary" onClick={() => listen("range")}>
                  <RotateCcw className="size-4" /> Restart
                </Button>
              ) : (
                <Button variant="secondary" onClick={() => listen("range")} disabled={mic.status === "starting"}>
                  {mic.status === "error" ? <MicOff className="size-4" /> : <Mic className="size-4" />}
                  {range.low == null ? "Start listening" : "Listen again"}
                </Button>
              )}
              <Button size="lg" disabled={analyzing || range.low == null || range.high == null || range.high - range.low < 4} onClick={() => void finishRange()}>
                {analyzing ? <Loader2 className="size-5 animate-spin" /> : <Check className="size-5" />} {analyzing ? "Analysing…" : "I'm done"}
              </Button>
            </div>
          </div>
          {analyzeError != null && <InlineError error={analyzeError} onRetry={isApiError(analyzeError, "not_enough_voice") ? undefined : finishRange} className="mt-4" />}
          {range.low != null && range.high != null && range.high - range.low < 4 && (
            <p className="mt-3 text-right text-xs text-faint">Keep sliding: we need at least a few notes of range.</p>
          )}
        </Card>
      )}

      {step === "result" && result && (
        <Card>
          <div className="border-b border-line px-7 pt-8 pb-7 sm:px-10">
            <p className="text-sm text-muted">You&apos;re a</p>
            <h2 className="font-display text-5xl font-bold tracking-tight">{VOICE_TYPE_RANGES[result.voiceType].label}</h2>
            <p className="mt-2 text-lg text-muted">
              Comfortable range{" "}
              <span className="font-mono text-fg tabular-nums">
                {midiToName(result.comfortLowMidi)}–{midiToName(result.comfortHighMidi)}
              </span>
            </p>
          </div>
          <div className="p-7 sm:p-10">
            <div className="grid grid-cols-3 divide-x divide-line border-y border-line">
              <div className="py-3 pr-4">
                <p className="text-xs text-muted">Full range</p>
                <p className="font-mono text-lg font-semibold tabular-nums sm:text-xl">
                  {midiToName(result.lowestMidi)}–{midiToName(result.highestMidi)}
                </p>
              </div>
              <div className="px-4 py-3">
                <p className="text-xs text-muted">Span</p>
                <p className="font-mono text-lg font-semibold tabular-nums sm:text-xl">{result.highestMidi - result.lowestMidi} st</p>
              </div>
              <div className="py-3 pl-4">
                <p className="text-xs text-muted">Stability</p>
                <p className="font-mono text-lg font-semibold tabular-nums sm:text-xl">{result.stability}%</p>
              </div>
            </div>
            <div className="mt-6">
              <PianoRange low={result.lowestMidi} high={result.highestMidi} comfortLow={result.comfortLowMidi} comfortHigh={result.comfortHighMidi} />
              <div className="mt-3 flex flex-wrap gap-4 text-xs text-muted">
                <span className="flex items-center gap-1.5">
                  <span className="size-3 rounded-sm bg-[var(--sm-key-comfort-b)]" /> Comfortable
                </span>
                <span className="flex items-center gap-1.5">
                  <span className="size-3 rounded-sm bg-[var(--sm-key-range)]" /> Reachable
                </span>
              </div>
            </div>
            {isSample ? (
              <div className="mt-6 flex items-center gap-2 text-sm text-muted">
                <Info className="size-4" /> Sample profile, not your voice. Take the real test any time for songs in your key.
              </div>
            ) : result.consentVerified ? (
              <div className="mt-6 flex items-center gap-2 text-sm text-success">
                <ShieldCheck className="size-4" /> Consent verified · saved to your SongMate account
              </div>
            ) : (
              <div className="mt-6 flex items-center gap-2 text-sm text-warning">
                <Info className="size-4" /> Consent wasn&apos;t completed, so the profile is saved without voice verification.
              </div>
            )}
            {saveError != null && <InlineError error={saveError} onRetry={save} className="mt-4" />}
            <div className="mt-8 flex flex-wrap gap-3">
              <Button size="lg" onClick={() => void save()} disabled={saving}>
                {saving ? <Loader2 className="size-5 animate-spin" /> : null} Save to my profile {!saving && <Check className="size-5" />}
              </Button>
              <Button variant="secondary" onClick={() => go("range")}>
                <RotateCcw className="size-4" /> Try the slide again
              </Button>
            </div>
          </div>
        </Card>
      )}
    </div>
  );
}
