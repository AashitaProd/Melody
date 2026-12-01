"use client";

import { useMemo, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { ArrowLeft, Bot, Clock, Headphones, KeyRound, Loader2, Mic, Pencil, Play, Trash2, Users } from "lucide-react";
import { isUserLine, midiToName, type SingChoice, type Song } from "@songmate/shared";
import { deleteSong, useTakes, useVoiceProfile } from "@/lib/data";
import { InlineError } from "@/components/ApiState";
import {
  cap,
  CHOICE_LABEL,
  choiceExplainer,
  defaultChoice,
  formatDate,
  formatShift,
  GENRE_LABEL,
  groupSections,
  keyAfter,
  melodyRange,
  scoreColor,
  SECTION_LABEL,
  songDuration,
  suggestedTranspose,
} from "@/lib/songs";
import { WithSong } from "@/components/WithSong";
import { SongCover } from "@/components/brand";
import { Badge, Button, Card, LinkButton, Notice, cx } from "@/components/ui";
import { c, partColor } from "@/lib/theme";

export function SongDetailScreen({ id }: { id: string }) {
  return <WithSong id={id}>{(song) => <Detail song={song} />}</WithSong>;
}

const PICKS: { choice: SingChoice; label: string; color: string }[] = [
  { choice: "male", label: "Male", color: partColor.male },
  { choice: "female", label: "Female", color: partColor.female },
  { choice: "both", label: "Both", color: partColor.both },
  { choice: "solo", label: "Solo", color: c.accent3 },
];

function Detail({ song }: { song: Song }) {
  const router = useRouter();
  const profile = useVoiceProfile();
  const takesQ = useTakes(song.id);
  const [picked, setPicked] = useState<SingChoice | null>(null);
  const [confirming, setConfirming] = useState(false);
  const [deleting, setDeleting] = useState(false);
  const [deleteError, setDeleteError] = useState<unknown>(null);
  const choice = picked ?? defaultChoice(song, profile);
  const songTakes = useMemo(() => (takesQ.data ?? []).filter((t) => t.songId === song.id), [takesQ.data, song.id]);
  const shift = suggestedTranspose(song, choice, profile);
  const range = melodyRange(song, choice);
  const options = song.isDuet ? PICKS : PICKS.filter((p) => p.choice === "solo");

  const remove = async () => {
    setDeleting(true);
    setDeleteError(null);
    try {
      await deleteSong(song.id);
      router.push("/app/library");
    } catch (err) {
      setDeleteError(err);
      setDeleting(false);
    }
  };

  return (
    <div className="animate-fade-up">
      <Link href="/app/library" className="mb-6 inline-flex items-center gap-1.5 text-sm text-muted hover:text-fg">
        <ArrowLeft className="size-4" /> Library
      </Link>

      {/* Hero */}
      <div className="mb-8 border-b border-line pb-8">
        <div className="flex flex-col gap-6 sm:flex-row sm:items-end">
          <SongCover song={song} size="lg" />
          <div className="min-w-0 flex-1">
            <div className="mb-2 flex flex-wrap gap-2">
              {song.isDuet ? (
                <Badge color={partColor.both}>
                  <Users className="size-3" /> Duet
                </Badge>
              ) : (
                <Badge>Solo</Badge>
              )}
              {song.status !== "ready" && <Badge color={c.warning}>{song.status === "draft" ? "Draft" : "Generating"}</Badge>}
            </div>
            <h1 className="font-display text-4xl font-bold tracking-tight sm:text-5xl">{song.title}</h1>
            <p className="mt-2 line-clamp-2 max-w-xl text-muted">“{song.thoughts}”</p>
            <div className="mt-4 flex flex-wrap gap-x-5 gap-y-2 text-sm text-muted">
              <span>{cap(song.mood)}</span>
              <span>{GENRE_LABEL[song.genre]}</span>
              <span>{cap(song.language)}</span>
              <span className="flex items-center gap-1">
                <KeyRound className="size-3.5" /> <span className="font-mono tabular-nums">{song.key}</span>
              </span>
              <span>
                <span className="font-mono tabular-nums">{song.bpm}</span> bpm
              </span>
              <span className="flex items-center gap-1">
                <Clock className="size-3.5" /> <span className="font-mono tabular-nums">{songDuration(song)}</span>
              </span>
              <span>Created {formatDate(song.createdAt)}</span>
            </div>
          </div>
        </div>
      </div>

      {song.status !== "ready" && (
        <Notice tone="warn" className="mb-6">
          {song.status === "draft" ? "This song is still a draft. Finish the lyrics and create the music to sing it." : "Music is still being generated."}{" "}
          <Link href={song.status === "draft" ? `/app/songs/${song.id}/edit` : `/app/songs/${song.id}/generating`} className="font-semibold text-accent hover:underline">
            {song.status === "draft" ? "Open lyrics editor" : "View progress"}
          </Link>
        </Notice>
      )}

      {song.status === "ready" && song.audio?.full && (
        <Card className="mb-6 flex flex-col gap-3 p-4 sm:flex-row sm:items-center">
          <p className="shrink-0 text-sm font-semibold">Listen to the full song</p>
          <audio controls preload="none" src={song.audio.full} className="h-10 w-full min-w-0 sm:flex-1" />
        </Card>
      )}

      <div className="grid gap-6 lg:grid-cols-[1fr_380px]">
        {/* Lyrics */}
        <Card className="p-5 sm:p-7">
          <div className="mb-5 flex items-center justify-between">
            <h2 className="font-display text-lg font-semibold tracking-tight">Lyrics</h2>
            <LinkButton href={`/app/songs/${song.id}/edit`} variant="ghost" size="sm">
              <Pencil className="size-4" /> Edit
            </LinkButton>
          </div>
          <div className="space-y-6">
            {groupSections(song.lines).map((g) => (
              <div key={g.items[0].line.id}>
                <p className="mb-2 text-xs font-medium text-faint">{SECTION_LABEL[g.section]}</p>
                <ul className="space-y-1.5">
                  {g.items.map(({ line }) => {
                    const mine = isUserLine(line.part, choice);
                    return (
                      <li key={line.id} className="flex items-start gap-3">
                        <span className="mt-2 size-2 shrink-0 rounded-full" style={{ background: partColor[line.part] }} />
                        <span className={cx("text-lg leading-snug transition-colors", mine ? "font-medium text-fg" : "text-muted")}>
                          {line.text}
                        </span>
                        {song.isDuet && !mine && <Bot className="mt-1.5 size-4 shrink-0 text-faint" aria-label="AI sings this line" />}
                      </li>
                    );
                  })}
                </ul>
              </div>
            ))}
          </div>
        </Card>

        {/* Part picker */}
        <div className="space-y-4 lg:sticky lg:top-10 lg:self-start">
          <Card className="p-5 sm:p-6">
            <h2 className="font-display text-lg font-semibold tracking-tight">I&apos;ll sing…</h2>
            <div className={cx("mt-4 grid gap-2", options.length > 1 ? "grid-cols-2" : "grid-cols-1")} role="radiogroup" aria-label="Part to sing">
              {options.map((p) => {
                const active = choice === p.choice;
                return (
                  <button
                    key={p.choice}
                    type="button"
                    role="radio"
                    aria-checked={active}
                    onClick={() => setPicked(p.choice)}
                    className={cx(
                      "rounded-lg border p-3.5 text-left transition-colors duration-150",
                      active ? "border-accent bg-card ring-1 ring-accent" : "border-line bg-elevated hover:border-line-strong",
                    )}
                  >
                    <span className="flex items-center gap-2 font-semibold">
                      <span className="size-2 rounded-full" style={{ background: p.color }} /> {p.label}
                    </span>
                    <span className="block text-xs text-muted">{CHOICE_LABEL[p.choice]}</span>
                  </button>
                );
              })}
            </div>
            <p className="mt-4 text-sm leading-relaxed text-muted">{choiceExplainer(song, choice)}</p>
            {profile && range && (
              <div className="mt-4 border-t border-line pt-4 text-sm">
                <p>
                  Suggested key <span className="font-mono font-semibold tabular-nums">{keyAfter(song, shift)}</span>{" "}
                  <span className="text-muted">({formatShift(shift)})</span>
                </p>
                <p className="mt-0.5 text-xs text-muted">
                  Your part spans{" "}
                  <span className="font-mono tabular-nums">
                    {midiToName(range.low + shift)}–{midiToName(range.high + shift)}
                  </span>
                  ; you&apos;re comfortable{" "}
                  <span className="font-mono tabular-nums">
                    {midiToName(profile.comfortLowMidi)}–{midiToName(profile.comfortHighMidi)}
                  </span>
                  .
                </p>
              </div>
            )}
            <Button size="lg" className="mt-5 w-full" disabled={song.status !== "ready"} onClick={() => router.push(`/app/songs/${song.id}/sing?part=${choice}`)}>
              <Mic className="size-5" /> Start singing
            </Button>
            <p className="mt-3 flex items-center justify-center gap-1.5 text-xs text-faint">
              <Headphones className="size-3.5" /> Headphones recommended
            </p>
          </Card>

          {takesQ.error != null && <InlineError error={takesQ.error} onRetry={takesQ.reload} />}
          {songTakes.length > 0 && (
            <Card className="p-5">
              <h3 className="mb-3 text-sm font-semibold">Your takes</h3>
              <ul className="-mx-2 divide-y divide-line">
                {songTakes.slice(0, 5).map((t) => (
                  <li key={t.id}>
                    <Link href={`/app/takes/${t.id}`} className="flex items-center gap-3 rounded-md px-2 py-2.5 transition-colors duration-150 hover:bg-card-hover">
                      <span className="w-8 font-mono text-sm font-semibold tabular-nums" style={{ color: scoreColor(t.score?.overall ?? 0) }}>
                        {t.score?.overall ?? "–"}
                      </span>
                      <span className="flex-1 text-sm">
                        {CHOICE_LABEL[t.choice]}
                        <span className="block text-xs text-muted">{formatDate(t.createdAt)}</span>
                      </span>
                      <Play className="size-4 text-faint" />
                    </Link>
                  </li>
                ))}
              </ul>
            </Card>
          )}

          {confirming ? (
            <Card className="space-y-3 p-4">
              <p className="text-sm">
                Delete <span className="font-semibold">“{song.title}”</span> and all its takes? This can&apos;t be undone.
              </p>
              {deleteError != null && <InlineError error={deleteError} />}
              <div className="flex gap-2">
                <Button variant="secondary" size="sm" className="flex-1" disabled={deleting} onClick={() => setConfirming(false)}>
                  Cancel
                </Button>
                <Button size="sm" className="flex-1 !bg-danger" disabled={deleting} onClick={() => void remove()}>
                  {deleting ? <Loader2 className="size-4 animate-spin" /> : <Trash2 className="size-4" />} Delete
                </Button>
              </div>
            </Card>
          ) : (
            <Button variant="ghost" size="sm" className="w-full text-danger hover:text-danger" onClick={() => setConfirming(true)}>
              <Trash2 className="size-4" /> Delete song
            </Button>
          )}
        </div>
      </div>
    </div>
  );
}
