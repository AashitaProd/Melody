import type { ReactNode } from "react";
import Link from "next/link";
import { ChevronRight, type LucideIcon } from "lucide-react";
import { Card, cx } from "@/components/ui";

/** A titled list: one grey card, thin dividers between the rows. */
export function Group({ title, note, children, className }: { title?: string; note?: ReactNode; children: ReactNode; className?: string }) {
  return (
    <section className={className}>
      {title && <h2 className="mb-3 text-xl font-bold tracking-[-0.02em]">{title}</h2>}
      <Card className="divide-y divide-line overflow-hidden">{children}</Card>
      {note && <p className="mt-2.5 px-4 text-[13px] text-muted">{note}</p>}
    </section>
  );
}

type RowProps = {
  icon?: LucideIcon;
  title: string;
  sub?: ReactNode;
  /** Right side. Links get a chevron by default. */
  trailing?: ReactNode;
  tone?: "default" | "danger";
};

function RowBody({ icon: Icon, title, sub, trailing, tone }: RowProps) {
  return (
    <>
      {Icon && <Icon className={cx("size-5 shrink-0", tone === "danger" ? "text-danger" : "text-muted")} strokeWidth={1.75} aria-hidden />}
      <span className="min-w-0 flex-1">
        <span className={cx("block truncate text-[15px] font-medium", tone === "danger" && "text-danger")}>{title}</span>
        {sub && <span className="block text-[13px] text-muted">{sub}</span>}
      </span>
      {trailing}
    </>
  );
}

const rowClass = "flex min-h-14 w-full items-center gap-3.5 px-4 py-3 text-left";
const tapClass = "transition-colors duration-150 hover:bg-card-hover disabled:opacity-50 focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-accent first:rounded-t-[24px] last:rounded-b-[24px]";

export function Row(p: RowProps) {
  return (
    <div className={rowClass}>
      <RowBody {...p} />
    </div>
  );
}

export function LinkRow({ href, ...p }: RowProps & { href: string }) {
  return (
    <Link href={href} className={cx(rowClass, tapClass)}>
      <RowBody trailing={<ChevronRight className="size-[18px] shrink-0 text-faint" aria-hidden />} {...p} />
    </Link>
  );
}

export function ButtonRow({ onClick, disabled, ...p }: RowProps & { onClick: () => void; disabled?: boolean }) {
  return (
    <button type="button" onClick={onClick} disabled={disabled} className={cx(rowClass, tapClass)}>
      <RowBody {...p} />
    </button>
  );
}
