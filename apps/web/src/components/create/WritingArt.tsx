import { Feather } from "lucide-react";

/*
 * While the AI writes: the user's own idea in a pill, and lyric lines appearing under it, one after another.
 * Same `line-in` keyframe as the landing page's create tile. Decorative, so aria-hidden and `.motion-always`.
 */
export function WritingArt({ idea }: { idea: string }) {
  return (
    <div className="motion-always flex w-full max-w-sm flex-col gap-3" aria-hidden>
      <p className="flex max-w-full items-center gap-2 self-start rounded-full bg-card px-4 py-2 text-[15px] font-medium">
        <Feather className="size-4 shrink-0 text-accent" />
        <span className="truncate">{idea}</span>
      </p>
      {[82, 64, 74, 56].map((w, i) => (
        <span
          key={w}
          className="h-2.5 rounded-full opacity-0 [animation:line-in_6s_ease-out_infinite]"
          style={{ width: `${w}%`, background: i % 2 ? "var(--sm-accent2)" : "var(--sm-accent)", animationDelay: `${0.6 + i * 0.6}s` }}
        />
      ))}
    </div>
  );
}
