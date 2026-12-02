"use client";

import { useEffect, useRef } from "react";
import { Repeat } from "lucide-react";
import { isUserLine, partLabel, type LyricLine, type SingChoice, type Song } from "@songmate/shared";
import { isCatalog, SECTION_LABEL } from "@/lib/songs";
import { c, partColor, tint } from "@/lib/theme";
import { cx } from "@/components/ui";
import { isTimed } from "./key";

/** The lyrics: the line being sung is large and fills with colour. Tap a line to jump to it. */
export function StudioLyrics({
  song,
  choice,
  pos,
  activeIdx,
  loopLineId,
  onSeek,
  className,
}: {
  song: Song;
  choice: SingChoice;
  pos: number;
  activeIdx: number;
  loopLineId: string | null;
  onSeek: (line: LyricLine) => void;
  className?: string;
}) {
  const boxRef = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    const box = boxRef.current;
    const el = box?.querySelector<HTMLElement>(`[data-line="${Math.max(0, activeIdx)}"]`);
    if (box && el && activeIdx >= 0) box.scrollTo({ top: el.offsetTop - box.clientHeight / 2 + el.clientHeight / 2, behavior: "smooth" });
  }, [activeIdx]);

  if (!song.lines.length)
    return <div className={cx("grid place-items-center px-6 text-center text-muted", className)}>No lyrics for this song. Sing along to the music.</div>;

  const timed = song.lines.some(isTimed);
  const catalog = isCatalog(song);

  return (
    <div ref={boxRef} tabIndex={timed ? undefined : 0} className={cx("scrollbar-none relative overflow-y-auto px-3 py-6 sm:px-5", className)}>
      {!timed && <p className="px-3 pb-3 text-sm text-muted">These lyrics have no timing, so we can&apos;t score this song.</p>}
      {song.lines.map((l, i) => {
        const section = i === 0 || song.lines[i - 1].section !== l.section ? SECTION_LABEL[l.section] : null;
        const mine = isUserLine(l.part, choice);
        const active = timed && i === activeIdx && pos < l.endMs + 300;
        const progress = active ? Math.max(0, Math.min(1, (pos - l.startMs) / Math.max(1, l.endMs - l.startMs - 200))) : 0;
        const color = song.isDuet ? partColor[l.part] : c.text;
        const looping = l.id === loopLineId;
        const who = !song.isDuet ? null : !mine ? `${catalog ? "Original" : "AI"} · ${partLabel[l.part]}` : l.part === "both" ? "Together" : choice === "both" ? partLabel[l.part] : "Your part";
        const body = (
          <>
            {who && (
              <span className="mb-0.5 flex items-center gap-1.5 text-xs font-medium" style={{ color: mine ? color : c.faint }}>
                {mine && <span className="size-1.5 rounded-full" style={{ background: color }} />}
                {who}
              </span>
            )}
            <span
              className={cx("block leading-snug font-semibold tracking-tight", active ? "text-2xl sm:text-3xl" : "text-lg sm:text-xl")}
              style={
                active
                  ? {
                      backgroundImage: `linear-gradient(90deg, ${color} ${progress * 100}%, ${tint(c.text, 50)} ${progress * 100}%)`,
                      WebkitBackgroundClip: "text",
                      backgroundClip: "text",
                      color: "transparent",
                    }
                  : { color: mine ? c.text : c.muted }
              }
            >
              {l.text}
            </span>
          </>
        );
        const cls = cx("relative block min-h-11 w-full rounded-[14px] px-3 py-2 text-left transition-opacity duration-200", timed && !active && "opacity-70", looping && "bg-fg/[0.07]");
        return (
          <div key={l.id}>
            {section && <p className="px-3 pt-4 pb-1 text-xs text-faint">{section}</p>}
            {timed && isTimed(l) ? (
              <button type="button" data-line={i} aria-current={active || undefined} onClick={() => onSeek(l)} className={cx(cls, "hover:opacity-100 focus-visible:opacity-100")}>
                {body}
                {looping && <Repeat className="absolute top-3 right-3 size-4 text-accent" aria-label="Looping" />}
              </button>
            ) : (
              <p data-line={i} className={cls}>
                {body}
              </p>
            )}
          </div>
        );
      })}
    </div>
  );
}
