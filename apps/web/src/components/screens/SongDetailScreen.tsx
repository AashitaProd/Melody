"use client";

import { useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { ArrowLeft, Bot, Loader2, Mic, Pencil, Trash2 } from "lucide-react";
import { isUserLine, type Song } from "@songmate/shared";
import { deleteSong, useTakes, useVoiceProfile } from "@/lib/data";
import { InlineError } from "@/components/ApiState";
import { cap, groupSections, INSTRUMENT_LABEL, isCatalog, keyAfter, SECTION_LABEL, singHref, songDuration, songHref, songSubtitle, suggestedTranspose } from "@/lib/songs";
import { defaultVersion, singVersions, type SingVersion } from "@/lib/versions";
import { WithSong } from "@/components/WithSong";
import { SongArt } from "@/components/songs/SongArt";
import { ListGroup, OwnVoiceBadge, StatusBadge, TakeRow } from "@/components/songs/SongRows";
import { VersionList } from "@/components/songs/VersionList";
import { Badge, Button, Card, LinkButton, Notice, PartDot, SectionTitle, cx } from "@/components/ui";
import { partColor } from "@/lib/theme";

export function SongDetailScreen({ id }: { id: string }) {
  return <WithSong id={id}>{(song) => <Detail song={song} />}</WithSong>;
}

function notReady(song: Song): string {
  if (isCatalog(song)) return song.status === "draft" ? "This song is not ready yet." : "The song is still being prepared.";
  return song.status === "draft" ? "This song is still a draft. Finish the lyrics and create the music to sing it." : "Music is still being generated.";
}

function Detail({ song }: { song: Song }) {
  const router = useRouter();
  const profile = useVoiceProfile();
  const takesQ = useTakes(song.id);
  const [picked, setPicked] = useState<SingVersion["id"] | null>(null);
  const [confirming, setConfirming] = useState(false);
  const [deleting, setDeleting] = useState(false);
  const [deleteError, setDeleteError] = useState<unknown>(null);

  const catalog = isCatalog(song);
  const ready = song.status === "ready";
  const versions = singVersions(song);
  const version = versions.find((v) => v.id === picked) ?? defaultVersion(song, profile);
  const choice = version.choice;
  const songTakes = (takesQ.data ?? []).filter((t) => t.songId === song.id);
  // A duet opens in the key that suits this voice (or the last one used); a solo version has its own key.
  const suggested = song.isDuet ? suggestedTranspose(song, choice, profile) : 0;
  const meta = [
    !catalog && cap(song.mood),
    !catalog && cap(song.language),
    song.key,
    `${song.bpm} bpm`,
    songDuration(song),
  ].filter(Boolean);
  const instruments = song.instruments.map((i) => INSTRUMENT_LABEL[i] ?? cap(i));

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
    <div className="animate-fade-up mx-auto max-w-5xl">
      <Link href="/app/library" className="-mt-2 mb-4 inline-flex min-h-11 items-center gap-1.5 rounded-lg text-sm text-muted hover:text-fg">
        <ArrowLeft className="size-4" aria-hidden /> Library
      </Link>

      <header className="flex flex-col items-center gap-6 text-center sm:flex-row sm:items-center sm:gap-8 sm:text-left">
        <SongArt song={song} size="lg" className="!rounded-[18px]" />
        <div className="min-w-0 flex-1">
          <h1 className="text-[2.125rem] leading-[1.12] font-bold tracking-[-0.03em] break-words sm:text-5xl">{song.title}</h1>
          <p className="mt-2 text-lg font-medium text-accent">{songSubtitle(song)}</p>
          <p className="mt-1 text-sm text-muted tabular-nums">{meta.join(" · ")}</p>
          {instruments.length > 0 && <p className="mt-1 text-sm text-muted">{instruments.join(", ")}</p>}
          {(song.isDuet || song.ownVoice || !ready) && (
            <div className="mt-3 flex flex-wrap justify-center gap-2 sm:justify-start">
              {song.isDuet && <Badge color={partColor.both}>Duet</Badge>}
              {song.ownVoice && <OwnVoiceBadge />}
              <StatusBadge song={song} />
            </div>
          )}
          {!catalog && song.thoughts && <p className="mt-4 line-clamp-3 max-w-xl text-muted">“{song.thoughts}”</p>}
        </div>
      </header>

      <div className="mt-10 grid gap-10 lg:grid-cols-[minmax(0,1fr)_360px] lg:gap-14">
        <div className="space-y-8 lg:order-2">
          {!ready && <Notice tone="warn">{notReady(song)}</Notice>}

          {catalog ? (
            song.catalog && (
              <LinkButton href={songHref(song)} size="lg" className="w-full">
                <Mic className="size-5" aria-hidden /> {ready ? "Choose your version" : "Open song"}
              </LinkButton>
            )
          ) : ready ? (
            <section>
              <SectionTitle title="Choose your version" />
              <VersionList song={song} versions={versions} selected={version} onChange={(v) => setPicked(v.id)} />
              <Button size="lg" className="mt-4 w-full" onClick={() => router.push(singHref(song, choice, song.isDuet ? undefined : version.transpose))}>
                <Mic className="size-5" aria-hidden /> Start singing
              </Button>
              <p className="mt-3 text-center text-sm text-muted">
                {suggested !== 0 ? `${keyAfter(song, suggested)} suits your voice. Headphones help.` : "Headphones help."}
              </p>
            </section>
          ) : (
            <LinkButton href={song.status === "draft" ? `/app/songs/${song.id}/edit` : `/app/songs/${song.id}/generating`} size="lg" className="w-full">
              {song.status === "draft" ? "Finish lyrics" : "View progress"}
            </LinkButton>
          )}

          {ready && song.audio?.full && (
            <section>
              <SectionTitle title="Listen" />
              <audio controls preload="none" src={song.audio.full} className="h-11 w-full" aria-label={`${song.title}, full song`} />
            </section>
          )}

          {takesQ.error != null && <InlineError error={takesQ.error} onRetry={takesQ.reload} />}
          {songTakes.length > 0 && (
            <section>
              <SectionTitle title="Your takes" />
              <ListGroup>
                {songTakes.slice(0, 5).map((t) => (
                  <TakeRow key={t.id} take={t} />
                ))}
              </ListGroup>
            </section>
          )}
        </div>

        <section className="min-w-0 lg:order-1">
          <SectionTitle
            title="Lyrics"
            action={
              !catalog && (
                <LinkButton href={`/app/songs/${song.id}/edit`} variant="ghost" className="-my-2.5 -mr-3 !px-3">
                  <Pencil className="size-4" aria-hidden /> Edit
                </LinkButton>
              )
            }
          />
          {song.lines.length === 0 && <p className="text-muted">No lyrics yet.</p>}
          <div className="space-y-7">
            {groupSections(song.lines).map((g) => (
              <div key={g.items[0].line.id}>
                <p className="mb-2 text-[13px] font-semibold text-muted">{SECTION_LABEL[g.section]}</p>
                <ul className="space-y-2">
                  {g.items.map(({ line }) => {
                    // The found song's version is chosen on its own page, so nothing is dimmed here.
                    const mine = catalog || isUserLine(line.part, choice);
                    return (
                      <li key={line.id} className="flex items-start gap-3">
                        {song.isDuet && <PartDot part={line.part} className="mt-2.5 size-2 shrink-0" />}
                        <span className={cx("min-w-0 text-lg leading-relaxed transition-colors", mine ? "font-medium" : "text-muted")}>{line.text}</span>
                        {song.isDuet && !mine && <Bot className="mt-2 size-4 shrink-0 text-faint" aria-label="Your partner sings this line" />}
                      </li>
                    );
                  })}
                </ul>
              </div>
            ))}
          </div>

          <div className="mt-12">
            {confirming ? (
              <Card className="space-y-4 p-5">
                <p>
                  Delete <span className="font-semibold">“{song.title}”</span> and all its takes? This can&apos;t be undone.
                </p>
                {deleteError != null && <InlineError error={deleteError} />}
                <div className="flex gap-2">
                  <Button variant="secondary" className="flex-1" disabled={deleting} onClick={() => setConfirming(false)}>
                    Cancel
                  </Button>
                  <Button variant="danger" className="flex-1" disabled={deleting} onClick={() => void remove()}>
                    {deleting ? <Loader2 className="size-4 animate-spin" aria-hidden /> : <Trash2 className="size-4" aria-hidden />} Delete
                  </Button>
                </div>
              </Card>
            ) : (
              <Button variant="ghost" className="-ml-3 !px-3 !text-danger" onClick={() => setConfirming(true)}>
                <Trash2 className="size-4" aria-hidden /> Delete song
              </Button>
            )}
          </div>
        </section>
      </div>
    </div>
  );
}
