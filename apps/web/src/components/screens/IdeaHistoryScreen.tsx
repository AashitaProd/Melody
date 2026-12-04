"use client";

import { useEffect, useMemo, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { ArrowLeft, Music, Search, Trash2 } from "lucide-react";
import type { Idea } from "@songmate/shared";
import { refreshIdeas, useIdeas } from "@/lib/ideas";
import { useAccountToken } from "@/lib/data";
import { cap } from "@/lib/songs";
import { useHydrated } from "@/lib/store";
import { ErrorState, InlineError } from "@/components/ApiState";
import { openIdea, parseForm, removeIdea, type CreateForm } from "@/components/create/useCreateForm";
import { EmptyCard } from "@/components/songs/EmptyCard";
import { ListGroup, ListSkeleton } from "@/components/songs/SongRows";
import { CreateArt } from "@/components/site/art";
import { MusicScene } from "@/components/site/MusicScene";
import { relativeDate } from "@/components/songs/songTarget";
import { Button, LinkButton, Notice, PageHeader } from "@/components/ui";

interface Entry {
  idea: Idea;
  form: CreateForm;
  /** Lower case, with the lyrics. */
  search: string;
}

function toEntry(idea: Idea): Entry {
  const form = parseForm(idea.form);
  const lyrics = [form.own, ...(form.suggestions ?? []).map((s) => s.lyrics), ...form.older.map((s) => s.lyrics)];
  const search = [form.thoughts, ...lyrics.flatMap((l) => (l ? [l.title, ...l.lines.map((x) => x.text)] : []))].join("\n").toLowerCase();
  return { idea, form, search };
}

const titleOf = (f: CreateForm) => f.thoughts.trim() || f.own?.title.trim() || f.own?.lines.find((l) => l.text.trim())?.text.trim() || "Lyrics without an idea";

/** Everything written on the Create screen: search it, open it again, delete it. */
export function IdeaHistoryScreen() {
  const router = useRouter();
  const hydrated = useHydrated();
  const signedIn = useAccountToken() !== null;
  const { ideas, loading, error } = useIdeas();
  const [query, setQuery] = useState("");
  const [asking, setAsking] = useState<string | null>(null);

  useEffect(() => {
    void refreshIdeas();
  }, []);

  const entries = useMemo(() => ideas.map(toEntry), [ideas]);
  const q = query.trim().toLowerCase();
  const found = q ? entries.filter((e) => e.search.includes(q)) : entries;

  const list = () => {
    if (!entries.length) {
      if (!hydrated || loading) return <ListSkeleton />;
      if (error != null) return <ErrorState error={error} onRetry={() => void refreshIdeas()} title="Couldn't load your ideas" />;
      return (
        <EmptyCard art={<CreateArt />} title="No ideas yet" action={<LinkButton href="/app/create">Write an idea</LinkButton>} />
      );
    }
    return (
      <>
        {error != null && <InlineError className="mb-4" error={error} onRetry={() => void refreshIdeas()} />}
        {loading && <p className="mb-3 text-sm text-muted">Loading your ideas…</p>}
        {found.length ? (
          <ListGroup>
            {found.map((e) => (
              <IdeaRow
                key={e.idea.id}
                entry={e}
                when={hydrated ? relativeDate(e.idea.updatedAt) : ""}
                asking={asking === e.idea.id}
                onAsk={(on) => setAsking(on ? e.idea.id : null)}
                onOpen={() => {
                  if (openIdea(e.idea.id)) router.push("/app/create");
                }}
                onDelete={() => {
                  setAsking(null);
                  removeIdea(e.idea.id);
                }}
              />
            ))}
          </ListGroup>
        ) : (
          <EmptyCard art={<MusicScene height={96} disc="sm" />} title={`Nothing found for “${query.trim()}”`} />
        )}
      </>
    );
  };

  return (
    <div className="mx-auto max-w-3xl animate-fade-up">
      <Link href="/app/create" className="-mt-2 mb-4 inline-flex min-h-11 items-center gap-1.5 rounded-full text-sm font-medium text-muted transition-colors duration-150 hover:text-fg">
        <ArrowLeft className="size-4" aria-hidden /> Create
      </Link>
      <PageHeader title="Your ideas" />
      {hydrated && !signedIn && entries.length > 0 && (
        <Notice className="mb-4">
          Only in this browser. Sign in to keep them.
        </Notice>
      )}
      {entries.length > 0 && (
        <div className="relative mb-4">
          <Search className="pointer-events-none absolute top-1/2 left-4 size-5 -translate-y-1/2 text-muted" aria-hidden />
          <input
            type="search"
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            autoComplete="off"
            aria-label="Search your ideas"
            placeholder="Search ideas and lyrics"
            className="h-14 w-full rounded-[24px] bg-card pr-4 pl-12 text-lg font-medium placeholder:text-faint focus-visible:outline-2 focus-visible:outline-offset-0 focus-visible:outline-accent"
          />
        </div>
      )}
      {list()}
    </div>
  );
}

function IdeaRow({
  entry: { idea, form },
  when,
  asking,
  onAsk,
  onOpen,
  onDelete,
}: {
  entry: Entry;
  when: string;
  asking: boolean;
  onAsk: (on: boolean) => void;
  onOpen: () => void;
  onDelete: () => void;
}) {
  const title = titleOf(form);
  const takes = (form.suggestions?.length ?? 0) + form.older.length + (form.own ? 1 : 0);
  const meta = [when, cap(form.language), cap(form.mood), takes > 0 && `${takes} lyric${takes === 1 ? "" : "s"}`].filter(Boolean).join(" · ");
  return (
    <li>
      <div className="flex items-start gap-1 pr-2">
        <button
          type="button"
          onClick={onOpen}
          className="min-w-0 flex-1 px-4 py-3.5 text-left transition-colors duration-150 hover:bg-card-hover focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-accent"
        >
          <span className="line-clamp-2 font-semibold tracking-[-0.01em] break-words">{title}</span>
          <span className="mt-0.5 block text-sm text-muted">{meta}</span>
        </button>
        {idea.songId && (
          <Link href={`/app/songs/${idea.songId}`} aria-label="Open the song made from this" title="Open the song" className="mt-2.5 grid size-11 shrink-0 place-items-center rounded-full text-accent transition-colors duration-150 hover:bg-fg/[0.06]">
            <Music className="size-5" />
          </Link>
        )}
        <button type="button" onClick={() => onAsk(true)} aria-label={`Delete “${title.slice(0, 60)}”`} title="Delete" className="mt-2.5 grid size-11 shrink-0 place-items-center rounded-full text-faint transition-colors duration-150 hover:bg-fg/[0.06] hover:text-fg">
          <Trash2 className="size-5" />
        </button>
      </div>
      {asking && (
        <div role="group" aria-label="Delete this idea" className="px-4 pb-4">
          <p className="text-sm">Delete this idea and its lyrics? This can&apos;t be undone.{idea.songId && " The song stays."}</p>
          <div className="mt-3 flex gap-2">
            <Button variant="danger" onClick={onDelete}>
              Delete
            </Button>
            <Button variant="ghost" autoFocus onClick={() => onAsk(false)}>
              Cancel
            </Button>
          </div>
        </div>
      )}
    </li>
  );
}
