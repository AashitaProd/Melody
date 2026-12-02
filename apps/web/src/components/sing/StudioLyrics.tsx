"use client";

import { useEffect, useMemo, useRef } from "react";
import { Repeat } from "lucide-react";
import { isUserLine, partLabel, wordProgress, wordTimings, type LyricLine, type SingChoice, type Song, type WordTiming } from "@songmate/shared";
import { isCatalog, SECTION_LABEL } from "@/lib/songs";
import { c, partColor } from "@/lib/theme";
import { cx } from "@/components/ui";
import { isTimed } from "./key";

/**
 * Typed in time: sung words are in colour, the word being sung fills letter by letter over an
 * underline, and the words to come stay readable in white.
 */
function TypedLine({ words, pos, color }: { words: WordTiming[]; pos: number; color: string }) {
  const { index, frac } = wordProgress(words, pos);
  return words.map((w, i) => {
    const letters = Array.from(w.text);
    const n = i < index ? letters.length : i > index ? 0 : Math.ceil(frac * letters.length);
    const now = i === index && frac < 1;
    // Cut by width, not into two elements: Hindi letters join up and must stay in one run of text.
    const pct = (n / letters.length) * 100;
    return (
      <span key={i}>
        {i > 0 && " "}
        <span
          data-word={now ? "now" : i < index || (i === index && frac >= 1) ? "sung" : "next"}
          className="rounded-sm box-decoration-clone"
          style={{
            backgroundImage: `linear-gradient(90deg, ${color} ${pct}%, ${c.text} ${pct}%)`,
            WebkitBackgroundClip: "text",
            backgroundClip: "text",
            color: "transparent",
            ...(now && { textDecoration: "underline", textDecorationColor: color, textDecorationThickness: 3, textUnderlineOffset: 6 }),
          }}
        >
          {w.text}
        </span>
      </span>
    );
  });
}

/** The lyrics: the line to sing is large and types itself out word by word. Tap a line to jump to it. */
export function StudioLyrics({
  song,
  choice,
  pos,
  activeIdx,
  countdown,
  loopLineId,
  onSeek,
  className,
}: {
  song: Song;
  choice: SingChoice;
  pos: number;
  /** The line being sung, or the one to get ready for. */
  activeIdx: number;
  /** Seconds until the active line starts, when it has not yet. */
  countdown: number | null;
  loopLineId: string | null;
  onSeek: (line: LyricLine) => void;
  className?: string;
}) {
  const boxRef = useRef<HTMLDivElement | null>(null);
  const words = useMemo(() => song.lines.map((l) => (isTimed(l) ? wordTimings(l) : [])), [song.lines]);

  // The active line sits near the top, so the next lines are in view before they are sung.
  useEffect(() => {
    const box = boxRef.current;
    const el = box?.querySelector<HTMLElement>(`[data-line="${activeIdx}"]`);
    if (box && el) box.scrollTo({ top: Math.max(0, el.offsetTop - (box.clientHeight < 200 ? 8 : 20)), behavior: "smooth" });
  }, [activeIdx]);

  // A long line can be taller than the box on a short phone: follow the word being sung down it.
  const wordIdx = activeIdx >= 0 && words[activeIdx]?.length ? wordProgress(words[activeIdx], pos).index : -1;
  useEffect(() => {
    const box = boxRef.current;
    const word = wordIdx > 0 ? box?.querySelector<HTMLElement>('[aria-current] [data-word="now"]') : null;
    if (!box || !word) return;
    const below = word.getBoundingClientRect().bottom + 12 - box.getBoundingClientRect().bottom;
    if (below > 0) box.scrollBy({ top: below, behavior: "smooth" });
  }, [activeIdx, wordIdx]);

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
        const active = timed && i === activeIdx;
        const next = timed && i === activeIdx + 1;
        const past = timed && i < activeIdx;
        const singing = active && pos >= l.startMs;
        const tag = active ? (singing ? "Now" : countdown != null ? `In ${countdown}` : "Get ready") : next ? "Next" : null;
        const color = song.isDuet ? partColor[l.part] : c.text;
        const looping = l.id === loopLineId;
        const who = !song.isDuet ? null : !mine ? `${catalog ? "Original" : "AI"} · ${partLabel[l.part]}` : l.part === "both" ? "Together" : choice === "both" ? partLabel[l.part] : "Your part";
        const body = (
          <>
            {(who || tag) && (
              <span className="mb-0.5 flex items-center gap-1.5 text-xs font-medium" style={{ color: mine ? color : c.faint }}>
                {tag && (
                  <span className={cx("rounded-full px-2 py-0.5 font-semibold tabular-nums", active ? "bg-fg text-bg" : "bg-fg/10 text-fg")}>{tag}</span>
                )}
                {who && mine && <span className="size-1.5 rounded-full" style={{ background: color }} />}
                {who}
              </span>
            )}
            <span
              className={cx("block leading-snug font-semibold tracking-tight", active ? "text-[1.75rem] sm:text-4xl max-lg:[@media(max-height:719px)]:text-[1.375rem]" : next ? "text-xl sm:text-2xl" : "text-lg sm:text-xl")}
              style={{ color: mine || next ? c.text : c.muted }}
            >
              {active && words[i].length ? <TypedLine words={words[i]} pos={pos} color={mine ? (song.isDuet ? color : c.accent) : c.muted} /> : l.text}
            </span>
          </>
        );
        const cls = cx("relative block min-h-11 w-full rounded-[14px] px-3 py-2 text-left transition-opacity duration-200", past ? "opacity-35" : next ? "opacity-85" : timed && !active && "opacity-55", looping && "bg-fg/[0.07]");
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
