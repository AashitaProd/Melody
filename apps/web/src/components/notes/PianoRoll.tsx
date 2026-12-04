"use client";

import { useEffect, useLayoutEffect, useMemo, useRef, useState, type PointerEvent as ReactPointerEvent, type RefObject } from "react";
import { midiToName } from "@songmate/shared";
import { c, tint } from "@/lib/theme";
import { MIN_MS, limitMove, type EditAction, type EditNote } from "./edit";

export const KEYS_W = 52;
const RULER_H = 28;
const ROW = 16;
/** The grip for changing a note's length. */
const GRIP = 8;
const FINGER_GRIP = 20;
const BLACK = new Set([1, 3, 6, 8, 10]);
const isBlack = (m: number) => BLACK.has(m % 12);

export type Mode = "select" | "draw" | "erase";

type Drag =
  | { kind: "move"; x: number; y: number; grabbed: EditNote; dMs: number; dMidi: number; heard: number }
  | { kind: "resize"; x: number; grabbed: EditNote; dMs: number }
  | { kind: "box"; x0: number; y0: number; x1: number; y1: number; add: boolean }
  | { kind: "draw"; midi: number; startMs: number; durMs: number; x: number }
  | { kind: "erase"; ids: Set<number> };

/** A grid of time and pitch with the notes as bars. Only what is in view is drawn. */
export function PianoRoll({
  notes,
  selected,
  bpm,
  division,
  snap,
  mode,
  pxPerSec,
  lengthMs,
  scroller,
  playhead,
  dispatch,
  onHear,
  onSeek,
}: {
  notes: readonly EditNote[];
  selected: ReadonlySet<number>;
  bpm: number;
  /** Grid steps per beat. */
  division: number;
  snap: boolean;
  mode: Mode;
  pxPerSec: number;
  lengthMs: number;
  scroller: RefObject<HTMLDivElement | null>;
  playhead: RefObject<HTMLDivElement | null>;
  dispatch: (a: EditAction) => void;
  onHear: (midi: number, velocity?: number) => void;
  onSeek: (ms: number) => void;
}) {
  const grid = useRef<SVGSVGElement>(null);
  const [drag, setDrag] = useState<Drag | null>(null);
  const [view, setView] = useState({ left: 0, width: 1200 });

  const { low, high } = useMemo(() => {
    let lo = 36;
    let hi = 96;
    for (const n of notes) {
      lo = Math.min(lo, n.midi);
      hi = Math.max(hi, n.midi);
    }
    return { low: Math.max(0, Math.floor((lo - 3) / 12) * 12), high: Math.min(127, Math.ceil((hi + 4) / 12) * 12) };
  }, [notes]);
  const rows = high - low + 1;
  const width = Math.ceil((lengthMs / 1000) * pxPerSec);
  const height = rows * ROW;
  const step = 60_000 / bpm / division;

  const x = (ms: number) => (ms / 1000) * pxPerSec;
  const y = (midi: number) => (high - midi) * ROW;
  const toMs = (px: number) => (px / pxPerSec) * 1000;
  const snapped = (ms: number) => (snap ? Math.round(ms / step) * step : ms);

  // What is in view, in steps of 200 px so scrolling doesn't redraw on every pixel.
  useEffect(() => {
    const el = scroller.current;
    if (!el) return;
    const read = () => {
      const left = Math.floor(el.scrollLeft / 200) * 200;
      const w = Math.ceil(el.clientWidth / 200) * 200 + 200;
      setView((v) => (v.left === left && v.width === w ? v : { left, width: w }));
    };
    read();
    el.addEventListener("scroll", read, { passive: true });
    const size = new ResizeObserver(read);
    size.observe(el);
    return () => {
      el.removeEventListener("scroll", read);
      size.disconnect();
    };
  }, [scroller]);

  // A finger on a note drags it and must not scroll the grid. Browsers ignore touch-action on the shapes inside an svg.
  useEffect(() => {
    const el = grid.current;
    if (!el) return;
    const start = (e: TouchEvent) => {
      if ((e.target as SVGElement).dataset.note && e.cancelable) e.preventDefault();
    };
    el.addEventListener("touchstart", start, { passive: false });
    return () => el.removeEventListener("touchstart", start);
  }, []);

  // Opens on the notes: a file's first notes may be far from the top of the keyboard.
  const centred = useRef(false);
  useLayoutEffect(() => {
    const el = scroller.current;
    if (!el || centred.current) return;
    centred.current = true;
    const pitches = notes.map((n) => n.midi).sort((a, b) => a - b);
    const middle = pitches.length ? pitches[pitches.length >> 1] : 66;
    el.scrollTo({ top: (high - middle) * ROW - el.clientHeight / 2 + RULER_H });
  }, [notes, high, scroller]);

  const from = toMs(view.left - 200);
  const to = toMs(view.left + view.width + 200);
  const chosen = useMemo(() => notes.filter((n) => selected.has(n.id)), [notes, selected]);

  /** A note as it looks during a drag. */
  const shown = (n: EditNote): EditNote => {
    if (!drag || !selected.has(n.id)) return n;
    if (drag.kind === "move") return { ...n, startMs: n.startMs + drag.dMs, midi: n.midi + drag.dMidi };
    if (drag.kind === "resize") return { ...n, durMs: Math.max(MIN_MS, n.durMs + drag.dMs) };
    return n;
  };

  const visible = notes.map(shown).filter((n) => n.startMs < to && n.startMs + n.durMs > from);

  const point = (e: ReactPointerEvent) => {
    const r = grid.current!.getBoundingClientRect();
    return { px: e.clientX - r.left, py: e.clientY - r.top };
  };
  const midiAt = (py: number) => Math.max(low, Math.min(high, high - Math.floor(py / ROW)));
  const noteAt = (e: ReactPointerEvent) => {
    const id = Number((document.elementFromPoint(e.clientX, e.clientY) as SVGElement | null)?.dataset?.note);
    return id ? notes.find((n) => n.id === id) : undefined;
  };

  const down = (e: ReactPointerEvent<SVGSVGElement>) => {
    if (e.button !== 0) return;
    const { px, py } = point(e);
    const note = noteAt(e);
    if (mode === "erase") {
      e.currentTarget.setPointerCapture(e.pointerId);
      setDrag({ kind: "erase", ids: new Set(note ? [note.id] : []) });
      return;
    }
    if (note) {
      e.currentTarget.setPointerCapture(e.pointerId);
      const several = e.shiftKey || e.metaKey || e.ctrlKey;
      if (several) {
        dispatch({ type: "select", ids: [note.id], mode: "toggle" });
        return;
      }
      if (!selected.has(note.id)) dispatch({ type: "select", ids: [note.id] });
      const w = x(note.durMs);
      const onGrip = px > x(note.startMs + note.durMs) - Math.min(e.pointerType === "mouse" ? GRIP : FINGER_GRIP, w / 3);
      if (onGrip) setDrag({ kind: "resize", x: px, grabbed: note, dMs: 0 });
      else {
        onHear(note.midi, note.velocity);
        setDrag({ kind: "move", x: px, y: py, grabbed: note, dMs: 0, dMidi: 0, heard: note.midi });
      }
      return;
    }
    if (mode === "draw") {
      const midi = midiAt(py);
      // The step that was pointed at, not the nearest line.
      const startMs = snap ? Math.floor(toMs(px) / step) * step : toMs(px);
      onHear(midi);
      if (e.pointerType === "mouse") e.currentTarget.setPointerCapture(e.pointerId);
      setDrag({ kind: "draw", midi, startMs: Math.max(0, startMs), durMs: Math.max(MIN_MS, step), x: px });
      return;
    }
    // A finger on the empty grid scrolls it; a tap clears the selection.
    if (e.pointerType === "touch") {
      dispatch({ type: "select", ids: [] });
      return;
    }
    e.currentTarget.setPointerCapture(e.pointerId);
    if (!e.shiftKey) dispatch({ type: "select", ids: [] });
    setDrag({ kind: "box", x0: px, y0: py, x1: px, y1: py, add: e.shiftKey });
  };

  const move = (e: ReactPointerEvent<SVGSVGElement>) => {
    if (!drag) return;
    const { px, py } = point(e);
    if (drag.kind === "move") {
      const wanted = snapped(drag.grabbed.startMs + toMs(px - drag.x)) - drag.grabbed.startMs;
      // A small wobble doesn't pull an off-grid note onto the grid.
      const d = limitMove(chosen, Math.abs(px - drag.x) < 4 ? 0 : wanted, Math.round((drag.y - py) / ROW));
      const heard = drag.grabbed.midi + d.dMidi;
      if (heard !== drag.heard) onHear(heard, drag.grabbed.velocity);
      setDrag({ ...drag, ...d, heard });
    } else if (drag.kind === "resize") {
      const end = drag.grabbed.startMs + drag.grabbed.durMs;
      const dMs = Math.abs(px - drag.x) < 4 ? 0 : snapped(end + toMs(px - drag.x)) - end;
      setDrag({ ...drag, dMs: Math.max(dMs, MIN_MS - drag.grabbed.durMs) });
    } else if (drag.kind === "draw") {
      if (e.pointerType !== "mouse") return;
      const end = snap ? Math.ceil(toMs(px) / step) * step : toMs(px);
      setDrag({ ...drag, durMs: Math.max(snap ? step : MIN_MS, end - drag.startMs) });
    } else if (drag.kind === "box") setDrag({ ...drag, x1: px, y1: py });
    else {
      const n = noteAt(e);
      if (n && !drag.ids.has(n.id)) setDrag({ ...drag, ids: new Set(drag.ids).add(n.id) });
    }
  };

  const up = () => {
    if (!drag) return;
    setDrag(null);
    if (drag.kind === "move") dispatch({ type: "move", dMs: drag.dMs, dMidi: drag.dMidi });
    else if (drag.kind === "resize") dispatch({ type: "resize", dMs: drag.dMs });
    else if (drag.kind === "draw") dispatch({ type: "add", note: { midi: drag.midi, startMs: drag.startMs, durMs: drag.durMs, velocity: 90 } });
    else if (drag.kind === "erase") dispatch({ type: "remove", ids: drag.ids });
    else {
      const a = toMs(Math.min(drag.x0, drag.x1));
      const b = toMs(Math.max(drag.x0, drag.x1));
      const top = midiAt(Math.min(drag.y0, drag.y1));
      const bottom = midiAt(Math.max(drag.y0, drag.y1));
      const ids = notes.filter((n) => n.startMs < b && n.startMs + n.durMs > a && n.midi >= bottom && n.midi <= top).map((n) => n.id);
      if (Math.abs(drag.x1 - drag.x0) > 3 || Math.abs(drag.y1 - drag.y0) > 3) dispatch({ type: "select", ids, mode: drag.add ? "add" : "only" });
    }
  };

  // Grid lines: beats, and the smaller steps while they are far enough apart to see.
  const lines: { ms: number; kind: "bar" | "beat" | "step" }[] = [];
  const lineStep = x(step) >= 7 ? step : 60_000 / bpm;
  const perBeat = lineStep === step ? division : 1;
  for (let i = Math.max(0, Math.floor(from / lineStep)); i * lineStep <= Math.min(to, lengthMs); i++) {
    lines.push({ ms: i * lineStep, kind: i % (perBeat * 4) === 0 ? "bar" : i % perBeat === 0 ? "beat" : "step" });
  }
  const bars = lines.filter((l) => l.kind === "bar");
  const everyBar = Math.max(1, Math.ceil(40 / x((60_000 / bpm) * 4)));

  return (
    <div ref={scroller} className="relative h-[min(62vh,620px)] overflow-auto overscroll-contain rounded-[18px] border border-line bg-bg">
      <div className="relative" style={{ width: KEYS_W + width, height: RULER_H + height }}>
        <div className="sticky top-0 z-20 flex border-b border-line bg-bg" style={{ height: RULER_H, width: KEYS_W + width }}>
          <div className="sticky left-0 z-10 shrink-0 border-r border-line bg-bg" style={{ width: KEYS_W }} />
          <svg
            width={width}
            height={RULER_H - 1}
            className="block cursor-pointer touch-manipulation"
            onClick={(e) => onSeek(Math.max(0, toMs(e.clientX - e.currentTarget.getBoundingClientRect().left)))}
            aria-hidden
          >
            {bars.map((b) => {
              const n = Math.round(b.ms / ((60_000 / bpm) * 4));
              return (
                <g key={n}>
                  <line x1={x(b.ms) + 0.5} x2={x(b.ms) + 0.5} y1={n % everyBar === 0 ? 8 : 18} y2={RULER_H} style={{ stroke: "var(--sm-borderStrong)" }} />
                  {n % everyBar === 0 && (
                    <text x={x(b.ms) + 5} y={18} fontSize={11} style={{ fill: c.muted }}>
                      {n + 1}
                    </text>
                  )}
                </g>
              );
            })}
          </svg>
        </div>

        <div className="flex">
          <div className="sticky left-0 z-10 shrink-0 border-r border-line bg-bg" style={{ width: KEYS_W, height }}>
            <svg width={KEYS_W - 1} height={height} className="block cursor-pointer select-none" aria-hidden>
              {Array.from({ length: rows }, (_, i) => high - i).map((m) => (
                <g key={m} onPointerDown={() => onHear(m)}>
                  <rect x={0} y={y(m)} width={KEYS_W} height={ROW} style={{ fill: isBlack(m) ? "var(--sm-key-black)" : "var(--sm-key-white)", stroke: "var(--sm-border)" }} strokeWidth={0.5} />
                  {m % 12 === 0 && (
                    <text x={KEYS_W - 8} y={y(m) + 12} fontSize={11} textAnchor="end" fill="#1d1d1f">
                      {midiToName(m)}
                    </text>
                  )}
                </g>
              ))}
            </svg>
          </div>

          <svg
            ref={grid}
            width={width}
            height={height}
            className="block select-none"
            style={{ cursor: mode === "draw" ? "crosshair" : mode === "erase" ? "not-allowed" : "default", touchAction: mode === "erase" ? "none" : "pan-x pan-y" }}
            onPointerDown={down}
            onPointerMove={move}
            onPointerUp={up}
            onPointerCancel={() => setDrag(null)}
            onDoubleClick={(e) => {
              if (mode !== "select" || (e.target as SVGElement).dataset.note) return;
              const r = e.currentTarget.getBoundingClientRect();
              const ms = toMs(e.clientX - r.left);
              const midi = midiAt(e.clientY - r.top);
              onHear(midi);
              dispatch({ type: "add", note: { midi, startMs: snap ? Math.floor(ms / step) * step : ms, durMs: step, velocity: 90 } });
            }}
          >
            {Array.from({ length: rows }, (_, i) => high - i)
              .filter(isBlack)
              .map((m) => (
                <rect key={m} x={view.left - 200} y={y(m)} width={view.width + 400} height={ROW} style={{ fill: tint(c.text, 4) }} />
              ))}
            {lines.map((l) => (
              <line key={l.ms} x1={x(l.ms) + 0.5} x2={x(l.ms) + 0.5} y1={0} y2={height} style={{ stroke: l.kind === "bar" ? "var(--sm-borderStrong)" : "var(--sm-border)", strokeOpacity: l.kind === "step" ? 0.55 : 1 }} />
            ))}
            {visible.map((n) => {
              const on = selected.has(n.id);
              const gone = drag?.kind === "erase" && drag.ids.has(n.id);
              const w = Math.max(3, x(n.durMs) - 1);
              return (
                <rect
                  key={n.id}
                  data-note={n.id}
                  x={x(n.startMs)}
                  y={y(n.midi) + 1}
                  width={w}
                  height={ROW - 2}
                  rx={3}
                  style={{
                    fill: on ? c.accent : c.accent2,
                    fillOpacity: gone ? 0.15 : 0.45 + 0.55 * (n.velocity / 127),
                    stroke: on ? c.text : "none",
                    strokeWidth: 1,
                    cursor: mode === "erase" ? "not-allowed" : "grab",
                  }}
                />
              );
            })}
            {mode !== "erase" &&
              visible
                .filter((n) => x(n.durMs) >= 14)
                .map((n) => <rect key={n.id} data-note={n.id} x={x(n.startMs + n.durMs) - GRIP} y={y(n.midi) + 1} width={GRIP} height={ROW - 2} fill="transparent" style={{ cursor: "ew-resize" }} />)}
            {drag?.kind === "draw" && <rect x={x(drag.startMs)} y={y(drag.midi) + 1} width={Math.max(3, x(drag.durMs) - 1)} height={ROW - 2} rx={3} style={{ fill: c.accent }} pointerEvents="none" />}
            {drag?.kind === "box" && (
              <rect
                x={Math.min(drag.x0, drag.x1)}
                y={Math.min(drag.y0, drag.y1)}
                width={Math.abs(drag.x1 - drag.x0)}
                height={Math.abs(drag.y1 - drag.y0)}
                style={{ fill: tint(c.accent, 12), stroke: c.accent }}
                pointerEvents="none"
              />
            )}
          </svg>
        </div>

        <div ref={playhead} className="pointer-events-none absolute top-0 z-[5] w-0.5 bg-accent" style={{ left: KEYS_W, height: RULER_H + height }} aria-hidden />
      </div>
    </div>
  );
}
