import type { ReactNode } from "react";
import { cx } from "@/components/ui";

/**
 * An empty, waiting or "not here" state in the landing look: a looping music animation, a bold line and
 * the actions. The animation keeps moving under reduced motion (the owner's choice) and is hidden from
 * screen readers. `line` is for the one short sentence a state really needs.
 */
export function EmptyCard({
  art,
  title,
  line,
  action,
  role,
  className,
}: {
  art: ReactNode;
  title: ReactNode;
  line?: ReactNode;
  action?: ReactNode;
  role?: "status" | "alert";
  className?: string;
}) {
  return (
    <div role={role} className={cx("overflow-hidden rounded-[24px] bg-card p-5 sm:p-6", className)}>
      <div className="motion-always flex min-h-24 items-center sm:min-h-28" aria-hidden>
        <div className="w-full">{art}</div>
      </div>
      <h3 className="mt-4 text-xl leading-tight font-bold tracking-[-0.02em] break-words">{title}</h3>
      {line && <p className="mt-1 text-[15px] text-muted">{line}</p>}
      {action && <div className="mt-5 flex flex-wrap gap-2.5">{action}</div>}
    </div>
  );
}
