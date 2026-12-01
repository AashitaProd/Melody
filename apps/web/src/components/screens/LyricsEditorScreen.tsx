"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import Link from "next/link";
import { AlertTriangle, ArrowLeft, ArrowLeftRight, Check, CloudUpload, KeyRound, Loader2, Music4, Plus, RefreshCw, Trash2 } from "lucide-react";
import { midiToName, type Part, type SectionKind, type SingChoice, type Song } from "@songmate/shared";
import { api, errorMessage, isApiError } from "@/lib/api";
import { cacheSong, keys, useVoiceProfile } from "@/lib/data";
import { invalidate } from "@/lib/query";
import { cap, formatShift, GENRE_LABEL, groupSections, keyAfter, melodyRange, nextPart, SECTION_LABEL, suggestedTranspose, voiceTypeLabel } from "@/lib/songs";
import { WithSong } from "@/components/WithSong";
import { SongCover } from "@/components/brand";
import { Button, Card, Notice, PartTag, cx } from "@/components/ui";
import { partColor } from "@/lib/theme";

const ADDABLE: SectionKind[] = ["verse", "prechorus", "chorus", "bridge", "outro"];
const MAX_LINES = 80;
const SAVE_DELAY_MS = 800;

interface EditLine {
  section: SectionKind;
  text: string;
  part: Part;
}
interface Draft {
  title: string;
  lines: EditLine[];
}
type SaveStatus = "saved" | "pending" | "saving" | "error";

const fromSong = (s: Song): Draft => ({ title: s.title, lines: s.lines.map(({ section, text, part }) => ({ section, text, part })) });
const isValid = (d: Draft) => d.title.trim().length > 0 && d.lines.length > 0 && d.lines.every((l) => l.text.trim().length > 0);

export function LyricsEditorScreen({ id }: { id: string }) {
  return <WithSong id={id}>{(song) => <Editor key={song.id} song={song} />}</WithSong>;
}

/**
 * Lyrics are edited locally and saved with a debounced PUT /api/songs/:id. The server
 * re-times lines and re-numbers their ids, so inputs are keyed by position, and the local
 * draft is only replaced by server data after a section rewrite.
 */
function Editor({ song }: { song: Song }) {
  const router = useRouter();
  const profile = useVoiceProfile();
  const [draft, setDraft] = useState<Draft>(() => fromSong(song));
  const [status, setStatus] = useState<SaveStatus>("saved");
  const [saveError, setSaveError] = useState<unknown>(null);
  const [regen, setRegen] = useState<SectionKind | null>(null);
  const [actionError, setActionError] = useState<unknown>(null);
  const [starting, setStarting] = useState(false);
  const [addKind, setAddKind] = useState<SectionKind>("bridge");

  const latest = useRef(draft);
  const editVer = useRef(0);
  const savedVer = useRef(0);
  const inflight = useRef<Promise<boolean> | null>(null);

  const update = (fn: (d: Draft) => Draft) => {
    const next = fn(latest.current);
    latest.current = next;
    editVer.current += 1;
    setDraft(next);
    setStatus("pending");
    setActionError(null);
  };

  /** Save pending edits. Resolves true when the server has everything the user typed. */
  const flush = useCallback(async (): Promise<boolean> => {
    while (inflight.current) await inflight.current;
    const d = latest.current;
    const v = editVer.current;
    if (v === savedVer.current) return true;
    if (!isValid(d)) return false;
    setStatus("saving");
    const run = (async () => {
      try {
        const saved = await api.updateSong(song.id, { title: d.title.trim(), lines: d.lines.map((l) => ({ ...l, text: l.text.trim() })) });
        savedVer.current = Math.max(savedVer.current, v);
        cacheSong(saved);
        setSaveError(null);
        setStatus(editVer.current === v ? "saved" : "pending");
        return true;
      } catch (err) {
        setSaveError(err);
        setStatus("error");
        return false;
      }
    })();
    inflight.current = run;
    try {
      return await run;
    } finally {
      inflight.current = null;
    }
  }, [song.id]);

  // Debounced autosave.
  useEffect(() => {
    if (status !== "pending" || !isValid(draft)) return;
    const t = setTimeout(() => void flush(), SAVE_DELAY_MS);
    return () => clearTimeout(t);
  }, [draft, status, flush]);

  // Best-effort save when leaving the page, and a browser warning for unsaved edits.
  useEffect(() => () => void flush(), [flush]);
  useEffect(() => {
    if (status === "saved") return;
    const warn = (e: BeforeUnloadEvent) => e.preventDefault();
    window.addEventListener("beforeunload", warn);
    return () => window.removeEventListener("beforeunload", warn);
  }, [status]);

  const lines = draft.lines;
  const setLine = (i: number, patch: Partial<EditLine>) => update((d) => ({ ...d, lines: d.lines.map((l, j) => (j === i ? { ...l, ...patch } : l)) }));
  const removeLine = (i: number) => lines.length > 1 && update((d) => ({ ...d, lines: d.lines.filter((_, j) => j !== i) }));
  const addLine = (afterIndex: number, section: SectionKind) => {
    if (lines.length >= MAX_LINES) return;
    const prev = lines[afterIndex];
    const part: Part = !song.isDuet ? "both" : prev ? (prev.part === "male" ? "female" : "male") : "male";
    update((d) => ({ ...d, lines: [...d.lines.slice(0, afterIndex + 1), { section, text: "", part }, ...d.lines.slice(afterIndex + 1)] }));
  };
  const addSection = () => {
    const parts: Part[] = song.isDuet ? (addKind === "chorus" || addKind === "outro" ? ["both", "both"] : ["male", "female"]) : ["both", "both"];
    update((d) => ({ ...d, lines: [...d.lines, ...parts.slice(0, MAX_LINES - d.lines.length).map((part) => ({ section: addKind, text: "", part }))] }));
  };
  const swapParts = () =>
    update((d) => ({ ...d, lines: d.lines.map((l) => ({ ...l, part: l.part === "male" ? "female" : l.part === "female" ? "male" : "both" })) }));

  // POST /api/songs/:id/regenerate-section rewrites the first block of that section kind.
  const regenerate = async (section: SectionKind) => {
    setActionError(null);
    setRegen(section);
    try {
      if (!(await flush())) {
        if (!isValid(latest.current)) setActionError(new Error("Fill or delete the empty lines first."));
        return;
      }
      const s = await api.regenerateSection(song.id, section);
      const next = fromSong(s);
      latest.current = next;
      editVer.current += 1;
      savedVer.current = editVer.current;
      cacheSong(s);
      setDraft(next);
      setStatus("saved");
    } catch (err) {
      setActionError(err);
    } finally {
      setRegen(null);
    }
  };

  // Save, start the job (POST /api/songs/:id/generate → 202 {jobId}) and watch it.
  const createMusic = async () => {
    setActionError(null);
    setStarting(true);
    try {
      if (!(await flush())) return;
      const { jobId } = await api.generate(song.id);
      invalidate(keys.songs, keys.song(song.id));
      router.push(`/app/songs/${song.id}/generating?job=${encodeURIComponent(jobId)}`);
    } catch (err) {
      setActionError(err);
      setStarting(false);
    }
  };

  const groups = groupSections(lines);
  const firstOfKind = new Set(groups.map((g, gi) => (groups.findIndex((x) => x.section === g.section) === gi ? gi : -1)));
  const choices: SingChoice[] = song.isDuet ? ["male", "female"] : ["solo"];
  const emptyLines = lines.filter((l) => !l.text.trim()).length;
  const generating = isApiError(saveError, "song_generating") || isApiError(actionError, "song_generating");
  const locked = regen != null || starting;

  return (
    <div className="animate-fade-up">
      <Link href={song.status === "ready" ? `/app/songs/${song.id}` : "/app/library"} className="mb-6 inline-flex items-center gap-1.5 text-sm text-muted hover:text-fg">
        <ArrowLeft className="size-4" /> {song.status === "ready" ? "Back to song" : "Library"}
      </Link>

      <div className="mb-8 flex flex-col gap-5 sm:flex-row sm:items-center">
        <SongCover song={song} size="md" className="!size-20" />
        <div className="min-w-0 flex-1">
          <p className="text-xs text-muted">Lyrics editor</p>
          <input
            value={draft.title}
            maxLength={120}
            onChange={(e) => update((d) => ({ ...d, title: e.target.value }))}
            aria-label="Song title"
            className="mt-1 w-full rounded-md bg-transparent font-display text-3xl font-bold tracking-tight transition-colors focus:bg-fg/5 focus:outline-none sm:text-4xl"
          />
          <p className="mt-1 text-sm text-muted">
            {cap(song.mood)} · {GENRE_LABEL[song.genre]} · {cap(song.language)} · <span className="font-mono tabular-nums">{song.bpm}</span> bpm ·{" "}
            {song.isDuet ? "Duet" : "Solo"}
          </p>
          <SaveIndicator status={status} valid={isValid(draft)} onRetry={() => void flush()} />
        </div>
      </div>

      <div className="grid gap-6 lg:grid-cols-[1fr_320px]">
        <div className="space-y-5">
          {song.isDuet && (
            <div className="flex flex-wrap items-center gap-3 text-sm text-muted">
              <span className="w-full sm:w-auto">Tap a tag to change who sings the line:</span>
              <PartTag part="male" />
              <PartTag part="female" />
              <PartTag part="both" />
            </div>
          )}

          {generating && (
            <Notice tone="warn">
              Music is being generated for this song, so the lyrics are locked for now.{" "}
              <Link href={`/app/songs/${song.id}/generating`} className="font-semibold text-accent hover:underline">
                View progress
              </Link>
            </Notice>
          )}
          {status === "error" && !generating && saveError != null && (
            <Notice tone="error">
              Couldn&apos;t save: {errorMessage(saveError)}{" "}
              <button type="button" onClick={() => void flush()} className="font-semibold text-accent hover:underline">
                Retry
              </button>
            </Notice>
          )}

          {groups.map((g, gi) => {
            const busy = regen === g.section && firstOfKind.has(gi);
            return (
              <Card key={`${g.section}-${g.items[0].index}`} className="p-4 sm:p-5">
                <div className="mb-3 flex items-center justify-between gap-3">
                  <h3 className="font-display text-sm font-semibold text-muted">{SECTION_LABEL[g.section]}</h3>
                  {firstOfKind.has(gi) && (
                    // The API rewrites the first block of a section kind, so later repeats get no button.
                    <Button variant="ghost" size="sm" disabled={locked} onClick={() => void regenerate(g.section)}>
                      {busy ? <Loader2 className="size-4 animate-spin" /> : <RefreshCw className="size-4" />}
                      {busy ? "Rewriting…" : "Regenerate section"}
                    </Button>
                  )}
                </div>
                <ul className={cx("divide-y divide-line border-y border-line transition-opacity", busy && "opacity-40")}>
                  {g.items.map(({ line, index }) => (
                    <li key={index} className="group flex items-start gap-2 py-1.5">
                      {song.isDuet ? (
                        <PartTag part={line.part} onClick={() => !locked && setLine(index, { part: nextPart(line.part) })} className="mt-1.5 shrink-0" />
                      ) : (
                        <span className="w-0" />
                      )}
                      <textarea
                        rows={1}
                        value={line.text}
                        placeholder="Write a line…"
                        maxLength={200}
                        disabled={locked}
                        onKeyDown={(e) => e.key === "Enter" && e.preventDefault()}
                        onChange={(e) => setLine(index, { text: e.target.value.replace(/\s*\n\s*/g, " ") })}
                        aria-label={`Line ${index + 1}`}
                        className="field-sizing-content min-w-0 flex-1 resize-none rounded-md bg-transparent px-2 py-2 text-[15px] transition-colors placeholder:text-faint focus:bg-fg/5 focus:outline-none sm:text-base"
                      />
                      <button
                        type="button"
                        onClick={() => removeLine(index)}
                        disabled={locked || lines.length <= 1}
                        aria-label="Delete line"
                        className="mt-0.5 grid size-9 shrink-0 place-items-center rounded-md text-faint opacity-100 transition hover:bg-danger/10 hover:text-danger sm:opacity-0 sm:group-focus-within:opacity-100 sm:group-hover:opacity-100"
                      >
                        <Trash2 className="size-4" />
                      </button>
                    </li>
                  ))}
                </ul>
                <button
                  type="button"
                  onClick={() => addLine(g.items.at(-1)!.index, g.section)}
                  disabled={locked || lines.length >= MAX_LINES}
                  className="mt-3 inline-flex items-center gap-1.5 rounded-md px-2 py-1.5 text-sm text-muted transition-colors hover:bg-fg/5 hover:text-fg"
                >
                  <Plus className="size-4" /> Add line
                </button>
              </Card>
            );
          })}

          <div className="flex flex-wrap items-center gap-2 rounded-xl border border-dashed border-line p-4">
            <span className="text-sm text-muted">Add a section:</span>
            <select
              value={addKind}
              onChange={(e) => setAddKind(e.target.value as SectionKind)}
              className="h-9 rounded-md border border-line bg-elevated px-3 text-sm focus:border-line-strong focus:outline-none"
              aria-label="Section type"
            >
              {ADDABLE.map((k) => (
                <option key={k} value={k}>
                  {SECTION_LABEL[k]}
                </option>
              ))}
            </select>
            <Button variant="secondary" size="sm" onClick={addSection} disabled={locked || lines.length >= MAX_LINES}>
              <Plus className="size-4" /> Add
            </Button>
          </div>
        </div>

        <aside className="space-y-4 lg:sticky lg:top-10 lg:self-start">
          <Card className="p-5">
            <div className="mb-3 flex items-center gap-2">
              <KeyRound className="size-4 text-muted" />
              <h3 className="text-sm font-semibold">Key for your voice</h3>
            </div>
            {profile ? (
              <>
                <p className="text-sm text-muted">
                  {voiceTypeLabel(profile)}, comfortable{" "}
                  <span className="font-mono tabular-nums">
                    {midiToName(profile.comfortLowMidi)}–{midiToName(profile.comfortHighMidi)}
                  </span>
                </p>
                <ul className="mt-3 divide-y divide-line border-y border-line">
                  {choices.map((c) => {
                    const r = melodyRange(song, c);
                    const shift = suggestedTranspose(song, c, profile);
                    return (
                      <li key={c} className="py-3">
                        <div className="flex items-center justify-between">
                          <span className="flex items-center gap-2 text-sm font-semibold">
                            {c !== "solo" && <span className="size-2 rounded-full" style={{ background: partColor[c as Part] }} />}
                            {c === "solo" ? "Full song" : `${cap(c)} part`}
                          </span>
                          <span className="font-mono font-semibold tabular-nums">{keyAfter(song, shift)}</span>
                        </div>
                        <p className="mt-1 font-mono text-xs text-muted tabular-nums">
                          {r ? `Melody ${midiToName(r.low)}–${midiToName(r.high)} · ` : ""}
                          {formatShift(shift)}
                        </p>
                      </li>
                    );
                  })}
                </ul>
                <p className="mt-3 text-xs text-faint">Original key <span className="font-mono tabular-nums">{song.key}</span>. The studio starts at the suggested key; you can change it there.</p>
              </>
            ) : (
              <p className="text-sm text-muted">
                <Link href="/app/voice-test" className="font-semibold text-accent hover:underline">
                  Take the voice test
                </Link>{" "}
                to get a key suggestion.
              </p>
            )}
          </Card>

          <Card className="space-y-3 p-5">
            {song.isDuet && (
              <Button variant="secondary" className="w-full" onClick={swapParts} disabled={locked}>
                <ArrowLeftRight className="size-4" /> Swap Male ↔ Female
              </Button>
            )}
            {emptyLines > 0 && <Notice tone="warn">{emptyLines} empty line{emptyLines > 1 ? "s" : ""}: fill or delete before creating music.</Notice>}
            {!draft.title.trim() && <Notice tone="warn">Give the song a title before creating music.</Notice>}
            {actionError != null && !generating && <Notice tone="error">{errorMessage(actionError)}</Notice>}
            <Button size="lg" className="w-full" disabled={!isValid(draft) || locked || generating} onClick={() => void createMusic()}>
              {starting ? <Loader2 className="size-5 animate-spin" /> : <Music4 className="size-5" />} {song.status === "ready" ? "Re-create music" : "Create music"}
            </Button>
            {song.status === "ready" && status !== "saved" && <p className="text-center text-xs text-faint">Changing the lyrics means the music needs to be created again.</p>}
            <p className="text-center text-xs text-faint">
              <span className="font-mono tabular-nums">{lines.length}</span> lines · <span className="font-mono tabular-nums">~{Math.round(song.durationMs / 1000)}s</span>
            </p>
          </Card>
        </aside>
      </div>
    </div>
  );
}

function SaveIndicator({ status, valid, onRetry }: { status: SaveStatus; valid: boolean; onRetry: () => void }) {
  if (status === "saved")
    return (
      <p className="mt-1 inline-flex items-center gap-1.5 text-xs text-faint">
        <Check className="size-3.5" /> Saved
      </p>
    );
  if (status === "error")
    return (
      <button type="button" onClick={onRetry} className="mt-1 inline-flex items-center gap-1.5 text-xs text-danger hover:underline">
        <AlertTriangle className="size-3.5" /> Not saved · Retry
      </button>
    );
  return (
    <p className="mt-1 inline-flex items-center gap-1.5 text-xs text-faint">
      {status === "saving" ? <Loader2 className="size-3.5 animate-spin" /> : <CloudUpload className="size-3.5" />}
      {status === "saving" ? "Saving…" : valid ? "Unsaved changes" : "Fill the empty lines to save"}
    </p>
  );
}
