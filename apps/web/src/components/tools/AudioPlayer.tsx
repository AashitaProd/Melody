"use client";

import { useRef } from "react";
import { useStopSound } from "@/lib/useStopSound";

/** A sound player. Starting one stops the others on the page. */
export function AudioPlayer({ src, label }: { src: string; label: string }) {
  const audio = useRef<HTMLAudioElement>(null);
  useStopSound(audio);
  return (
    <audio
      ref={audio}
      controls
      preload="metadata"
      src={src}
      aria-label={label}
      className="h-11 w-full"
      onPlay={(e) => {
        for (const other of document.querySelectorAll("audio")) if (other !== e.currentTarget) other.pause();
      }}
    />
  );
}
