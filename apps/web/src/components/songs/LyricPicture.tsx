"use client";

import { useEffect, useMemo, useRef, useState, type PointerEvent, type ReactNode } from "react";
import { ChevronLeft, ChevronRight, Clapperboard, Copy, Download, Gift, ImagePlus, Share2, X } from "lucide-react";
import type { Song } from "@songmate/shared";
import { coverCrop, drawLyricPicture, PICTURE_SHAPES, pictureFileName, type PictureShape } from "@/lib/lyricPicture";
import { LyricVideoError, makeLyricVideo, prepareFilm } from "@/lib/lyricVideo";
import { groupSections, SECTION_LABEL } from "@/lib/songs";
import { Button, Chip, Field, Notice, Segmented } from "@/components/ui";

const INPUT = "w-full rounded-[14px] bg-card px-4 py-3 text-[15px] text-fg placeholder:text-faint";

function useSections(song: Song) {
  return useMemo(() => {
    const groups = groupSections(song.lines.filter((l) => l.text.trim()));
    const total = new Map<string, number>();
    for (const g of groups) total.set(g.section, (total.get(g.section) ?? 0) + 1);
    const seen = new Map<string, number>();
    return groups.map((g) => {
      const n = (seen.get(g.section) ?? 0) + 1;
      seen.set(g.section, n);
      const label = SECTION_LABEL[g.section];
      return {
        chorus: g.section === "chorus",
        label: (total.get(g.section) ?? 0) > 1 ? `${label} ${n}` : label,
        lines: g.items.map(({ line }) => ({ id: line.id, text: line.text.trim() })),
      };
    });
  }, [song.lines]);
}

function Slider({ label, value, onChange, low, high }: { label: string; value: number; onChange: (v: number) => void; low: string; high: string }) {
  return (
    <label className="block">
      <span className="mb-2 block text-[15px] font-semibold">{label}</span>
      <input type="range" min={0} max={100} value={value} onChange={(e) => onChange(Number(e.target.value))} className="sm-range w-full" />
      <span className="mt-1.5 flex justify-between text-[13px] text-muted" aria-hidden>
        <span>{low}</span>
        <span>{high}</span>
      </span>
    </label>
  );
}

/** A button that opens the maker: the whole song as a video, or lyrics as a picture, dedicated to someone, to save or share. */
export function LyricPicture({ song }: { song: Song }) {
  const dialog = useRef<HTMLDialogElement>(null);
  const [open, setOpen] = useState(false);
  useEffect(() => {
    if (open) dialog.current?.showModal();
  }, [open]);

  return (
    <>
      <Button variant="ghost" className="!px-3" onClick={() => setOpen(true)}>
        <Gift className="size-4" aria-hidden /> Dedicate
      </Button>
      {open && (
        <dialog
          ref={dialog}
          onClose={() => setOpen(false)}
          aria-labelledby="lyric-picture-title"
          className="m-auto h-dvh max-h-none w-full max-w-none overflow-y-auto overscroll-contain bg-bg text-fg backdrop:bg-black/60 sm:h-auto sm:max-h-[92dvh] sm:max-w-4xl sm:rounded-[22px]"
        >
          <Maker
            song={song}
            close={
              <button type="button" aria-label="Close" onClick={() => dialog.current?.close()} className="grid size-11 place-items-center rounded-full text-muted hover:bg-fg/[0.06] hover:text-fg">
                <X className="size-5" aria-hidden />
              </button>
            }
          />
        </dialog>
      )}
    </>
  );
}

function Maker({ song, close }: { song: Song; close: ReactNode }) {
  const sections = useSections(song);
  const canvas = useRef<HTMLCanvasElement>(null);
  const fileInput = useRef<HTMLInputElement>(null);
  const drag = useRef<{ x: number; y: number } | null>(null);

  const canFilm = song.status === "ready" && !!song.audio?.full;
  const [kind, setKind] = useState<"video" | "picture">(canFilm ? "video" : "picture");
  /** The finished video, and a link to play it. Thrown away when anything it shows changes. */
  const [film, setFilm] = useState<{ file: File; url: string } | null>(null);
  /** How much of the video is made, 0 to 1; null when none is being made. */
  const [progress, setProgress] = useState<number | null>(null);
  const filming = kind === "video";
  const making = useRef<AbortController | null>(null);

  const [chosen, setChosen] = useState<ReadonlySet<string>>(() => {
    const first = sections.find((s) => s.chorus) ?? sections[0];
    return new Set(first?.lines.map((l) => l.id));
  });
  const [photo, setPhoto] = useState<ImageBitmap | null>(null);
  const [focus, setFocus] = useState({ x: 0.5, y: 0.5 });
  const [blur, setBlur] = useState(20);
  const [light, setLight] = useState(30);
  const [shape, setShape] = useState<PictureShape>("portrait");
  const [to, setTo] = useState("");
  const [from, setFrom] = useState("");
  const [message, setMessage] = useState("");
  const [fits, setFits] = useState(true);
  /** One picture per section, instead of all the chosen lines on one. */
  const [split, setSplit] = useState(false);
  const [page, setPage] = useState(0);
  /** The finished pictures, made ahead of time: Safari only shares straight from a click. */
  const [files, setFiles] = useState<File[] | null>(null);
  const [note, setNote] = useState<{ tone: "info" | "error"; text: string } | null>(null);

  const pages = useMemo(() => {
    const parts = sections.map((s) => ({ label: s.label, lines: s.lines.filter((l) => chosen.has(l.id)).map((l) => l.text) })).filter((s) => s.lines.length > 0);
    return split && parts.length > 1
      ? // A chorus that comes back with the same words would be the same picture again.
        parts
          .filter((s, i) => parts.findIndex((other) => other.lines.join("\n") === s.lines.join("\n")) === i)
          .map((s) => ({ label: s.label, sections: [s.lines] }))
      : [{ label: "", sections: parts.map((s) => s.lines) }];
  }, [sections, chosen, split]);
  const current = Math.min(page, pages.length - 1);

  const dropFilm = () => {
    making.current?.abort();
    making.current = null;
    setProgress(null);
    setFilm(null);
  };
  /** A video being made, or finished, no longer matches once something it shows changes. */
  const change = (apply: () => void) => {
    dropFilm();
    setNote(null);
    apply();
  };
  useEffect(() => () => making.current?.abort(), []);
  useEffect(() => {
    if (film) return () => URL.revokeObjectURL(film.url);
  }, [film]);

  // A still from the video, until there is one to play.
  useEffect(() => {
    if (kind !== "video" || film) return;
    const frame = requestAnimationFrame(() => {
      if (!canvas.current) return;
      const still = prepareFilm(canvas.current, { photo, focus, blur, light, shape, to, from, message, title: song.title }, song);
      still.draw(still.previewMs);
    });
    return () => cancelAnimationFrame(frame);
  }, [kind, film, photo, focus, blur, light, shape, to, from, message, song]);

  useEffect(() => {
    if (kind !== "picture") return;
    let stale = false;
    let timer = 0;
    const common = { photo, focus, blur, light, shape, to, from, message, title: song.title };
    const frame = requestAnimationFrame(() => {
      const el = canvas.current;
      if (!el) return;
      setFiles(null);
      const shown = drawLyricPicture(el, { ...common, sections: pages[current].sections });
      setFits(shown);
      timer = window.setTimeout(async () => {
        const made: File[] = [];
        let all = shown;
        for (const [i, pg] of pages.entries()) {
          const out: HTMLCanvasElement = i === current ? el : document.createElement("canvas");
          if (out !== el) all = drawLyricPicture(out, { ...common, sections: pg.sections }) && all;
          const blob = await new Promise<Blob | null>((done) => out.toBlob(done, "image/png"));
          if (stale) return;
          if (blob) made.push(new File([blob], pictureFileName(song.title, pages.length > 1 ? i + 1 : undefined), { type: "image/png" }));
        }
        setFits(all);
        setFiles(made);
      }, 250);
    });
    return () => {
      stale = true;
      cancelAnimationFrame(frame);
      window.clearTimeout(timer);
    };
  }, [kind, photo, focus, blur, light, shape, to, from, message, pages, current, song.title]);

  const toggle = (ids: string[], on: boolean) =>
    setChosen((old) => {
      const next = new Set(old);
      for (const id of ids) {
        if (on) next.add(id);
        else next.delete(id);
      }
      return next;
    });

  const pickPhoto = async (picked: File | undefined) => {
    if (!picked) return;
    try {
      const opened = await createImageBitmap(picked);
      dropFilm();
      setPhoto(opened);
      setFocus({ x: 0.5, y: 0.5 });
      setNote(null);
    } catch {
      setNote({ tone: "error", text: "This photo could not be opened. Try a JPG or PNG." });
    }
  };

  /** Dragging the picture moves the part of the photo that is in view. */
  const move = (e: PointerEvent<HTMLCanvasElement>) => {
    const last = drag.current;
    const el = canvas.current;
    if (!last || !photo || !el) return;
    const { w, h } = PICTURE_SHAPES[shape];
    const { sw, sh } = coverCrop(photo.width, photo.height, w, h, focus);
    if (filming && progress !== null) dropFilm();
    const perPx = sw / el.clientWidth;
    const shift = (at: number, px: number, spare: number) => (spare < 1 ? at : Math.min(1, Math.max(0, at - (px * perPx) / spare)));
    setFocus({ x: shift(focus.x, e.clientX - last.x, photo.width - sw), y: shift(focus.y, e.clientY - last.y, photo.height - sh) });
    drag.current = { x: e.clientX, y: e.clientY };
  };

  const makeFilm = async () => {
    const control = new AbortController();
    making.current = control;
    setNote(null);
    setProgress(0);
    try {
      const file = await makeLyricVideo(song, { photo, focus, blur, light, shape, to, from, message, title: song.title }, { signal: control.signal, onProgress: (done) => !control.signal.aborted && setProgress(done) });
      if (!control.signal.aborted) setFilm({ file, url: URL.createObjectURL(file) });
    } catch (err) {
      if (control.signal.aborted) return;
      console.error("lyric video", err);
      setNote({ tone: "error", text: err instanceof LyricVideoError ? err.message : "The video could not be made. Please try again." });
    } finally {
      if (making.current === control) {
        making.current = null;
        setProgress(null);
      }
    }
  };

  const empty = chosen.size === 0;
  const allIds = sections.flatMap((s) => s.lines.map((l) => l.id));
  const allChosen = allIds.every((id) => chosen.has(id));
  const output = filming ? film && [film.file] : files;
  const ready = filming ? film !== null : files !== null && files.length === pages.length && fits && !empty;
  const canShare = typeof navigator.share === "function" && (!output?.length || !!navigator.canShare?.({ files: output }));
  const canCopy = typeof ClipboardItem !== "undefined" && !!navigator.clipboard?.write;

  const download = async () => {
    if (!output) return;
    for (const [i, file] of output.entries()) {
      // Browsers drop saves that start at the same moment.
      if (i > 0) await new Promise((done) => window.setTimeout(done, 400));
      const url = URL.createObjectURL(file);
      const a = document.createElement("a");
      a.href = url;
      a.download = file.name;
      a.click();
      window.setTimeout(() => URL.revokeObjectURL(url), 10_000);
    }
    setNote({ tone: "info", text: filming ? "Video downloaded." : output.length > 1 ? `Saving ${output.length} pictures. If your browser asks, allow multiple downloads.` : "Picture downloaded." });
  };

  const share = async () => {
    if (!output?.length) return;
    try {
      await navigator.share({ files: output, title: song.title });
    } catch (err) {
      // Closing the share menu is not a failure.
      if (!(err instanceof DOMException && err.name === "AbortError")) setNote({ tone: "error", text: `Sharing didn't work. Download the ${kind} and send it instead.` });
    }
  };

  const copy = async () => {
    if (!files?.length) return;
    try {
      await navigator.clipboard.write([new ClipboardItem({ "image/png": files[current] })]);
      setNote({ tone: "info", text: "Picture copied. Paste it in a chat or email." });
    } catch {
      setNote({ tone: "error", text: "Copying didn't work. Download the picture instead." });
    }
  };

  const { w, h } = PICTURE_SHAPES[shape];
  return (
    <div className="px-4 pb-6 sm:px-6">
      <div className="sticky top-0 z-10 -mx-4 mb-4 flex items-center justify-between bg-bg px-4 py-2 sm:-mx-6 sm:px-6">
        <h2 id="lyric-picture-title" className="text-xl font-semibold tracking-tight">
          Dedicate this song
        </h2>
        {close}
      </div>

      {canFilm && (
        <div className="mb-5">
          <Segmented
            label="What to make"
            value={kind}
            onChange={(v) => {
              dropFilm();
              setNote(null);
              setFiles(null);
              setKind(v);
            }}
            options={[
              { value: "video", label: "Video with song" },
              { value: "picture", label: "Picture" },
            ]}
          />
        </div>
      )}

      <div className="grid gap-8 md:grid-cols-[minmax(0,1fr)_minmax(0,1fr)]">
        <div className="md:sticky md:top-16 md:self-start">
          {filming && film && (
            <video src={film.url} controls playsInline aria-label="Your video" className="mx-auto block max-h-[55dvh] max-w-full rounded-[14px] bg-black" style={{ aspectRatio: `${w} / ${h}` }} />
          )}
          <canvas
            ref={canvas}
            hidden={filming && film !== null}
            role="img"
            aria-label={filming ? "Preview of your video" : "Preview of your lyric picture"}
            className={photo ? "mx-auto block max-h-[55dvh] max-w-full cursor-move touch-none rounded-[14px]" : "mx-auto block max-h-[55dvh] max-w-full rounded-[14px]"}
            style={{ aspectRatio: `${w} / ${h}` }}
            onPointerDown={(e) => {
              e.currentTarget.setPointerCapture(e.pointerId);
              drag.current = { x: e.clientX, y: e.clientY };
            }}
            onPointerMove={move}
            onPointerUp={() => (drag.current = null)}
            onPointerCancel={() => (drag.current = null)}
          />
          {photo && !(filming && film) && <p className="mt-2 text-center text-[13px] text-muted">Drag the picture to move your photo.</p>}
          {!filming && pages.length > 1 && (
            <div className="mt-2 flex items-center justify-center gap-3 text-sm">
              <Button variant="ghost" className="!px-3" aria-label="Previous picture" disabled={current === 0} onClick={() => setPage(current - 1)}>
                <ChevronLeft className="size-5" aria-hidden />
              </Button>
              <span className="min-w-28 text-center tabular-nums" aria-live="polite">
                {pages[current].label} · {current + 1} of {pages.length}
              </span>
              <Button variant="ghost" className="!px-3" aria-label="Next picture" disabled={current === pages.length - 1} onClick={() => setPage(current + 1)}>
                <ChevronRight className="size-5" aria-hidden />
              </Button>
            </div>
          )}
          {filming && !film ? (
            <div className="mt-4">
              {progress === null ? (
                <Button className="w-full" onClick={() => void makeFilm()}>
                  <Clapperboard className="size-4" aria-hidden /> Make video
                </Button>
              ) : (
                <div className="flex items-center gap-3">
                  <div className="min-w-0 flex-1">
                    <p className="mb-1.5 text-sm tabular-nums">Making your video… {Math.round(progress * 100)}%</p>
                    <div role="progressbar" aria-label="Making your video" aria-valuenow={Math.round(progress * 100)} aria-valuemin={0} aria-valuemax={100} className="h-2 overflow-hidden rounded-full bg-fg/10">
                      <div className="h-full rounded-full bg-accent transition-[width] duration-200" style={{ width: `${progress * 100}%` }} />
                    </div>
                  </div>
                  <Button variant="ghost" className="!px-3" onClick={dropFilm}>
                    Cancel
                  </Button>
                </div>
              )}
              <p className="mt-2 text-center text-[13px] text-muted">{progress === null ? "The whole song plays with your photo, lyrics and dedication." : "Keep this page open."}</p>
            </div>
          ) : (
            <div className="mt-4 flex flex-wrap gap-2">
              <Button className="flex-1" disabled={!ready} onClick={() => void download()}>
                <Download className="size-4" aria-hidden /> {!filming && pages.length > 1 ? `Download ${pages.length}` : "Download"}
              </Button>
              {canShare ? (
                <Button variant="secondary" className="flex-1" disabled={!ready} onClick={() => void share()}>
                  <Share2 className="size-4" aria-hidden /> {!filming && pages.length > 1 ? `Share ${pages.length}` : "Share"}
                </Button>
              ) : (
                !filming && canCopy && (
                  <Button variant="secondary" className="flex-1" disabled={!ready} onClick={() => void copy()}>
                    <Copy className="size-4" aria-hidden /> Copy picture
                  </Button>
                )
              )}
            </div>
          )}
          {!filming && (empty || !fits) && (
            <Notice tone="warn" className="mt-3">
              {empty ? "Choose at least one line." : "That's too much for this picture. Choose fewer lines, a taller shape or one picture per paragraph."}
            </Notice>
          )}
          {note && (
            <Notice tone={note.tone} className="mt-3">
              {note.text}
            </Notice>
          )}
        </div>

        <div className="min-w-0 space-y-7">
          <Field label="Dedicate it">
            <div className="space-y-2">
              <div className="grid grid-cols-2 gap-2">
                <input className={INPUT} value={to} maxLength={40} onChange={(e) => change(() => setTo(e.target.value))} placeholder="For (name)" aria-label="For" />
                <input className={INPUT} value={from} maxLength={40} onChange={(e) => change(() => setFrom(e.target.value))} placeholder="From (name)" aria-label="From" />
              </div>
              <textarea className={`${INPUT} resize-none`} rows={2} value={message} maxLength={120} onChange={(e) => change(() => setMessage(e.target.value))} placeholder="Short message (optional)" aria-label="Short message" />
            </div>
          </Field>

          <Field label="Photo" hint="Your photo stays on this device">
            <input
              ref={fileInput}
              type="file"
              accept="image/*"
              hidden
              onChange={(e) => {
                void pickPhoto(e.target.files?.[0]);
                e.target.value = "";
              }}
            />
            <div className="flex gap-2">
              <Button variant="secondary" className="flex-1" onClick={() => fileInput.current?.click()}>
                <ImagePlus className="size-4" aria-hidden /> {photo ? "Change photo" : "Choose photo"}
              </Button>
              {photo && (
                <Button variant="ghost" onClick={() => change(() => setPhoto(null))}>
                  Remove
                </Button>
              )}
            </div>
          </Field>
          {photo && <Slider label="Blur" value={blur} onChange={(v) => change(() => setBlur(v))} low="Sharp" high="Blurred" />}
          <Slider label="Light" value={light} onChange={(v) => change(() => setLight(v))} low="Dark" high="Light" />

          <Field label="Shape">
            <Segmented label="Shape" value={shape} onChange={(v) => change(() => setShape(v))} options={(Object.keys(PICTURE_SHAPES) as PictureShape[]).map((value) => ({ value, label: PICTURE_SHAPES[value].label }))} />
          </Field>

          {!filming && (
            <Field label="Lyrics" hint={`${chosen.size} ${chosen.size === 1 ? "line" : "lines"}`}>
              <div className="mb-3 flex flex-wrap gap-2">
                <Chip active={allChosen} onClick={() => toggle(allIds, !allChosen)}>
                  All
                </Chip>
                {sections.map((s) => {
                  const ids = s.lines.map((l) => l.id);
                  const all = ids.every((id) => chosen.has(id));
                  return (
                    <Chip key={ids[0]} active={all} onClick={() => toggle(ids, !all)}>
                      {s.label}
                    </Chip>
                  );
                })}
              </div>
              {sections.filter((s) => s.lines.some((l) => chosen.has(l.id))).length > 1 && (
                <div className="mb-3">
                  <Segmented
                    label="Pictures"
                    value={split}
                    onChange={(v) => {
                      setSplit(v);
                      setPage(0);
                    }}
                    options={[
                      { value: false, label: "All in one picture" },
                      { value: true, label: "One per paragraph" },
                    ]}
                  />
                </div>
              )}
              <div className="max-h-80 space-y-3 overflow-y-auto rounded-[14px] bg-card py-3">
                {sections.map((s) => (
                  <div key={s.lines[0].id}>
                    <p className="px-4 text-[13px] font-semibold text-accent">{s.label}</p>
                    <ul>
                      {s.lines.map((l) => (
                        <li key={l.id}>
                          <label className="flex min-h-11 cursor-pointer items-center gap-3 px-4 py-1.5 text-[15px]">
                            <input type="checkbox" checked={chosen.has(l.id)} onChange={(e) => toggle([l.id], e.target.checked)} className="size-4 shrink-0 accent-accent" />
                            <span className="min-w-0 break-words">{l.text}</span>
                          </label>
                        </li>
                      ))}
                    </ul>
                  </div>
                ))}
              </div>
            </Field>
          )}
        </div>
      </div>
    </div>
  );
}
