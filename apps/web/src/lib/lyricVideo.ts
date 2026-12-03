/** Makes a video of the whole song: the photo and dedication, with the lyrics lit up as they are sung. Runs in the browser only. */

import { wordProgress, wordTimings, type Song, type WordTiming } from "@songmate/shared";
import { groupSections } from "@/lib/songs";
import { drawPictureBase, makeCanvas, pictureFileName, PICTURE_SHAPES, type PictureBase, type PictureSpec } from "@/lib/lyricPicture";

/** 1080 wide pictures become 720 wide videos: sharp on a phone, quick to make and small to send. */
const SCALE = 2 / 3;
const FPS = 20;
const VIDEO_BITRATE = 900_000;
const AUDIO_BITRATE = 160_000;
const SAMPLE_RATE = 44_100;

const MAX_LINES = 4;
const MAX_SIZE = 76;
const MIN_SIZE = 24;
/** The line being sung is this much bigger. */
const GROW = 1.07;
/** The next lines appear this long before they are sung, when the lines before them are over. */
const LEAD_MS = 2000;

interface VideoLine {
  text: string;
  startMs: number;
  endMs: number;
  words: WordTiming[];
}

type LaidLine = VideoLine & { rows: string[]; top: number };

/** The timed lines, a few at a time: never two sections together, never more than fit on screen. */
export function videoPages(song: Pick<Song, "lines">): VideoLine[][] {
  const timed = song.lines.filter((l) => l.text.trim() && l.endMs > l.startMs);
  return groupSections(timed).flatMap(({ items }) => {
    const lines = items.map(({ line }) => ({ text: line.text.trim(), startMs: line.startMs, endMs: line.endMs, words: wordTimings(line) }));
    const count = Math.ceil(lines.length / MAX_LINES);
    return Array.from({ length: count }, (_, i) => lines.slice(Math.ceil((i * lines.length) / count), Math.ceil(((i + 1) * lines.length) / count)));
  });
}

/** When each page comes on. The title is shown before the first one. */
export function pageStarts(pages: Pick<VideoLine, "startMs" | "endMs">[][]): number[] {
  let before = 0;
  return pages.map((page) => {
    const first = Math.min(...page.map((l) => l.startMs));
    const at = Math.min(first, Math.max(before, first - LEAD_MS));
    before = Math.max(...page.map((l) => l.endMs));
    return at;
  });
}

export interface LyricFilm {
  /** Draws the video as it is at `ms`. */
  draw: (ms: number) => void;
  /** Somewhere the lyrics are lit, for a still preview. */
  previewMs: number;
}

/** Gets `canvas` ready to show any moment of the video. */
export function prepareFilm(canvas: HTMLCanvasElement, spec: PictureSpec, song: Pick<Song, "lines">): LyricFilm {
  const base = drawPictureBase(canvas, spec, SCALE);
  const still = makeCanvas(canvas.width, canvas.height);
  still.getContext("2d")!.drawImage(canvas, 0, 0);

  const { ctx, w, h, rowsOf, write, top, bottom } = base;
  const space = bottom - top;
  const pages = videoPages(song);
  const starts = pageStarts(pages);

  const place = (size: number): LaidLine[][] | null => {
    let fits = true;
    const laid = pages.map((page) => {
      let at = 0;
      const lines = page.map((l) => {
        const line = { ...l, rows: rowsOf(l.text, size, 700), top: at };
        if (line.rows.some((r) => ctx.measureText(r).width * GROW > w - 40)) fits = false;
        at += line.rows.length * size * 1.4 + size * 0.35;
        return line;
      });
      const height = at - size * 0.35;
      if (height > space) fits = false;
      const shift = top + Math.max(0, (space - height) / 2);
      return lines.map((l) => ({ ...l, top: l.top + shift }));
    });
    return fits || size <= MIN_SIZE ? laid : null;
  };
  let size = MAX_SIZE;
  let laid = place(size);
  while (!laid) laid = place((size -= 2));
  const placed = laid;

  let titleSize = 110;
  while (titleSize > MIN_SIZE) {
    const rows = rowsOf(spec.title, titleSize, 800);
    if (rows.length * titleSize * 1.4 <= space && rows.every((r) => ctx.measureText(r).width <= base.width)) break;
    titleSize -= 4;
  }

  const draw = (ms: number) => {
    ctx.save();
    ctx.shadowColor = "transparent";
    ctx.drawImage(still, 0, 0, w, h);
    ctx.restore();

    const page = starts.findLastIndex((at) => ms >= at);
    if (page < 0) {
      const rows = rowsOf(spec.title, titleSize, 800);
      write(rows, titleSize, 800, top + Math.max(0, (space - rows.length * titleSize * 1.4) / 2));
      return;
    }
    const lines = placed[page];
    const now = lines.findLastIndex((l) => ms >= l.startMs && ms < l.endMs);
    lines.forEach((line, i) => {
      if (i === now) drawLine(base, line, size, ms);
      else write(line.rows, size, 700, line.top, ms >= line.endMs ? 0.45 : 0.85);
    });
  };

  const first = pages.flat()[0];
  return { draw, previewMs: first ? (first.startMs + first.endMs) / 2 : 0 };
}

/** The line being sung: bigger, and filled with colour up to where the singer is. */
function drawLine({ ctx, w, ink, light, font }: PictureBase, line: LaidLine, size: number, ms: number) {
  const { index, frac } = wordProgress(line.words, ms);
  ctx.save();
  // Grown from its middle, so it never wraps differently.
  const middle = line.top + (line.rows.length * size * 1.4) / 2;
  ctx.translate(w / 2, middle);
  ctx.scale(GROW, GROW);
  ctx.translate(-w / 2, -middle);
  ctx.font = font(size, 700);

  let first = 0;
  line.rows.forEach((row, i) => {
    const y = line.top + i * size * 1.4 + size * 1.05;
    ctx.fillStyle = ink;
    ctx.fillText(row, w / 2, y);

    const words = row.split(" ");
    const at = index - first;
    first += words.length;
    if (at < 0) return;
    // Words before the one being sung, then the sung share of that one.
    const before = words.slice(0, at).join(" ");
    const upTo = words.slice(0, at + 1).join(" ");
    const full = ctx.measureText(row).width;
    const a = before ? ctx.measureText(`${before} `).width : 0;
    const filled = at >= words.length ? full : a + (ctx.measureText(upTo).width - a) * frac;
    // Cut by width, and drawn as one run of text: Hindi letters join up.
    ctx.save();
    ctx.beginPath();
    ctx.rect(0, y - size * 1.4, w / 2 - full / 2 + filled, size * 2.2);
    ctx.clip();
    ctx.shadowColor = "transparent";
    ctx.fillStyle = light ? "#b3123f" : "#ffd54a";
    ctx.fillText(row, w / 2, y);
    ctx.restore();
  });
  ctx.restore();
}

/** Lets the page respond. Unlike a timer, this isn't slowed down in a hidden tab. */
const breathe = () =>
  new Promise<void>((done) => {
    const channel = new MessageChannel();
    channel.port1.onmessage = () => {
      channel.port1.close();
      done();
    };
    channel.port2.postMessage(0);
  });

/** Thrown with a message to show to the user. */
export class LyricVideoError extends Error {}

/** Makes the MP4. `onProgress` gets 0 to 1. */
export async function makeLyricVideo(
  song: Song,
  spec: PictureSpec,
  { signal, onProgress }: { signal: AbortSignal; onProgress: (done: number) => void },
): Promise<File> {
  if (!song.audio?.full) throw new LyricVideoError("This song has no music yet.");
  if (typeof VideoEncoder === "undefined") throw new LyricVideoError("This browser can't make videos. Try the latest Chrome or Safari.");

  const { AudioBufferSource, BufferTarget, canEncodeAudio, canEncodeVideo, CanvasSource, Mp4OutputFormat, Output, Quality } = await import("mediabunny");
  const { w, h } = PICTURE_SHAPES[spec.shape];
  const size = { width: Math.round(w * SCALE), height: Math.round(h * SCALE) };
  const video = { codec: "avc" as const, quality: new Quality({ bitrate: VIDEO_BITRATE }) };
  if (!(await canEncodeVideo("avc", { ...size, quality: video.quality }))) throw new LyricVideoError("This browser can't make videos. Try the latest Chrome or Safari.");
  const audio = { codec: "aac" as const, quality: new Quality({ bitrate: AUDIO_BITRATE }) };
  const stereo = { numberOfChannels: 2, sampleRate: SAMPLE_RATE };
  // Firefox and older iPhones have no AAC of their own.
  if (!(await canEncodeAudio("aac", { ...stereo, quality: audio.quality }))) (await import("@mediabunny/aac-encoder")).registerAacEncoder();

  let music: AudioBuffer;
  try {
    const res = await fetch(song.audio.full, { signal });
    if (!res.ok) throw new Error(`${res.status}`);
    // Decoding also changes the song to this many channels and this sample rate.
    const ctx = new OfflineAudioContext({ ...stereo, length: 1 });
    music = await ctx.decodeAudioData(await res.arrayBuffer());
  } catch (err) {
    if (signal.aborted) throw err;
    throw new LyricVideoError("The song could not be loaded. Check your connection and try again.");
  }

  // Hindi letters drawn before their font has loaded would come out in another one.
  await document.fonts.ready;
  const canvas = makeCanvas(size.width, size.height);
  const film = prepareFilm(canvas, spec, song);
  const output = new Output({ format: new Mp4OutputFormat({ fastStart: "in-memory" }), target: new BufferTarget() });
  const frames = new CanvasSource(canvas, video);
  const sound = new AudioBufferSource(audio);
  output.addVideoTrack(frames, { frameRate: FPS });
  output.addAudioTrack(sound);
  try {
    await output.start();
    const total = Math.ceil(music.duration * FPS);
    const addSound = async () => {
      await sound.add(music);
      sound.close();
    };
    const addFrames = async () => {
      for (let i = 0; i < total; i++) {
        signal.throwIfAborted();
        film.draw((i * 1000) / FPS);
        await frames.add(i / FPS, 1 / FPS);
        if (i % 8 === 0) {
          onProgress(i / total);
          await breathe();
        }
      }
      frames.close();
    };
    await Promise.all([addSound(), addFrames()]);
    await output.finalize();
  } catch (err) {
    if (output.state !== "finalized" && output.state !== "canceled") await output.cancel().catch(() => {});
    throw err;
  }
  signal.throwIfAborted();
  onProgress(1);
  return new File([output.target.buffer!], pictureFileName(song.title, undefined, "mp4"), { type: "video/mp4" });
}
