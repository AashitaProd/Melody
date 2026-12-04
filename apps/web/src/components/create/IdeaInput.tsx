"use client";

import { useEffect, useRef, useState } from "react";
import { Check, Loader2, Mic, X } from "lucide-react";
import { LIMITS } from "@/lib/lyrics";
import { InlineError } from "@/components/ApiState";
import { useDictation, type SpeechScript } from "./useDictation";

const clock = (ms: number) => `${Math.floor(ms / 60_000)}:${String(Math.floor(ms / 1000) % 60).padStart(2, "0")}`;

const ROUND = "grid size-11 shrink-0 place-items-center rounded-full transition-colors duration-150 active:scale-[0.98]";

/** The idea box: type it, or tap the mic and say it in any language. */
export function IdeaInput({
  value,
  onChange,
  onDictating,
  max = LIMITS.thoughtsMax,
  placeholder = "e.g. We met on a rainy evening in Mumbai and I can't stop thinking about it…",
  script,
}: {
  value: string;
  onChange: (v: string) => void;
  onDictating: (on: boolean) => void;
  /** Most characters the box takes. */
  max?: number;
  placeholder?: string;
  /** How spoken Hindi / Urdu is written. Default: Hindi in Devanagari; "urdu" for Urdu script. */
  script?: SpeechScript;
}) {
  const box = useRef<HTMLTextAreaElement>(null);
  const latest = useRef(value);
  useEffect(() => {
    latest.current = value;
  }, [value]);
  const [full, setFull] = useState(false);

  const { status, error, elapsedMs, levels, start, finish, cancel, retry } = useDictation(
    (text) => {
      const before = latest.current.trimEnd();
      const next = before ? `${before} ${text}` : text;
      setFull(next.length > max);
      onChange(next.slice(0, max));
      const el = box.current;
      requestAnimationFrame(() => {
        if (!el) return;
        el.focus({ preventScroll: true });
        el.setSelectionRange(el.value.length, el.value.length);
        el.scrollTop = el.scrollHeight;
      });
    },
    { script },
  );

  const busy = status !== "idle";
  useEffect(() => {
    onDictating(busy);
    return () => onDictating(false);
  }, [busy, onDictating]);

  return (
    <div>
      <div className="rounded-[18px] bg-card">
        <textarea
          ref={box}
          value={value}
          onChange={(e) => {
            setFull(false);
            onChange(e.target.value.slice(0, max));
          }}
          rows={6}
          aria-label="Your idea"
          placeholder={placeholder}
          className="block w-full resize-y rounded-[18px] bg-transparent p-5 pb-2 text-lg leading-relaxed placeholder:text-faint"
        />
        <div className="flex min-h-15 items-center justify-end gap-3 px-3 pb-3">
          {status === "idle" && (
            <button type="button" onClick={() => void start()} aria-label="Speak your idea" title="Speak your idea, in any language" className={`${ROUND} bg-fg/[0.06] text-fg hover:bg-fg/[0.1]`}>
              <Mic className="size-5" />
            </button>
          )}
          {status === "starting" && (
            <p role="status" className="flex-1 pl-2 text-[15px] text-muted">
              Opening your mic…
            </p>
          )}
          {status === "recording" && (
            <>
              <span role="status" className="sr-only">
                Listening. Speak now.
              </span>
              <span aria-hidden className="flex h-8 min-w-0 flex-1 items-center justify-end gap-[3px] overflow-hidden pl-2">
                {levels.map((l, i) => (
                  <span key={i} className="w-[3px] shrink-0 rounded-full bg-accent" style={{ height: `${Math.max(10, l * 100)}%` }} />
                ))}
              </span>
              <span className="text-sm text-muted tabular-nums">{clock(elapsedMs)}</span>
            </>
          )}
          {status === "writing" && (
            <p role="status" className="flex flex-1 items-center gap-2 pl-2 text-[15px] text-muted">
              <Loader2 className="size-4 animate-spin" /> Writing down what you said…
            </p>
          )}
          {busy && (
            <button type="button" onClick={cancel} aria-label="Cancel" title="Cancel" className={`${ROUND} bg-fg/[0.06] text-fg hover:bg-fg/[0.1]`}>
              <X className="size-5" />
            </button>
          )}
          {status === "recording" && (
            <button type="button" onClick={() => void finish()} aria-label="Done speaking" title="Done" className={`${ROUND} bg-accent text-accent-ink hover:bg-accent/90`}>
              <Check className="size-5" />
            </button>
          )}
        </div>
      </div>
      {error != null && <InlineError className="mt-2" error={error} onRetry={retry} />}
      {full && <p className="mt-1.5 text-[13px] text-muted">That was longer than the box holds, so the end was left out.</p>}
    </div>
  );
}
