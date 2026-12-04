"use client";

import { useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import Link from "next/link";
import { Archive, ArchiveRestore, Check, ChevronLeft, ChevronRight, Clapperboard, Copy, Crosshair, Download, FileClock, Gift, Highlighter, ImagePlus, Loader2, Share2, SlidersHorizontal, Type, X } from "lucide-react";
import type { Song } from "@songmate/shared";
import { errorMessage } from "@/lib/api";
import { coverCrop, PICTURE_SHAPES, pictureFileName, pictureFontReady, prepareLyricPicture, readSongPicture, scriptOf, songFonts, type PictureShape, type PictureSpec, type SongPictureDesign } from "@/lib/lyricPicture";
import { LyricVideoError, makeLyricVideo, prepareFilm } from "@/lib/lyricVideo";
import { dropPhoto, keepPhoto, loadPhoto } from "@/lib/photoStore";
import { archiveSong, saveSongPicture } from "@/lib/pictureApi";
import type { Box, Place, TextMark } from "@/lib/pictureText";
import { SHAYARI_FONTS } from "@/lib/shayariFonts";
import { groupSections, SECTION_LABEL } from "@/lib/songs";
import { Button, Chip, Field, Notice, Segmented, cx } from "@/components/ui";
import { MenuButton } from "@/components/picture/controls";
import { FilterPanel, FontPanel } from "@/components/picture/panels";
import { PreviewCanvas } from "@/components/picture/PreviewCanvas";
import { WordStyler } from "@/components/picture/WordStyler";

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


/** What the preview shows, ready to be drawn with the words somewhere else while they are dragged. */
type Shown = { draw: (at?: Place | null) => void; place: (at?: Place | null) => { box: Box; center: Place } };
type Where = { box: Box; center: Place };

const DESIGN_MAX = 16 * 1024;

function Maker({ song, close }: { song: Song; close: ReactNode }) {
  const sections = useSections(song);
  const canvas = useRef<HTMLCanvasElement>(null);
  const fileInput = useRef<HTMLInputElement>(null);
  const shownRef = useRef<Shown | null>(null);

  const canFilm = song.status === "ready" && !!song.audio?.full;
  const language = useMemo(() => scriptOf(song.lines.map((l) => l.text)), [song.lines]);
  /** The saved draft, or the chorus (else the first section) on its own. */
  const [design, setDesign] = useState<SongPictureDesign>(() => {
    const first = sections.find((s) => s.chorus) ?? sections[0];
    return readSongPicture(song.picture, song, first?.lines.map((l) => l.id) ?? []);
  });
  const designKey = JSON.stringify(design);
  const [savedKey, setSavedKey] = useState<string | null>(() => (song.picture ? designKey : null));
  const [saving, setSaving] = useState(false);
  const [archived, setArchived] = useState(song.archived ?? false);
  const [archiving, setArchiving] = useState<"confirm" | "busy" | null>(null);

  const kind = design.kind;
  const filming = kind === "video";
  /** The finished video, and a link to play it. Thrown away when anything it shows changes. */
  const [film, setFilm] = useState<{ file: File; url: string } | null>(null);
  /** How much of the video is made, 0 to 1; null when none is being made. */
  const [progress, setProgress] = useState<number | null>(null);
  const making = useRef<AbortController | null>(null);

  const chosen = useMemo(() => new Set(design.lines), [design.lines]);
  const [photo, setPhoto] = useState<ImageBitmap | null>(null);
  const [fits, setFits] = useState(true);
  const [where, setWhere] = useState<Where | null>(null);
  const [page, setPage] = useState(0);
  /** The finished pictures, made ahead of time: Safari only shares straight from a click. */
  const [files, setFiles] = useState<File[] | null>(null);
  const [note, setNote] = useState<{ tone: "info" | "error"; text: ReactNode } | null>(null);
  const [menu, setMenu] = useState<"font" | "filters" | null>(null);
  const [styling, setStyling] = useState(false);
  const openMenu = (m: "font" | "filters") => (open: boolean) => setMenu(open ? m : null);

  // A saved draft with a photo: the photo comes back from this device, if it was chosen here.
  const [wantsPhoto] = useState(() => design.photo);
  useEffect(() => {
    if (!wantsPhoto) return;
    let live = true;
    void loadPhoto(`song:${song.id}`).then((p) => {
      if (live && p) setPhoto((old) => old ?? p);
    });
    return () => {
      live = false;
    };
  }, [song.id, wantsPhoto]);

  const pages = useMemo(() => {
    const parts = sections.map((s) => ({ label: s.label, lines: s.lines.filter((l) => chosen.has(l.id)) })).filter((s) => s.lines.length > 0);
    const words = (s: (typeof parts)[number]) => s.lines.map((l) => l.text).join("\n");
    return design.split && parts.length > 1
      ? // A chorus that comes back with the same words would be the same picture again.
        parts.filter((s, i) => parts.findIndex((other) => words(other) === words(s)) === i).map((s) => ({ label: s.label, sections: [s.lines] }))
      : [{ label: "", sections: parts.map((s) => s.lines) }];
  }, [sections, chosen, design.split]);
  const current = Math.min(page, pages.length - 1);

  const spec: PictureSpec = useMemo(
    () => ({
      photo,
      focus: design.focus,
      blur: design.blur,
      light: design.light,
      shape: design.shape,
      to: design.to,
      from: design.from,
      message: design.message,
      title: song.title,
      language,
      font: design.font,
      size: design.size,
      color: design.color,
      pos: design.pos,
      backdrop: design.backdrop,
      backdropColor: design.backdropColor,
      marks: design.marks,
    }),
    [photo, design, song.title, language],
  );

  const dropFilm = () => {
    making.current?.abort();
    making.current = null;
    setProgress(null);
    setFilm(null);
  };
  /** A video being made, or finished, no longer matches once something it shows changes. */
  const patch = (p: Partial<SongPictureDesign>) => {
    dropFilm();
    setNote(null);
    setDesign((d) => ({ ...d, ...p }));
  };
  useEffect(() => () => making.current?.abort(), []);
  useEffect(() => {
    if (film) return () => URL.revokeObjectURL(film.url);
  }, [film]);

  // A still from the video, until there is one to play.
  useEffect(() => {
    if (kind !== "video" || film) return;
    let stale = false;
    let frame = 0;
    void pictureFontReady(spec, song.lines.map((l) => l.text)).then(() => {
      frame = requestAnimationFrame(() => {
        if (stale || !canvas.current) return;
        const still = prepareFilm(canvas.current, spec, song);
        still.draw(still.previewMs);
        shownRef.current = { draw: (at) => still.draw(still.previewMs, at), place: still.place };
        setWhere(still.movable ? still.place() : null);
      });
    });
    return () => {
      stale = true;
      cancelAnimationFrame(frame);
    };
  }, [kind, film, spec, song]);

  useEffect(() => {
    if (kind !== "picture") return;
    let stale = false;
    let timer = 0;
    let frame = 0;
    void pictureFontReady(spec, pages.flatMap((p) => p.sections.flat().map((l) => l.text))).then(() => {
      frame = requestAnimationFrame(() => {
        const el = canvas.current;
        if (stale || !el) return;
        setFiles(null);
        const shown = prepareLyricPicture(el, { ...spec, sections: pages[current].sections });
        shown.draw();
        shownRef.current = shown;
        setFits(shown.fits);
        setWhere(shown.movable ? shown.place() : null);
        timer = window.setTimeout(async () => {
          const made: File[] = [];
          let all = shown.fits;
          for (const [i, pg] of pages.entries()) {
            const out: HTMLCanvasElement = i === current ? el : document.createElement("canvas");
            if (out !== el) {
              const other = prepareLyricPicture(out, { ...spec, sections: pg.sections });
              other.draw();
              all = other.fits && all;
            }
            const blob = await new Promise<Blob | null>((done) => out.toBlob(done, "image/png"));
            if (stale) return;
            if (blob) made.push(new File([blob], pictureFileName(song.title, pages.length > 1 ? i + 1 : undefined), { type: "image/png" }));
          }
          setFits(all);
          setFiles(made);
        }, 250);
      });
    });
    return () => {
      stale = true;
      cancelAnimationFrame(frame);
      window.clearTimeout(timer);
    };
  }, [kind, spec, pages, current, song.title]);

  const toggle = (ids: string[], on: boolean) => {
    const next = new Set(chosen);
    for (const id of ids) {
      if (on) next.add(id);
      else next.delete(id);
    }
    // In the song's order.
    patch({ lines: song.lines.filter((l) => next.has(l.id)).map((l) => l.id) });
  };

  const pickPhoto = async (picked: File | undefined) => {
    if (!picked) return;
    try {
      const opened = await createImageBitmap(picked);
      setPhoto(opened);
      patch({ photo: true, focus: { x: 0.5, y: 0.5 } });
      void keepPhoto(`song:${song.id}`, opened);
    } catch {
      setNote({ tone: "error", text: "This photo could not be opened. Try a JPG or PNG." });
    }
  };
  const removePhoto = () => {
    setPhoto(null);
    patch({ photo: false });
    void dropPhoto(`song:${song.id}`);
  };

  /** Dragging around the words moves the part of the photo that is in view. */
  const pan = (dx: number, dy: number, shownWidth: number) => {
    if (!photo) return;
    const { w, h } = PICTURE_SHAPES[design.shape];
    const { sw, sh } = coverCrop(photo.width, photo.height, w, h, design.focus);
    const perPx = sw / shownWidth;
    const shift = (at: number, px: number, spare: number) => (spare < 1 ? at : Math.min(1, Math.max(0, at - (px * perPx) / spare)));
    patch({ focus: { x: shift(design.focus.x, dx, photo.width - sw), y: shift(design.focus.y, dy, photo.height - sh) } });
  };
  /** The words follow the finger; the design only changes when they are let go. */
  const moveWords = (at: Place) => {
    const s = shownRef.current;
    if (!s) return;
    s.draw(at);
    setWhere(s.place(at));
  };
  const dropWords = (at: Place) => {
    const s = shownRef.current;
    if (s) patch({ pos: s.place(at).center });
  };

  const makeFilm = async () => {
    const control = new AbortController();
    making.current = control;
    setNote(null);
    setProgress(0);
    try {
      const file = await makeLyricVideo(song, spec, { signal: control.signal, onProgress: (done) => !control.signal.aborted && setProgress(done) });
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

  /** Saves the whole look with the song (the photo stays on this device). */
  const saveDraft = async () => {
    if (new Blob([designKey]).size > DESIGN_MAX) return setNote({ tone: "error", text: "The design is too large to save." });
    setSaving(true);
    setNote(null);
    const key = designKey;
    try {
      await saveSongPicture(song.id, design as unknown as Record<string, unknown>);
      setSavedKey(key);
      setNote({ tone: "info", text: "Draft saved. Open Dedicate on this song again to carry on: everything you set here comes back." });
    } catch (err) {
      setNote({ tone: "error", text: errorMessage(err) });
    } finally {
      setSaving(false);
    }
  };
  const archive = async (on: boolean) => {
    setArchiving("busy");
    setNote(null);
    try {
      await archiveSong(song.id, on);
      setArchived(on);
      setNote(
        on
          ? {
              tone: "info",
              text: (
                <>
                  Song archived. You&apos;ll find it in{" "}
                  <Link href="/app/history" className="font-semibold text-accent hover:underline">
                    History
                  </Link>
                  , where you can bring it back.
                </>
              ),
            }
          : { tone: "info", text: "Song back in your library." },
      );
    } catch (err) {
      setNote({ tone: "error", text: errorMessage(err) });
    } finally {
      setArchiving(null);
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

  // The lines to style: those on the picture, or every sung line in the video.
  const styleLines = useMemo(
    () => (filming ? song.lines.filter((l) => l.text.trim() && l.endMs > l.startMs) : song.lines.filter((l) => chosen.has(l.id) && l.text.trim())).map((l) => ({ key: l.id, text: l.text.trim() })),
    [filming, song.lines, chosen],
  );
  const setMarks = (marks: TextMark<string>[]) => patch({ marks });

  const { w, h } = PICTURE_SHAPES[design.shape];
  const fontId = design.font;
  const isSaved = savedKey === designKey;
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
              setFiles(null);
              patch({ kind: v });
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
          <PreviewCanvas
            canvasRef={canvas}
            w={w}
            h={h}
            hidden={filming && film !== null}
            label={filming ? "Preview of your video" : "Preview of your lyric picture"}
            className="max-h-[55dvh]"
            box={where?.box ?? null}
            center={where?.center}
            movable={!!photo}
            onMove={moveWords}
            onDrop={dropWords}
            onPan={photo ? pan : undefined}
          />
          {photo && !(filming && film) && <p className="mt-2 text-center text-[13px] text-muted">Drag the lyrics to move them. Drag the photo around them to move the photo.</p>}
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

          <div className="relative mt-3 flex flex-wrap items-center gap-2">
            <MenuButton label="Font" icon={<Type className="size-4" aria-hidden />} summary={SHAYARI_FONTS[fontId].label} open={menu === "font"} onOpenChange={openMenu("font")}>
              <FontPanel fonts={songFonts(language)} font={fontId} onFont={(font) => patch({ font })} size={design.size} onSize={(size) => patch({ size })} color={design.color} onColor={(color) => patch({ color })} />
            </MenuButton>
            <MenuButton label="Filters" icon={<SlidersHorizontal className="size-4" aria-hidden />} summary={photo && design.backdrop === "opaque" ? "Opaque" : undefined} open={menu === "filters"} onOpenChange={openMenu("filters")}>
              <FilterPanel
                blur={photo ? design.blur : undefined}
                onBlur={(blur) => patch({ blur })}
                light={design.light}
                onLight={(light) => patch({ light })}
                backdrop={photo ? design.backdrop : undefined}
                onBackdrop={(backdrop) => patch({ backdrop })}
                backdropColor={design.backdropColor}
                onBackdropColor={(backdropColor) => patch({ backdropColor })}
              />
            </MenuButton>
            <button
              type="button"
              aria-expanded={styling}
              onClick={() => setStyling((o) => !o)}
              className={cx("inline-flex h-10 items-center gap-1.5 rounded-full px-4 text-sm font-semibold transition-colors duration-150 active:scale-[0.98]", styling ? "bg-accent/10 text-accent" : "bg-fg/[0.06] text-fg hover:bg-fg/[0.1]")}
            >
              <Highlighter className="size-4" aria-hidden /> Style words
            </button>
            {photo && design.pos && (
              <Button variant="ghost" size="sm" onClick={() => patch({ pos: null })}>
                <Crosshair className="size-4" aria-hidden /> Centre
              </Button>
            )}
          </div>
          {styling && (
            <div className="mt-2">
              {styleLines.length ? (
                <WordStyler lines={styleLines} marks={design.marks} onChange={setMarks} family={SHAYARI_FONTS[fontId].family ?? undefined} rtl={language === "urdu"} />
              ) : (
                <p className="rounded-[14px] bg-card px-4 py-3 text-sm text-muted">Choose some lines first.</p>
              )}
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
                !filming &&
                canCopy && (
                  <Button variant="secondary" className="flex-1" disabled={!ready} onClick={() => void copy()}>
                    <Copy className="size-4" aria-hidden /> Copy picture
                  </Button>
                )
              )}
            </div>
          )}
          <div className="mt-2 flex flex-wrap gap-2">
            <Button variant="secondary" className="flex-1" disabled={saving || isSaved} onClick={() => void saveDraft()}>
              {saving ? <Loader2 className="size-4 animate-spin" aria-hidden /> : isSaved ? <Check className="size-4" aria-hidden /> : <FileClock className="size-4" aria-hidden />}
              {saving ? "Saving…" : isSaved ? "Draft saved" : "Save draft"}
            </Button>
            {archived ? (
              <Button variant="ghost" className="flex-1" disabled={archiving === "busy"} onClick={() => void archive(false)}>
                <ArchiveRestore className="size-4" aria-hidden /> {archiving === "busy" ? "Restoring…" : "Unarchive song"}
              </Button>
            ) : (
              <Button variant="ghost" className="flex-1" disabled={archiving !== null} aria-expanded={archiving === "confirm"} onClick={() => setArchiving("confirm")}>
                <Archive className="size-4" aria-hidden /> Archive song
              </Button>
            )}
          </div>
          {archiving === "confirm" && (
            <div role="alertdialog" aria-label="Archive this song?" className="mt-2 flex flex-wrap items-center gap-2 rounded-[14px] bg-card px-4 py-3">
              <span className="flex-1 text-sm">Archive this song? It leaves your library and waits in History.</span>
              <Button variant="danger" size="sm" onClick={() => void archive(true)}>
                Archive
              </Button>
              <Button variant="ghost" size="sm" onClick={() => setArchiving(null)}>
                Keep it
              </Button>
            </div>
          )}
          {!filming && (empty || !fits) && (
            <Notice tone="warn" className="mt-3">
              {empty ? "Choose at least one line." : "That's too much for this picture. Choose fewer lines, a taller shape or one picture per paragraph."}
            </Notice>
          )}
          {design.photo && !photo && (
            <Notice tone="info" className="mt-3">
              Your photo stays on the device it was chosen on.{" "}
              <button type="button" className="font-semibold text-accent hover:underline" onClick={() => fileInput.current?.click()}>
                Choose it again
              </button>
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
                <input className={INPUT} value={design.to} maxLength={40} onChange={(e) => patch({ to: e.target.value })} placeholder="For (name)" aria-label="For" />
                <input className={INPUT} value={design.from} maxLength={40} onChange={(e) => patch({ from: e.target.value })} placeholder="From (name)" aria-label="From" />
              </div>
              <textarea className={`${INPUT} resize-none`} rows={2} value={design.message} maxLength={120} onChange={(e) => patch({ message: e.target.value })} placeholder="Short message (optional)" aria-label="Short message" />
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
              {(photo || design.photo) && (
                <Button variant="ghost" onClick={removePhoto}>
                  <X className="size-4" aria-hidden /> Remove
                </Button>
              )}
            </div>
          </Field>

          <Field label="Shape">
            <Segmented label="Shape" value={design.shape} onChange={(shape) => patch({ shape })} options={(Object.keys(PICTURE_SHAPES) as PictureShape[]).map((value) => ({ value, label: PICTURE_SHAPES[value].label }))} />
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
                    value={design.split}
                    onChange={(split) => {
                      patch({ split });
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
