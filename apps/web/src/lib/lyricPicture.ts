/** Draws a photo, a dedication and lyrics on a canvas, for pictures and for videos. Runs in the browser only: the photo is never uploaded. */

export type PictureShape = "square" | "portrait" | "story";

export const PICTURE_SHAPES: Record<PictureShape, { label: string; w: number; h: number }> = {
  square: { label: "Square", w: 1080, h: 1080 },
  portrait: { label: "Portrait", w: 1080, h: 1350 },
  story: { label: "Story", w: 1080, h: 1920 },
};

/** Everything on the picture except the lyrics. */
export interface PictureSpec {
  photo: ImageBitmap | null;
  /** Which part of the photo stays in view when it is cropped, 0 to 1 each way. */
  focus: { x: number; y: number };
  /** 0 (sharp) to 100. */
  blur: number;
  /** 0 (dark) to 100 (light); 50 leaves the photo as it is. */
  light: number;
  shape: PictureShape;
  to: string;
  from: string;
  message: string;
  title: string;
}

export interface LyricPictureSpec extends PictureSpec {
  /** The chosen lines, one list per section of the song. */
  sections: string[][];
}

const PAD = 96;
const MAX_SIZE = 76;
const MIN_SIZE = 30;
/** Blurring happens on a small copy: fast enough to follow a slider. */
const SMALL_W = 270;
const MAX_RADIUS = 18;
// The page font has no Devanagari; these are the ones phones and computers come with.
const HINDI_FONTS = '"Noto Sans Devanagari", "Kohinoor Devanagari", "Devanagari Sangam MN", "Nirmala UI", Mangal';

/** Where a photo of `iw`×`ih` is cut to fill `w`×`h`. */
export function coverCrop(iw: number, ih: number, w: number, h: number, focus: { x: number; y: number }) {
  const scale = Math.max(w / iw, h / ih);
  const sw = w / scale;
  const sh = h / scale;
  return { sx: (iw - sw) * focus.x, sy: (ih - sh) * focus.y, sw, sh };
}

/** One box-blur pass along rows (`step` 4) or columns, with the edge pixels repeated. */
function blurPass(src: Uint8ClampedArray, dst: Uint8ClampedArray, count: number, length: number, next: number, step: number, r: number) {
  const span = r * 2 + 1;
  for (let i = 0; i < count; i++) {
    for (let ch = 0; ch < 3; ch++) {
      const at = (j: number) => src[i * next + Math.min(length - 1, Math.max(0, j)) * step + ch];
      let sum = 0;
      for (let j = -r; j <= r; j++) sum += at(j);
      for (let j = 0; j < length; j++) {
        dst[i * next + j * step + ch] = sum / span;
        sum += at(j + r + 1) - at(j - r);
      }
    }
  }
}

export function makeCanvas(w: number, h: number) {
  const canvas = document.createElement("canvas");
  canvas.width = w;
  canvas.height = h;
  return canvas;
}

function drawBackground(ctx: CanvasRenderingContext2D, p: PictureSpec, w: number, h: number) {
  if (!p.photo) {
    const g = ctx.createLinearGradient(0, 0, w, h);
    // A canvas can't read CSS variables by itself.
    const css = getComputedStyle(document.documentElement);
    g.addColorStop(0, css.getPropertyValue("--sm-accent").trim() || "#e8344a");
    g.addColorStop(1, css.getPropertyValue("--sm-accent2").trim() || "#5856d6");
    ctx.fillStyle = g;
    ctx.fillRect(0, 0, w, h);
  } else {
    const { sx, sy, sw, sh } = coverCrop(p.photo.width, p.photo.height, w, h, p.focus);
    const radius = Math.round((p.blur / 100) * MAX_RADIUS);
    if (radius === 0) ctx.drawImage(p.photo, sx, sy, sw, sh, 0, 0, w, h);
    else {
      // Not ctx.filter: Safari doesn't have it.
      const small = makeCanvas(SMALL_W, Math.round((SMALL_W * h) / w));
      const sctx = small.getContext("2d", { willReadFrequently: true })!;
      sctx.imageSmoothingQuality = "high";
      sctx.drawImage(p.photo, sx, sy, sw, sh, 0, 0, small.width, small.height);
      const img = sctx.getImageData(0, 0, small.width, small.height);
      const tmp = new Uint8ClampedArray(img.data);
      for (let i = 0; i < 3; i++) {
        blurPass(img.data, tmp, small.height, small.width, small.width * 4, 4, radius);
        blurPass(tmp, img.data, small.width, small.height, 4, small.width * 4, radius);
      }
      sctx.putImageData(img, 0, 0);
      ctx.imageSmoothingQuality = "high";
      ctx.drawImage(small, 0, 0, w, h);
    }
  }
  const shade = (p.light - 50) / 50;
  ctx.fillStyle = shade < 0 ? `rgba(0,0,0,${-shade * 0.85})` : `rgba(255,255,255,${shade * 0.85})`;
  ctx.fillRect(0, 0, w, h);
}

/** Whether what is drawn so far is light enough to need dark letters. */
function isLight(canvas: HTMLCanvasElement): boolean {
  const tiny = makeCanvas(16, 16);
  const tctx = tiny.getContext("2d", { willReadFrequently: true })!;
  tctx.drawImage(canvas, 0, 0, 16, 16);
  const d = tctx.getImageData(0, 0, 16, 16).data;
  let sum = 0;
  for (let i = 0; i < d.length; i += 4) sum += 0.299 * d[i] + 0.587 * d[i + 1] + 0.114 * d[i + 2];
  return sum / 256 / 255 > 0.58;
}

/** Breaks `text` at spaces to fit `width`. A single word wider than that stays whole. */
export function wrapText(text: string, width: number, measure: (s: string) => number): string[] {
  const rows: string[] = [];
  let row = "";
  for (const word of text.trim().split(/\s+/)) {
    const longer = row ? `${row} ${word}` : word;
    if (row && measure(longer) > width) {
      rows.push(row);
      row = word;
    } else row = longer;
  }
  if (row) rows.push(row);
  return rows;
}

/** Where the lyrics go, and the tools to write them there. */
export interface PictureBase {
  ctx: CanvasRenderingContext2D;
  /** Size of the picture, and the width lyrics may take. */
  w: number;
  h: number;
  width: number;
  /** The space for lyrics, between the dedication and the message. */
  top: number;
  bottom: number;
  /** Whether the background is light, so letters are dark. */
  light: boolean;
  ink: string;
  font: (size: number, weight: number) => string;
  rowsOf: (text: string, size: number, weight: number) => string[];
  /** Writes rows downwards from `top` and returns where they end. */
  write: (rows: string[], size: number, weight: number, top: number, alpha?: number) => number;
}

/** Draws everything but the lyrics. `scale` makes a smaller copy with the same layout. */
export function drawPictureBase(canvas: HTMLCanvasElement, p: PictureSpec, scale = 1): PictureBase {
  const { w, h } = PICTURE_SHAPES[p.shape];
  canvas.width = Math.round(w * scale);
  canvas.height = Math.round(h * scale);
  const ctx = canvas.getContext("2d")!;
  ctx.scale(scale, scale);
  drawBackground(ctx, p, w, h);

  const light = isLight(canvas);
  const ink = light ? "#1d1d1f" : "#ffffff";
  const family = `${getComputedStyle(document.body).fontFamily}, ${HINDI_FONTS}, sans-serif`;
  const font = (size: number, weight: number) => `${weight} ${size}px ${family}`;
  const width = w - PAD * 2;
  ctx.textAlign = "center";
  ctx.textBaseline = "alphabetic";
  ctx.fillStyle = ink;
  ctx.shadowColor = light ? "rgba(255,255,255,0.75)" : "rgba(0,0,0,0.6)";
  // A canvas doesn't scale its shadows.
  ctx.shadowBlur = 22 * scale;

  const rowsOf = (text: string, size: number, weight: number) => {
    ctx.font = font(size, weight);
    return wrapText(text, width, (s) => ctx.measureText(s).width);
  };
  const write = (rows: string[], size: number, weight: number, top: number, alpha = 1) => {
    ctx.font = font(size, weight);
    ctx.globalAlpha = alpha;
    for (const row of rows) {
      ctx.fillText(row, w / 2, top + size * 1.05, width);
      top += size * 1.4;
    }
    ctx.globalAlpha = 1;
    return top;
  };

  // The dedication sits at the top, the message and the names at the bottom, the lyrics between them.
  let top = PAD;
  if (p.to.trim()) top = write(rowsOf(`For ${p.to.trim()}`, 48, 700), 48, 700, top) + 40;

  const foot: { rows: string[]; size: number; weight: number; gap: number; alpha: number }[] = [];
  if (p.message.trim()) foot.push({ rows: rowsOf(p.message, 38, 500), size: 38, weight: 500, gap: 18, alpha: 1 });
  if (p.from.trim()) foot.push({ rows: rowsOf(`From ${p.from.trim()}`, 38, 700), size: 38, weight: 700, gap: 18, alpha: 1 });
  foot.push({ rows: rowsOf(`${p.title} · SongMate`, 28, 500), size: 28, weight: 500, gap: 12, alpha: 0.85 });
  const footHeight = foot.reduce((sum, f) => sum + f.gap + f.rows.length * f.size * 1.4, 0);
  let y = h - PAD * 0.75 - footHeight;
  const bottom = y - 30;
  for (const f of foot) y = write(f.rows, f.size, f.weight, y + f.gap, f.alpha);

  return { ctx, w, h, width, top, bottom, light, ink, font, rowsOf, write };
}

/** Draws the picture. False when the lyrics don't fit, even at the smallest size. */
export function drawLyricPicture(canvas: HTMLCanvasElement, p: LyricPictureSpec): boolean {
  const { ctx, width, top, bottom, rowsOf, write } = drawPictureBase(canvas, p);

  const sections = p.sections.filter((s) => s.length > 0);
  for (let size = MAX_SIZE; size >= MIN_SIZE; size -= 2) {
    const laid = sections.map((s) => s.map((line) => rowsOf(line, size, 700)));
    const widest = Math.max(0, ...laid.flat(2).map((row) => ctx.measureText(row).width));
    const height = laid.reduce(
      (sum, s, i) => sum + (i > 0 ? size * 0.9 : 0) + s.reduce((n, rows, j) => n + (j > 0 ? size * 0.2 : 0) + rows.length * size * 1.4, 0),
      0,
    );
    if (size > MIN_SIZE && (height > bottom - top || widest > width)) continue;
    let at = top + Math.max(0, (bottom - top - height) / 2);
    laid.forEach((s, i) => {
      if (i > 0) at += size * 0.9;
      s.forEach((rows, j) => {
        if (j > 0) at += size * 0.2;
        at = write(rows, size, 700, at);
      });
    });
    return height <= bottom - top;
  }
  return true;
}

/** A name for the saved file that keeps Hindi letters. */
export function pictureFileName(title: string, page?: number, ext = "png"): string {
  const name = title.normalize("NFC").replace(/[^\p{L}\p{M}\p{N}]+/gu, "-").replace(/^-+|-+$/g, "");
  return `${name || "lyrics"}-songmate${page ? `-${page}` : ""}.${ext}`;
}
