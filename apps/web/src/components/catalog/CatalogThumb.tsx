"use client";

import { useState } from "react";
import { Music } from "lucide-react";
import { cx } from "@/components/ui";

/**
 * A catalog song's YouTube picture, or a music note while there is none. The pictures are 4:3 with
 * black bars above and below: the 16:9 crop drops them, the square one zooms past them.
 */
export function CatalogThumb({ url, wide, className }: { url?: string; wide?: boolean; className?: string }) {
  const [failed, setFailed] = useState<string>();
  return (
    <span className={cx("relative grid shrink-0 place-items-center overflow-hidden bg-fg/[0.06] text-faint", wide ? "aspect-video w-full rounded-[24px]" : "size-14 rounded-[14px]", className)} aria-hidden>
      {url && url !== failed ? (
        // eslint-disable-next-line @next/next/no-img-element -- small remote pictures, already sized by YouTube
        <img src={url} alt="" loading={wide ? "eager" : "lazy"} referrerPolicy="no-referrer" onError={() => setFailed(url)} className={cx("absolute inset-0 size-full object-cover", !wide && "scale-[1.36]")} />
      ) : (
        <Music className={wide ? "size-9" : "size-5"} strokeWidth={1.75} />
      )}
    </span>
  );
}
