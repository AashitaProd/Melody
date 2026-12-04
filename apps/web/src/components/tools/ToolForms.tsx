"use client";

/** The choices each tool offers. Every form reports the params to start with, or null while something is missing. */
import { useEffect, useRef, useState } from "react";
import { Pause, Play } from "lucide-react";
import { formatMs, LANGUAGES, MASTER_LOUDNESS, MASTER_PRESETS, type Genre, type Language, type MasterLoudness, type MasterPreset, type ToolId } from "@songmate/shared";
import type { AiVoiceChoice, ToolsInfo } from "@/lib/api";
import { useHasVoiceRecording } from "@/lib/data";
import type { PickedSource, SourceChoices } from "@/lib/tools";
import { cap } from "@/lib/songs";
import { useStopSound } from "@/lib/useStopSound";
import { StylePicker } from "@/components/create/StylePicker";
import { ChipRow } from "@/components/create/parts";
import { Field, LinkButton, Notice, Segmented, Toggle } from "@/components/ui";
import { ChoiceRow, SourcePicker } from "./SourcePicker";

export interface FormProps {
  picked: PickedSource;
  choices: SourceChoices;
  info: ToolsInfo | undefined;
  here: string;
  onParams: (params: Record<string, unknown> | null) => void;
}

/** Reports the params whenever they change. */
function useReport(onParams: FormProps["onParams"], params: Record<string, unknown> | null) {
  const last = useRef<string | undefined>(undefined);
  useEffect(() => {
    const now = JSON.stringify(params);
    if (last.current === now) return;
    last.current = now;
    onParams(params);
  });
}

const clean = (s: string) => s.trim() || undefined;

const inputClass = "block w-full rounded-2xl bg-card px-4 py-3 text-[15px] placeholder:text-faint";

function Words({ value, onChange, label, placeholder, hint, rows = 5 }: { value: string; onChange: (v: string) => void; label: string; placeholder?: string; hint?: string; rows?: number }) {
  return (
    <Field label={label} hint={hint}>
      <textarea value={value} onChange={(e) => onChange(e.target.value)} rows={rows} maxLength={4000} aria-label={label} placeholder={placeholder} className={`${inputClass} resize-y leading-relaxed`} />
    </Field>
  );
}

function Wish({ value, onChange }: { value: string; onChange: (v: string) => void }) {
  return (
    <Field label="How should it sound?" hint="Optional">
      <input value={value} onChange={(e) => onChange(e.target.value)} maxLength={300} aria-label="How should it sound?" placeholder="e.g. soft piano, rainy night" className={`${inputClass} h-12`} />
    </Field>
  );
}

function Slider({ label, value, min, max, step = 1, text, onChange, low, high }: { label: string; value: number; min: number; max: number; step?: number; text: string; onChange: (v: number) => void; low?: string; high?: string }) {
  return (
    <Field label={label} hint={text}>
      <div className="flex h-11 items-center">
        <input type="range" min={min} max={max} step={step} value={value} aria-label={label} aria-valuetext={text} onChange={(e) => onChange(Number(e.target.value))} className="sm-range w-full" />
      </div>
      {(low || high) && (
        <span className="flex justify-between text-[13px] text-muted" aria-hidden>
          <span>{low}</span>
          <span>{high}</span>
        </span>
      )}
    </Field>
  );
}

function LanguageField({ value, onChange }: { value: Language; onChange: (l: Language) => void }) {
  return (
    <Field label="Language">
      <ChipRow label="Language" values={LANGUAGES} value={value} text={cap} onChange={onChange} />
    </Field>
  );
}

/** Style and language, for a recording we know nothing about. A song brings its own. */
function useUnknown(picked: PickedSource) {
  const [genre, setGenre] = useState<Genre>("pop");
  const [language, setLanguage] = useState<Language>("hindi");
  const known = !!picked.song;
  return {
    params: known ? {} : { genre, language },
    fields: known ? null : (
      <>
        <StylePicker value={genre} mood="happy" onChange={setGenre} />
        <LanguageField value={language} onChange={setLanguage} />
      </>
    ),
  };
}

// ---------- change singer ----------

function SingerForm({ info, onParams }: FormProps) {
  const own = useHasVoiceRecording();
  const voices = info?.voices ?? [];
  const [voice, setVoice] = useState("");
  const [semitones, setSemitones] = useState(0);
  useReport(onParams, voice ? { voice, semitones } : null);
  return (
    <>
      <Field label="New singer" hint="AI voices, or your own">
        <div className="grid gap-2 sm:grid-cols-2">
          {own && <ChoiceRow on={voice === "mine"} title="My voice" sub="From your voice test" onClick={() => setVoice("mine")} />}
          {voices.map((v) => (
            <ChoiceRow key={v.id} on={voice === v.id} title={v.name} sub={v.description} onClick={() => setVoice(v.id)} side={<VoiceSample voice={v} />} />
          ))}
        </div>
        {!own && (
          <div className="mt-3 flex flex-wrap items-center justify-between gap-3 rounded-2xl bg-card px-4 py-3">
            <p className="text-sm text-muted">Want to hear it in your own voice? Take the voice test first.</p>
            <LinkButton href="/app/voice-test" variant="secondary" size="sm" className="!h-11">
              Voice test
            </LinkButton>
          </div>
        )}
      </Field>
      <Slider
        label="Higher or lower"
        min={-12}
        max={12}
        value={semitones}
        onChange={setSemitones}
        text={semitones === 0 ? "Fits the voice by itself" : `${semitones > 0 ? "+" : "−"}${Math.abs(semitones)} ${Math.abs(semitones) === 1 ? "step" : "steps"}`}
        low="Lower"
        high="Higher"
      />
    </>
  );
}

function VoiceSample({ voice }: { voice: AiVoiceChoice }) {
  const audio = useRef<HTMLAudioElement>(null);
  const [playing, setPlaying] = useState(false);
  useStopSound(audio);
  const toggle = () => {
    const el = audio.current;
    if (!el) return;
    if (playing) return el.pause();
    for (const other of document.querySelectorAll("audio")) if (other !== el) other.pause();
    el.currentTime = 0;
    el.play().catch(() => setPlaying(false));
  };
  return (
    <>
      <audio ref={audio} src={voice.url} preload="none" onPlay={() => setPlaying(true)} onPause={() => setPlaying(false)} onEnded={() => setPlaying(false)} />
      <button type="button" onClick={toggle} aria-label={`${playing ? "Stop" : "Play"} ${voice.name}`} className="mr-1.5 inline-flex size-11 shrink-0 items-center justify-center rounded-full text-accent hover:bg-fg/[0.06]">
        {playing ? <Pause className="size-5" /> : <Play className="size-5" />}
      </button>
    </>
  );
}

// ---------- split ----------

function StemsForm({ info, onParams }: FormProps) {
  const four = info?.fourStems ?? false;
  const [parts, setParts] = useState<2 | 4>(2);
  useReport(onParams, { parts });
  return (
    <Field label="Parts">
      <div className="grid gap-2">
        <ChoiceRow on={parts === 2} title="2 parts" sub="Vocals and music" onClick={() => setParts(2)} />
        <ChoiceRow on={parts === 4} title="4 parts" sub={four ? "Vocals, drums, bass and the other instruments" : "Vocals, drums, bass and the rest. Not available on this server yet."} disabled={!four} onClick={() => setParts(4)} />
      </div>
    </Field>
  );
}

// ---------- extend ----------

function ExtendForm({ picked, onParams }: FormProps) {
  const unknown = useUnknown(picked);
  const total = Math.floor(picked.durationMs / 1000);
  const [seconds, setSeconds] = useState(30);
  const [early, setEarly] = useState(false);
  const [from, setFrom] = useState(Math.max(1, total - 10));
  const [lyrics, setLyrics] = useState("");
  const [prompt, setPrompt] = useState("");
  useReport(onParams, { seconds, ...(early ? { fromMs: from * 1000 } : {}), lyrics: clean(lyrics), prompt: clean(prompt), ...unknown.params });
  return (
    <>
      <Slider label="How much longer" min={10} max={120} step={5} value={seconds} onChange={setSeconds} text={`${seconds} seconds`} />
      <div>
        <Toggle checked={early} onChange={setEarly} label="Start before the end" />
        {early && (
          <div className="mt-3">
            <Slider label="New music starts at" min={1} max={Math.max(1, total)} value={from} onChange={setFrom} text={formatMs(from * 1000)} />
            <p className="text-[13px] text-muted">Everything after this point is replaced.</p>
          </div>
        )}
      </div>
      <Words label="New words" hint="Optional" value={lyrics} onChange={setLyrics} placeholder="One line per row. Leave empty for an ending without words." />
      <Wish value={prompt} onChange={setPrompt} />
      {unknown.fields}
    </>
  );
}

// ---------- remix ----------

function RemixForm({ picked, onParams }: FormProps) {
  const [genre, setGenre] = useState<Genre>(picked.song?.genre ?? "pop");
  const [language, setLanguage] = useState<Language>("hindi");
  const [closeness, setCloseness] = useState(60);
  const [lyrics, setLyrics] = useState("");
  const [prompt, setPrompt] = useState("");
  useReport(onParams, { genre, strength: closeness / 100, lyrics: clean(lyrics), prompt: clean(prompt), ...(picked.song ? {} : { language }) });
  return (
    <>
      <StylePicker value={genre} mood={picked.song?.mood ?? "happy"} onChange={setGenre} />
      <Slider label="How close to the original" min={10} max={100} step={5} value={closeness} onChange={setCloseness} text={`${closeness}%`} low="Freer" high="Closer" />
      <Wish value={prompt} onChange={setPrompt} />
      {!picked.song && <LanguageField value={language} onChange={setLanguage} />}
      <Words
        label="Words"
        hint="Optional"
        value={lyrics}
        onChange={setLyrics}
        placeholder={picked.song ? "Leave empty to keep the song's words." : "The words that are sung, one line per row. Leave empty for music without singing."}
      />
    </>
  );
}

// ---------- replace ----------

const MIN_REPLACE = 3;
const MAX_REPLACE = 120;

function ReplaceForm({ picked, onParams }: FormProps) {
  const unknown = useUnknown(picked);
  const total = Math.floor(picked.durationMs / 1000);
  const [start, setStart] = useState(Math.min(10, Math.max(0, total - 13)));
  const [end, setEnd] = useState(Math.min(total, Math.min(10, Math.max(0, total - 13)) + 10));
  const [lyrics, setLyrics] = useState("");
  const [prompt, setPrompt] = useState("");
  const length = end - start;
  const problem = length < MIN_REPLACE ? `Pick at least ${MIN_REPLACE} seconds.` : length > MAX_REPLACE ? "Pick at most 2 minutes." : null;
  useReport(onParams, problem ? null : { startMs: start * 1000, endMs: end * 1000, lyrics: clean(lyrics), prompt: clean(prompt), ...unknown.params });
  const words = (picked.source.kind === "song" && picked.song ? picked.song.lines : []).filter((l) => l.startMs < end * 1000 && l.endMs > start * 1000);
  return (
    <>
      <div className="space-y-4">
        <Slider label="From" min={0} max={Math.max(0, total - MIN_REPLACE)} value={start} onChange={setStart} text={formatMs(start * 1000)} />
        <Slider label="To" min={MIN_REPLACE} max={total} value={end} onChange={setEnd} text={formatMs(end * 1000)} />
        {problem ? <Notice tone="warn">{problem}</Notice> : <PlayPart picked={picked} start={start} end={end} />}
        {words.length > 0 && <p className="text-sm text-muted">Sung here now: {words.map((l) => l.text).join(" / ")}</p>}
      </div>
      <Words label="New words for this part" hint="Optional" rows={3} value={lyrics} onChange={setLyrics} placeholder={picked.song ? "Leave empty to keep the words and only make the music again." : "Leave empty for music without singing."} />
      <Wish value={prompt} onChange={setPrompt} />
      {unknown.fields}
    </>
  );
}

/** Plays only the chosen part. */
function PlayPart({ picked, start, end }: { picked: PickedSource; start: number; end: number }) {
  const audio = useRef<HTMLAudioElement>(null);
  const [playing, setPlaying] = useState(false);
  useStopSound(audio);
  if (!picked.url) return null;
  const toggle = () => {
    const el = audio.current;
    if (!el) return;
    if (playing) return el.pause();
    for (const other of document.querySelectorAll("audio")) if (other !== el) other.pause();
    el.currentTime = start;
    el.play().catch(() => setPlaying(false));
  };
  return (
    <>
      <audio
        ref={audio}
        src={picked.url}
        preload="none"
        onPlay={() => setPlaying(true)}
        onPause={() => setPlaying(false)}
        onTimeUpdate={(e) => {
          if (e.currentTarget.currentTime >= end) e.currentTarget.pause();
        }}
      />
      <button type="button" onClick={toggle} className="inline-flex min-h-11 items-center gap-2 rounded-xl text-[15px] font-semibold text-accent">
        {playing ? <Pause className="size-5" /> : <Play className="size-5" />} {playing ? "Stop" : `Hear this part (${end - start} s)`}
      </button>
    </>
  );
}

// ---------- final polish ----------

const PRESET_TEXT: Record<MasterPreset, [string, string]> = {
  balanced: ["Balanced", "Good for most songs"],
  warm: ["Warm", "Fuller and softer"],
  bright: ["Bright", "Clearer and more open"],
  punchy: ["Punchy", "Stronger beat, for dance and rock"],
  vocal: ["Voice first", "Brings the singing forward"],
};
const LOUDNESS_TEXT: Record<MasterLoudness, [string, string]> = {
  streaming: ["Streaming", "Spotify, YouTube"],
  loud: ["Loud", "Social media"],
  club: ["Very loud", "Parties"],
};

function MasterForm({ choices, here, onParams }: FormProps) {
  const [preset, setPreset] = useState<MasterPreset>("balanced");
  const [loudness, setLoudness] = useState<MasterLoudness>("streaming");
  const [matching, setMatching] = useState(false);
  const [reference, setReference] = useState<PickedSource | null>(null);
  useReport(onParams, matching ? (reference ? { reference: reference.source } : null) : { preset, loudness });
  return (
    <>
      <Toggle checked={matching} onChange={setMatching} label="Make it sound like another song" />
      {matching ? (
        <Field label="Song to match" hint="Its tone and loudness are followed">
          <SourcePicker choices={choices} value={reference} onChange={setReference} label="Song to match" here={here} />
        </Field>
      ) : (
        <>
          <Field label="Sound">
            <div className="grid gap-2 sm:grid-cols-2">
              {MASTER_PRESETS.map((p) => (
                <ChoiceRow key={p} on={preset === p} title={PRESET_TEXT[p][0]} sub={PRESET_TEXT[p][1]} onClick={() => setPreset(p)} />
              ))}
            </div>
          </Field>
          <Field label="Loudness" hint={`${MASTER_LOUDNESS[loudness]} LUFS`}>
            <Segmented
              label="Loudness"
              value={loudness}
              onChange={setLoudness}
              options={(Object.keys(MASTER_LOUDNESS) as MasterLoudness[]).map((l) => ({ value: l, label: LOUDNESS_TEXT[l][0], caption: LOUDNESS_TEXT[l][1] }))}
            />
          </Field>
        </>
      )}
    </>
  );
}

// ---------- notes ----------

function MidiForm({ onParams }: FormProps) {
  const [what, setWhat] = useState<"melody" | "notes">("melody");
  useReport(onParams, { what });
  return (
    <Field label="What to write down">
      <div className="grid gap-2">
        <ChoiceRow on={what === "melody"} title="The sung melody" sub="One note at a time. Best for songs with singing." onClick={() => setWhat("melody")} />
        <ChoiceRow on={what === "notes"} title="All notes" sub="Everything that is played and sung. Best for a single instrument." onClick={() => setWhat("notes")} />
      </div>
    </Field>
  );
}

// ---------- save as a song ----------

function SongForm({ picked, onParams }: FormProps) {
  const [title, setTitle] = useState(picked.name.slice(0, 120));
  const [lyrics, setLyrics] = useState("");
  const unknown = useUnknown(picked);
  const known = !!picked.song?.lines.length;
  useReport(onParams, title.trim() && (known || lyrics.trim()) ? { title: title.trim(), lyrics: clean(lyrics), ...unknown.params } : null);
  return (
    <>
      <Field label="Title">
        <input value={title} onChange={(e) => setTitle(e.target.value)} maxLength={120} aria-label="Title" className={`${inputClass} h-12`} />
      </Field>
      <Words
        label="Words"
        hint={known ? "Optional" : undefined}
        rows={8}
        value={lyrics}
        onChange={setLyrics}
        placeholder={known ? "Leave empty to keep the song's words, with what you added or replaced." : "The words that are sung, one line per row."}
      />
      {unknown.fields}
      <p className="text-sm text-muted">This can take several minutes: the words are matched to the singing.</p>
    </>
  );
}

export const TOOL_FORMS: Record<ToolId, (props: FormProps) => React.ReactNode> = {
  singer: SingerForm,
  stems: StemsForm,
  extend: ExtendForm,
  remix: RemixForm,
  replace: ReplaceForm,
  master: MasterForm,
  midi: MidiForm,
  song: SongForm,
};
