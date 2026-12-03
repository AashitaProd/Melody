"use client";

import { wordProgress, type WordTiming } from "@songmate/shared";
import { c } from "@/lib/theme";

const segmenter = typeof Intl.Segmenter === "function" ? new Intl.Segmenter(undefined, { granularity: "grapheme" }) : null;

/** How many letters a reader sees: in Hindi a consonant and its vowel sign are one. */
const letterCount = (text: string) => Math.max(1, segmenter ? [...segmenter.segment(text)].length : Array.from(text).length);

/**
 * Typed in time: sung words are in colour, the word being sung fills letter by letter over an
 * underline, and the words to come stay readable in white.
 */
export function TypedLine({ words, pos, color }: { words: WordTiming[]; pos: number; color: string }) {
  const { index, frac } = wordProgress(words, pos);
  return words.map((w, i) => {
    const letters = letterCount(w.text);
    const n = i < index ? letters : i > index ? 0 : Math.ceil(frac * letters);
    const now = i === index && frac < 1;
    // Cut by width, not into two elements: Hindi letters join up and must stay in one run of text.
    const pct = (n / letters) * 100;
    return (
      <span key={i}>
        {i > 0 && " "}
        <span
          data-word={now ? "now" : i < index || (i === index && frac >= 1) ? "sung" : "next"}
          className="rounded-sm box-decoration-clone"
          style={{
            // The colour only paints inside the box, and Hindi vowel signs reach past it.
            padding: "0.25em 0.06em",
            margin: "0 -0.06em",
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
