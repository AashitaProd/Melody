/**
 * The words on a picture, shared by the shayari card and the song picture (and their videos): where they sit,
 * the solid panel behind them, and words styled one by one. Words are drawn whole, one at a time, so Hindi
 * and Urdu letters still join up inside each word. Browser only.
 */

/** A point as a share of the picture's width and height, 0 to 1 each way. */
export interface Place {
  x: number;
  y: number;
}

export interface Box {
  x: number;
  y: number;
  w: number;
  h: number;
}

/** Behind the words, on a photo: nothing, or a solid panel so they read on any photo. */
export type Backdrop = "none" | "opaque";

/** Words the user styled: a range of one line, in letters of the trimmed line, always whole words. */
export interface TextMark<L = number> {
  line: L;
  start: number;
  end: number;
  /** A colour (#rrggbb), or "auto" for the picture's own ink. */
  color?: string;
  bold?: boolean;
  italic?: boolean;
}

/** How one word looks. `accent` is the picture's accent colour (the AI's special words). */
export interface WordStyle {
  color?: string;
  bold?: boolean;
  italic?: boolean;
  accent?: boolean;
}

/** A styled range before it is split into words. */
export type Span = WordStyle & { start: number; end: number };

export interface Word {
  text: string;
  start: number;
  end: number;
}

export const PANEL_PAD = 36;
const PANEL_RADIUS = 30;

export const clamp = (v: number, lo: number, hi: number) => Math.min(hi, Math.max(lo, v));

/** The words of a line, with where each starts and ends in the trimmed line. */
export const wordsOf = (line: string): Word[] => Array.from(line.trim().matchAll(/\S+/g), (m) => ({ text: m[0], start: m.index ?? 0, end: (m.index ?? 0) + m[0].length }));

/** Each word's look: every span that covers its first letter, later spans over earlier ones. */
export function stylesOf(words: Word[], spans: Span[]): WordStyle[] {
  return words.map((w) => {
    const s: WordStyle = {};
    for (const m of spans) {
      if (!(m.start <= w.start && w.start < m.end)) continue;
      if (m.color !== undefined) s.color = m.color;
      if (m.bold !== undefined) s.bold = m.bold;
      if (m.italic !== undefined) s.italic = m.italic;
      if (m.accent !== undefined) s.accent = m.accent;
    }
    return s;
  });
}

/** The special words the AI picked, found in `line` and widened to whole words: in the accent colour and bold. */
export function highlightSpans(line: string, phrases: string[]): Span[] {
  const text = line.trim();
  const words = wordsOf(text);
  const spans: Span[] = [];
  for (const raw of phrases) {
    const phrase = raw.trim();
    if (!phrase) continue;
    for (let at = text.indexOf(phrase); at >= 0; at = text.indexOf(phrase, at + phrase.length)) {
      const end = at + phrase.length;
      const first = words.find((w) => w.end > at);
      const last = [...words].reverse().find((w) => w.start < end);
      if (first && last) spans.push({ start: first.start, end: last.end, accent: true, bold: true });
    }
  }
  return spans;
}

/** The colour a word is drawn in. */
export const colorOf = (s: WordStyle, ink: string, accent: string) => (s.color && s.color !== "auto" ? s.color : s.color === "auto" ? ink : s.accent ? accent : ink);

const COLOR = /^#[0-9a-f]{6}$/i;
export const readColor = (v: unknown): string | null => (typeof v === "string" && COLOR.test(v) ? v.toLowerCase() : null);
export const readPlace = (v: unknown): Place | null => {
  const p = v as Record<string, unknown> | null;
  if (!p || typeof p !== "object" || typeof p.x !== "number" || typeof p.y !== "number" || !Number.isFinite(p.x) || !Number.isFinite(p.y)) return null;
  return { x: clamp(p.x, 0, 1), y: clamp(p.y, 0, 1) };
};
export const readBackdrop = (v: unknown): Backdrop => (v === "opaque" ? "opaque" : "none");

/** Saved marks, checked one by one. */
export function readMarks<L extends number | string>(raw: unknown, isLine: (v: unknown) => v is L, max = 300): TextMark<L>[] {
  if (!Array.isArray(raw)) return [];
  const out: TextMark<L>[] = [];
  for (const item of raw.slice(0, max)) {
    if (!item || typeof item !== "object") continue;
    const r = item as Record<string, unknown>;
    if (!isLine(r.line) || !Number.isInteger(r.start) || !Number.isInteger(r.end)) continue;
    const start = r.start as number;
    const end = r.end as number;
    if (start < 0 || end <= start || end > 2000) continue;
    const mark: TextMark<L> = { line: r.line, start, end };
    if (r.color === "auto") mark.color = "auto";
    else if (readColor(r.color)) mark.color = readColor(r.color)!;
    if (typeof r.bold === "boolean") mark.bold = r.bold;
    if (typeof r.italic === "boolean") mark.italic = r.italic;
    if (mark.color !== undefined || mark.bold !== undefined || mark.italic !== undefined) out.push(mark);
  }
  return out;
}

export const isLineIndex = (v: unknown): v is number => Number.isInteger(v) && (v as number) >= 0 && (v as number) < 100;
export const isLineId = (v: unknown): v is string => typeof v === "string" && v.length > 0 && v.length <= 64;

export type StyleChange = { color?: string; bold?: boolean; italic?: boolean } | "clear";

const plain = (s: WordStyle) => s.color === undefined && s.bold === undefined && s.italic === undefined;
const same = (a: WordStyle, b: WordStyle) => a.color === b.color && a.bold === b.bold && a.italic === b.italic;

/** The marks after changing the look of words `picked` (indexes) of one line: one mark per run of words that look alike. */
export function restyle<L>(marks: TextMark<L>[], line: L, text: string, picked: Iterable<number>, change: StyleChange): TextMark<L>[] {
  const words = wordsOf(text);
  const styles: WordStyle[] = stylesOf(
    words,
    marks.filter((m) => m.line === line),
  ).map(({ color, bold, italic }) => ({ color, bold, italic }));
  for (const i of picked) if (styles[i]) styles[i] = change === "clear" ? {} : { ...styles[i], ...change };
  const out: TextMark<L>[] = [];
  for (let i = 0; i < words.length; ) {
    const s = styles[i];
    if (plain(s)) {
      i++;
      continue;
    }
    let j = i;
    while (j + 1 < words.length && same(styles[j + 1], s)) j++;
    const mark: TextMark<L> = { line, start: words[i].start, end: words[j].end };
    if (s.color !== undefined) mark.color = s.color;
    if (s.bold !== undefined) mark.bold = s.bold;
    if (s.italic !== undefined) mark.italic = s.italic;
    out.push(mark);
    i = j + 1;
  }
  return [...marks.filter((m) => m.line !== line), ...out];
}

/** Marks of one line, as spans. */
export const spansOf = <L>(marks: TextMark<L>[], line: L): Span[] => marks.filter((m) => m.line === line);

// ---------------------------------------------------------------------------------------------------------
// Drawing

/** The canvas font for a word: its size, and whether it is bold or slanted. */
export type FontOf = (size: number, bold: boolean, italic: boolean) => string;

/** How much an outline thickens bold words of a font with no bold of its own. */
export const FAKE_BOLD = 0.035;

/** A line of words, each with its look. */
export interface RichLine {
  words: Word[];
  styles: WordStyle[];
}

export const richLine = (text: string, spans: Span[] = []): RichLine => {
  const words = wordsOf(text);
  return { words, styles: stylesOf(words, spans) };
};

export type Measure = ReturnType<typeof makeMeasure>;

/** Measures words in their own fonts, remembering each. */
export function makeMeasure(ctx: CanvasRenderingContext2D, fontOf: FontOf) {
  const cache = new Map<string, number>();
  const one = (text: string, font: string) => {
    const key = `${font}\u0000${text}`;
    let width = cache.get(key);
    if (width === undefined) {
      ctx.font = font;
      width = ctx.measureText(text).width;
      cache.set(key, width);
    }
    return width;
  };
  const word = (line: RichLine, i: number, size: number) => one(line.words[i].text, fontOf(size, !!line.styles[i].bold, !!line.styles[i].italic));
  const space = (size: number) => one(" ", fontOf(size, false, false));
  /** Words [from, to) with a space between each. */
  const span = (line: RichLine, from: number, to: number, size: number) => {
    let sum = 0;
    for (let i = from; i < to; i++) sum += word(line, i, size);
    return sum + Math.max(0, to - from - 1) * space(size);
  };
  return { word, space, span };
}

export type Row = [from: number, to: number];

/** Breaks a line into rows that fit `width`. With `even`, as few rows as that, each about as long as the others. */
export function wrapRich(line: RichLine, size: number, width: number, m: Measure, even = true): Row[] {
  const n = line.words.length;
  if (!n) return [];
  const greedy = (wd: number) => {
    const rows: Row[] = [];
    let from = 0;
    for (let i = 1; i < n; i++)
      if (m.span(line, from, i + 1, size) > wd) {
        rows.push([from, i]);
        from = i;
      }
    rows.push([from, n]);
    return rows;
  };
  const rows = greedy(width);
  if (!even || rows.length < 2) return rows;
  let lo = 0;
  let hi = width;
  while (hi - lo > 4) {
    const mid = (lo + hi) / 2;
    if (greedy(mid).length > rows.length) lo = mid;
    else hi = mid;
  }
  return greedy(hi);
}

export const rowWidth = (line: RichLine, row: Row, size: number, m: Measure) => m.span(line, row[0], row[1], size);

/**
 * Writes one row: `x` is its left edge, middle or right edge (`align`), `y` the baseline. Right-to-left lines
 * put their first word on the right. Returns each word's left and right edge. `fakeBold` (a share of the size)
 * thickens bold words with an outline, for fonts that have no bold of their own.
 */
export function drawRow(
  ctx: CanvasRenderingContext2D,
  line: RichLine,
  [from, to]: Row,
  size: number,
  m: Measure,
  fontOf: FontOf,
  x: number,
  y: number,
  align: "left" | "center" | "right",
  rtl: boolean,
  color: (s: WordStyle) => string,
  fakeBold = 0,
): { l: number; r: number }[] {
  const width = m.span(line, from, to, size);
  const left = align === "left" ? x : align === "right" ? x - width : x - width / 2;
  const gap = m.space(size);
  const edges: { l: number; r: number }[] = [];
  let at = rtl ? left + width : left;
  ctx.textAlign = "left";
  for (let i = from; i < to; i++) {
    const s = line.styles[i];
    const ww = m.word(line, i, size);
    const l = rtl ? at - ww : at;
    ctx.font = fontOf(size, !!s.bold, !!s.italic);
    ctx.fillStyle = color(s);
    ctx.fillText(line.words[i].text, l, y);
    if (s.bold && fakeBold > 0) {
      ctx.save();
      ctx.shadowColor = "transparent";
      ctx.strokeStyle = ctx.fillStyle;
      ctx.lineWidth = size * fakeBold;
      ctx.lineJoin = "round";
      ctx.strokeText(line.words[i].text, l, y);
      ctx.restore();
    }
    edges.push({ l, r: l + ww });
    at = rtl ? l - gap : l + ww + gap;
  }
  return edges;
}

/** Whether a colour is light enough to need dark letters on it. */
export function isLightColor(hex: string): boolean {
  const n = parseInt(hex.slice(1), 16);
  return (0.299 * ((n >> 16) & 255) + 0.587 * ((n >> 8) & 255) + 0.114 * (n & 255)) / 255 > 0.58;
}

/** The letters' colours on a solid panel. */
export const panelLook = (panel: string) => (isLightColor(panel) ? { ink: "#1d1d1f", accent: "#9c1238" } : { ink: "#ffffff", accent: "#ffd54a" });

/** The solid panel behind words in `box`. */
export function drawPanel(ctx: CanvasRenderingContext2D, box: Box, color: string, pad = PANEL_PAD) {
  ctx.save();
  ctx.shadowColor = "transparent";
  ctx.globalAlpha = 1;
  ctx.fillStyle = color;
  ctx.beginPath();
  const r = [box.x - pad, box.y - pad, box.w + pad * 2, box.h + pad * 2] as const;
  if (typeof ctx.roundRect === "function") ctx.roundRect(...r, PANEL_RADIUS);
  else ctx.rect(...r);
  ctx.fill();
  ctx.restore();
}

/**
 * Where a block of words `box` (as laid out) goes when its middle is asked to be at `at`, kept `margin` inside
 * a `w`×`h` picture (and above `lowest`). Returns how far it moves and where it ends up.
 */
export function moveBlock(box: Box, at: Place, w: number, h: number, margin: number, lowest = h - margin): { dx: number; dy: number; box: Box; center: Place } {
  const cx = box.w + margin * 2 >= w ? w / 2 : clamp(at.x * w, margin + box.w / 2, w - margin - box.w / 2);
  const cy = box.h + margin >= lowest ? (margin + lowest) / 2 : clamp(at.y * h, margin + box.h / 2, lowest - box.h / 2);
  const dx = cx - (box.x + box.w / 2);
  const dy = cy - (box.y + box.h / 2);
  return { dx, dy, box: { x: box.x + dx, y: box.y + dy, w: box.w, h: box.h }, center: { x: cx / w, y: cy / h } };
}

/** How far a block moves: nowhere without a place. */
export function placeBlock(box: Box, at: Place | null, w: number, h: number, margin: number, lowest?: number) {
  return at ? moveBlock(box, at, w, h, margin, lowest) : { dx: 0, dy: 0, box, center: { x: (box.x + box.w / 2) / w, y: (box.y + box.h / 2) / h } };
}
