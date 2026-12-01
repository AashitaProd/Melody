import Link from "next/link";
import type { ComponentProps, ReactNode } from "react";
import { AlertTriangle, Info } from "lucide-react";
import { partLabel, type Part } from "@songmate/shared";
import { c, partColor, tint } from "@/lib/theme";
import { scoreColor } from "@/lib/songs";

export function cx(...cls: (string | false | null | undefined)[]) {
  return cls.filter(Boolean).join(" ");
}

type Variant = "primary" | "secondary" | "ghost" | "danger";
type Size = "sm" | "md" | "lg";

const variants: Record<Variant, string> = {
  primary: "bg-accent text-accent-ink hover:bg-accent/90",
  secondary: "bg-card text-fg border border-line hover:bg-card-hover hover:border-line-strong",
  ghost: "text-muted hover:text-fg hover:bg-fg/[0.05]",
  danger: "bg-card text-danger border border-line hover:border-danger/50 hover:bg-danger/[0.06]",
};
const sizes: Record<Size, string> = {
  sm: "h-9 px-3 text-sm gap-1.5 rounded-md",
  md: "h-10 px-4 text-sm gap-2 rounded-lg",
  lg: "h-12 px-6 text-base gap-2.5 rounded-lg",
};

export function buttonClass(variant: Variant = "primary", size: Size = "md", extra?: string) {
  return cx(
    "inline-flex select-none items-center justify-center font-medium whitespace-nowrap transition-colors duration-150 active:scale-[0.98] disabled:pointer-events-none disabled:opacity-40 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent",
    variants[variant],
    sizes[size],
    extra,
  );
}

export function Button({
  variant = "primary",
  size = "md",
  className,
  ...props
}: ComponentProps<"button"> & { variant?: Variant; size?: Size }) {
  return <button type="button" className={buttonClass(variant, size, className)} {...props} />;
}

export function LinkButton({
  variant = "primary",
  size = "md",
  className,
  ...props
}: ComponentProps<typeof Link> & { variant?: Variant; size?: Size }) {
  return <Link className={buttonClass(variant, size, className)} {...props} />;
}

export function Card({ className, ...props }: ComponentProps<"div">) {
  return <div className={cx("rounded-xl border border-line bg-card", className)} {...props} />;
}

export function SectionTitle({ title, action, sub }: { title: string; sub?: string; action?: ReactNode }) {
  return (
    <div className="mb-4 flex items-end justify-between gap-4">
      <div>
        <h2 className="font-display text-lg font-semibold tracking-tight">{title}</h2>
        {sub && <p className="mt-0.5 text-sm text-muted">{sub}</p>}
      </div>
      {action}
    </div>
  );
}

export function PageHeader({ title, sub, action, eyebrow }: { title: string; sub?: string; action?: ReactNode; eyebrow?: string }) {
  return (
    <div className="mb-8 flex flex-col gap-4 sm:flex-row sm:items-end sm:justify-between">
      <div>
        {eyebrow && <p className="mb-1.5 text-xs text-muted">{eyebrow}</p>}
        <h1 className="font-display text-3xl font-semibold tracking-tight sm:text-[2.5rem] sm:leading-[1.1]">{title}</h1>
        {sub && <p className="mt-2 max-w-xl text-muted">{sub}</p>}
      </div>
      {action}
    </div>
  );
}

/** Toggleable filter chip. `color` (any CSS colour) marks the active state; it defaults to the accent. */
export function Chip({
  active,
  className,
  color,
  ...props
}: ComponentProps<"button"> & { active?: boolean; color?: string }) {
  const tone = color ?? c.accent;
  return (
    <button
      type="button"
      aria-pressed={active}
      className={cx(
        "inline-flex h-9 items-center gap-2 rounded-md border px-3.5 text-sm font-medium transition-colors duration-150 active:scale-[0.98]",
        active ? "text-fg" : "border-line bg-card text-muted hover:border-line-strong hover:text-fg",
        className,
      )}
      style={active ? { borderColor: tone, background: tint(tone, 8) } : undefined}
      {...props}
    />
  );
}

export function Badge({ children, color, className }: { children: ReactNode; color?: string; className?: string }) {
  const tone = color ?? c.muted;
  return (
    <span
      className={cx("inline-flex items-center gap-1 rounded-md px-2 py-0.5 text-xs font-medium", className)}
      style={{ color: tone, background: tint(tone, 12) }}
    >
      {children}
    </span>
  );
}

export function PartDot({ part, className }: { part: Part; className?: string }) {
  return <span className={cx("inline-block size-2.5 rounded-full", className)} style={{ background: partColor[part] }} />;
}

/** Quiet outlined tag: a part-coloured dot plus the part name. */
export function PartTag({ part, onClick, className }: { part: Part; onClick?: () => void; className?: string }) {
  const cls = cx(
    "inline-flex h-7 min-w-[4.75rem] items-center gap-1.5 rounded-md border border-line bg-card px-2 text-xs font-medium text-fg",
    className,
  );
  const body = (
    <>
      <PartDot part={part} className="size-2" />
      {partLabel[part]}
    </>
  );
  if (!onClick) return <span className={cls}>{body}</span>;
  return (
    <button
      type="button"
      onClick={onClick}
      className={cx(cls, "transition-colors duration-150 hover:border-line-strong hover:bg-card-hover active:scale-[0.98]")}
      title="Click to change part"
    >
      {body}
    </button>
  );
}

export function ScoreRing({ score, size = 160, label = "Overall" }: { score: number; size?: number; label?: string }) {
  const stroke = Math.max(6, size / 20);
  const r = (size - stroke) / 2;
  const circ = 2 * Math.PI * r;
  const color = scoreColor(score);
  return (
    <div className="relative shrink-0" style={{ width: size, height: size }}>
      <svg width={size} height={size} viewBox={`0 0 ${size} ${size}`} className="-rotate-90" role="img" aria-label={`${label} ${score} out of 100`}>
        <circle cx={size / 2} cy={size / 2} r={r} fill="none" className="stroke-line" strokeWidth={stroke} />
        <circle
          cx={size / 2}
          cy={size / 2}
          r={r}
          fill="none"
          strokeWidth={stroke}
          strokeLinecap="round"
          strokeDasharray={circ}
          strokeDashoffset={circ * (1 - Math.max(0, Math.min(100, score)) / 100)}
          style={{ stroke: color, transition: "stroke-dashoffset 1s ease-out" }}
        />
      </svg>
      <div className="absolute inset-0 flex flex-col items-center justify-center">
        <span className="font-mono font-semibold tracking-tight tabular-nums" style={{ fontSize: size / 3.8, color: size > 100 ? c.text : color }}>
          {score}
        </span>
        <span className="text-xs text-muted">{label}</span>
      </div>
    </div>
  );
}

export function StatBar({ label, value, color }: { label: string; value: number; color?: string }) {
  return (
    <div>
      <div className="mb-1.5 flex items-baseline justify-between text-sm">
        <span className="text-muted">{label}</span>
        <span className="font-mono text-[13px] font-medium tabular-nums">{value}%</span>
      </div>
      <div className="h-1.5 overflow-hidden rounded-full bg-line">
        <div
          className="h-full rounded-full transition-[width] duration-700"
          style={{ width: `${Math.max(0, Math.min(100, value))}%`, background: color ?? scoreColor(value) }}
        />
      </div>
    </div>
  );
}

export function Notice({ tone = "info", children, className }: { tone?: "info" | "warn" | "error"; children: ReactNode; className?: string }) {
  const color = tone === "info" ? c.info : tone === "warn" ? c.warning : c.danger;
  const Icon = tone === "info" ? Info : AlertTriangle;
  return (
    <div
      role={tone === "error" ? "alert" : "status"}
      className={cx("flex items-start gap-3 rounded-lg border px-4 py-3 text-sm text-fg", className)}
      style={{ borderColor: tint(color, 35), background: tint(color, 7) }}
    >
      <Icon className="mt-0.5 size-4 shrink-0" style={{ color }} />
      <div className="min-w-0 flex-1">{children}</div>
    </div>
  );
}

export function Skeleton({ className }: { className?: string }) {
  return <div className={cx("animate-pulse rounded-xl bg-fg/[0.05]", className)} />;
}

export function PageSkeleton() {
  return (
    <div className="space-y-6" aria-busy="true" aria-label="Loading">
      <Skeleton className="h-10 w-64" />
      <Skeleton className="h-48 w-full" />
      <div className="grid gap-4 sm:grid-cols-3">
        <Skeleton className="h-28" />
        <Skeleton className="h-28" />
        <Skeleton className="h-28" />
      </div>
    </div>
  );
}

export function EmptyState({ icon, title, body, action }: { icon: ReactNode; title: string; body: string; action?: ReactNode }) {
  return (
    <Card className="flex flex-col items-start px-6 py-10 sm:px-8">
      <div className="mb-4 text-faint">{icon}</div>
      <h3 className="font-display text-lg font-semibold tracking-tight">{title}</h3>
      <p className="mt-1 max-w-sm text-sm text-muted">{body}</p>
      {action && <div className="mt-5">{action}</div>}
    </Card>
  );
}

export function Toggle({ checked, onChange, label }: { checked: boolean; onChange: (v: boolean) => void; label: string }) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={checked}
      onClick={() => onChange(!checked)}
      className="inline-flex items-center gap-2.5 text-sm text-muted transition-colors duration-150 hover:text-fg"
    >
      <span className={cx("relative h-5 w-9 rounded-full transition-colors duration-150", checked ? "bg-accent" : "bg-line-strong")}>
        <span className={cx("absolute top-0.5 size-4 rounded-full bg-card shadow-card transition-all duration-150", checked ? "left-[18px]" : "left-0.5")} />
      </span>
      {label}
    </button>
  );
}
