"use client";

import { useState } from "react";
import type { Song } from "@songmate/shared";
import { SongCover } from "@/components/brand";
import { cx } from "@/components/ui";

/** Square artwork: a found song's picture, or the colour tile when there is none or it doesn't load. */
export function SongArt({ song, size = "md", className }: { song: Song; size?: "sm" | "md" | "lg" | "fill"; className?: string }) {
  const src = song.catalog?.thumbnailUrl;
  const [failed, setFailed] = useState<string | null>(null);
  if (!src || failed === src) return <SongCover song={song} size={size} className={className} />;
  const dims = { sm: "size-12 rounded-lg", md: "size-14 rounded-[10px]", lg: "size-40 rounded-[24px] sm:size-52", fill: "aspect-square w-full rounded-[14px]" }[size];
  return (
    <span className={cx("block shrink-0 overflow-hidden bg-card", dims, className)} aria-hidden>
      {/* YouTube's 4:3 thumbnails have black bars above and below the 16:9 picture: zoom past them. */}
      {/* A remote thumbnail that is already small; next/image would need its host in the shared config. */}
      {/* eslint-disable-next-line @next/next/no-img-element */}
      <img src={src} alt="" loading="lazy" className={cx("size-full object-cover", /\/(hq|sd)?default\.jpg/.test(src) && "scale-[1.35]")} onError={() => setFailed(src)} />
    </span>
  );
}
