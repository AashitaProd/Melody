"use client";

import { useCallback, useEffect, useRef } from "react";

/** Formats the API stores, best first. Chrome, Edge and Firefox record webm or ogg; Safari records mp4. */
const TYPES = ["audio/webm;codecs=opus", "audio/mp4", "audio/ogg;codecs=opus", "audio/webm"];

function newRecorder(stream: MediaStream): MediaRecorder | null {
  if (typeof MediaRecorder === "undefined") return null;
  try {
    const mimeType = TYPES.find((t) => MediaRecorder.isTypeSupported(t));
    return new MediaRecorder(stream, { ...(mimeType ? { mimeType } : {}), audioBitsPerSecond: 128_000 });
  } catch {
    return null;
  }
}

/** Records a mic stream into memory. Nothing leaves the page from here. */
export function useVoiceRecorder() {
  const current = useRef<{ rec: MediaRecorder; done: Promise<Blob | null> } | null>(null);

  const discard = useCallback(() => {
    const r = current.current;
    current.current = null;
    if (r && r.rec.state !== "inactive") r.rec.stop();
  }, []);

  /** False when this browser can't record. */
  const start = useCallback(
    (stream: MediaStream | null): boolean => {
      discard();
      const rec = stream && newRecorder(stream);
      if (!rec) return false;
      const chunks: Blob[] = [];
      const done = new Promise<Blob | null>((resolve) => {
        rec.ondataavailable = (e) => {
          if (e.data.size) chunks.push(e.data);
        };
        // Also fires by itself when the mic is unplugged.
        rec.onstop = () => resolve(chunks.length ? new Blob(chunks, { type: rec.mimeType || chunks[0].type || "audio/webm" }) : null);
        rec.onerror = () => resolve(null);
      });
      try {
        rec.start();
      } catch {
        return false;
      }
      current.current = { rec, done };
      return true;
    },
    [discard],
  );

  /** Ends the recording. Call before stopping the mic. */
  const stop = useCallback(async (): Promise<Blob | null> => {
    const r = current.current;
    current.current = null;
    if (!r) return null;
    if (r.rec.state !== "inactive") r.rec.stop();
    return Promise.race([r.done, new Promise<null>((resolve) => setTimeout(() => resolve(null), 2000))]);
  }, []);

  useEffect(() => discard, [discard]);

  return { start, stop, discard };
}
