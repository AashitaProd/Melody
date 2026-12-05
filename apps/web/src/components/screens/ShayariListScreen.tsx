"use client";

import Link from "next/link";
import { Archive, Feather, Plus } from "lucide-react";
import { isRtl, SHAYARI_LANGUAGE_LABEL, type Shayari } from "@songmate/shared";
import { useShayaris } from "@/lib/data";
import { BACKGROUNDS, readDesign } from "@/lib/shayariCard";
import { SHAYARI_FONTS } from "@/lib/shayariFonts";
import { ErrorState } from "@/components/ApiState";
import { ListSkeleton } from "@/components/songs/SongRows";
import { EmptyState, LinkButton, PageHeader } from "@/components/ui";

const LIGHT = new Set(["rose", "parchment", "plain"]);

export function ShayariTile({ s }: { s: Shayari }) {
  const design = readDesign(s.design, s.language, s.theme, s.penName);
  const bg = design.background === "photo" ? "night" : design.background;
  const swatch = BACKGROUNDS.find((b) => b.id === bg)?.swatch;
  const date = new Date(s.updatedAt).toLocaleDateString(undefined, { day: "numeric", month: "short", year: "numeric" });
  return (
    <li>
      <Link
        href={`/app/shayari/${s.id}`}
        className="flex h-full flex-col rounded-[18px] p-5 transition-transform duration-150 hover:-translate-y-0.5 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent"
        style={{ background: swatch, color: LIGHT.has(bg) ? "#2a1a1a" : "#fdf6e8" }}
      >
        <div
          dir={isRtl(s.language) ? "rtl" : undefined}
          className="flex-1 text-center text-lg"
          style={{ fontFamily: SHAYARI_FONTS[design.font].family ?? undefined, lineHeight: s.language === "urdu" ? 2 : 1.55 }}
        >
          {s.title && <p className="mb-2 font-semibold">{s.title}</p>}
          {s.lines.slice(0, 2).map((l, i) => (
            <p key={i}>{l}</p>
          ))}
          {s.lines.length > 2 && <p className="mt-1 opacity-70">…</p>}
        </div>
        <p className="mt-4 flex flex-wrap items-center justify-center gap-x-1.5 gap-y-1 text-center text-[12px]">
          {s.status === "draft" && <span className="rounded-md bg-current/15 px-1.5 py-px font-semibold">Draft</span>}
          <span className="opacity-75">
            {SHAYARI_LANGUAGE_LABEL[s.language].label} · {s.lines.length} lines · {date}
          </span>
        </p>
      </Link>
    </li>
  );
}

export function ShayariListScreen() {
  const q = useShayaris();
  const list = q.data ?? [];
  return (
    <div className="mx-auto max-w-4xl animate-fade-up">
      <PageHeader
        eyebrow="Create"
        title="My shayari"
        action={
          list.length > 0 && (
            <LinkButton href="/app/create/shayari">
              <Plus className="size-4" aria-hidden /> New shayari
            </LinkButton>
          )
        }
      />
      {q.error ? (
        <ErrorState error={q.error} onRetry={q.reload} title="Couldn't load your shayari" />
      ) : q.loading ? (
        <ListSkeleton />
      ) : list.length === 0 ? (
        <EmptyState
          icon={<Feather className="size-6" />}
          title="No shayari yet"
          body="Write one from a thought, make it a beautiful card and send it to someone."
          action={<LinkButton href="/app/create/shayari">Write shayari</LinkButton>}
        />
      ) : (
        <ul className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
          {list.map((s) => (
            <ShayariTile key={s.id} s={s} />
          ))}
        </ul>
      )}
      {!q.loading && !q.error && (
        <Link
          href="/app/create/shayari/history?view=archived"
          className="mt-6 inline-flex min-h-11 items-center gap-2 rounded-lg text-sm text-muted hover:text-fg focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent"
        >
          <Archive className="size-4" aria-hidden /> Archived shayari
        </Link>
      )}
    </div>
  );
}
