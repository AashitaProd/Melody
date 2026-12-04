"use client";

import type { ReactNode, Ref } from "react";
import { useRouter } from "next/navigation";
import { ChevronLeft, Feather, MicVocal, Music } from "lucide-react";
import { Card, Chip, LinkButton, Segmented, cx } from "@/components/ui";

/** Title block of a Create step: "Step n of 3", a big title and one muted line. */
export function StepHeader({
  step,
  title,
  sub,
  onBack,
  badge,
  titleRef,
}: {
  step: 1 | 2 | 3;
  title: string;
  sub?: ReactNode;
  onBack?: () => void;
  badge?: ReactNode;
  titleRef?: Ref<HTMLHeadingElement>;
}) {
  return (
    <header className="mb-6">
      <div className="mb-1 flex min-h-11 items-center justify-between gap-3">
        {onBack ? (
          <button type="button" onClick={onBack} className="-ml-2 inline-flex h-11 items-center gap-0.5 rounded-xl pr-3 pl-1 text-[15px] font-medium text-accent hover:bg-fg/[0.04]">
            <ChevronLeft className="size-5" /> Back
          </button>
        ) : (
          <p className="text-[13px] text-muted">Step {step} of 3</p>
        )}
        {onBack ? <p className="text-[13px] text-muted">Step {step} of 3</p> : badge}
      </div>
      <h1 ref={titleRef} tabIndex={-1} className="text-[2.125rem] leading-[1.12] font-bold tracking-[-0.03em] outline-none">
        {title}
      </h1>
      {sub && <p className="mt-2 text-muted">{sub}</p>}
    </header>
  );
}

/** Single-choice chips: one row that scrolls sideways on a phone, wrapped on wider screens. */
export function ChipRow<T extends string>({
  label,
  values,
  value,
  text,
  onChange,
}: {
  label: string;
  values: readonly T[];
  value: T;
  text: (v: T) => string;
  onChange: (v: T) => void;
}) {
  return (
    <div role="group" aria-label={label} className="scrollbar-none -mx-4 -my-1 flex gap-2 overflow-x-auto px-4 py-1 sm:mx-0 sm:flex-wrap sm:px-0">
      {values.map((v) => (
        <Chip key={v} active={v === value} onClick={() => onChange(v)} className="min-h-11 shrink-0">
          {text(v)}
        </Chip>
      ))}
    </div>
  );
}

/** The step's one main button, kept in reach: above the tab bar on phones, at the bottom of the window on desktop. */
export function ActionBar({ children }: { children: ReactNode }) {
  return (
    <div className="sticky bottom-[calc(4rem+env(safe-area-inset-bottom))] z-20 -mx-4 mt-6 space-y-3 bg-bg px-4 py-3 sm:mx-0 sm:px-0 lg:bottom-0 lg:py-5">
      {children}
    </div>
  );
}

/** "In my voice". Without a voice recording it only offers the voice test. */
export function OwnVoiceTile({ value, available, loading, onChange }: { value: boolean; available: boolean; loading: boolean; onChange: (v: boolean) => void }) {
  const text = (
    <span className="min-w-0 flex-1">
      <span className="block text-[15px] font-semibold">In my voice</span>
      <span className="mt-0.5 block text-[13px] text-muted">
        {available || loading ? "The song is sung in your own voice." : "Take the voice test first so we can sing it in your voice."}
      </span>
    </span>
  );
  if (!available)
    return (
      <Card className="flex flex-col gap-3 p-4 sm:flex-row sm:items-center">
        <span className="flex flex-1 items-center gap-3.5">
          <MicVocal className="size-5 shrink-0 text-faint" />
          {text}
        </span>
        {!loading && (
          <LinkButton href="/app/voice-test" variant="secondary" className="shrink-0">
            Take the voice test
          </LinkButton>
        )}
      </Card>
    );
  return (
    <button
      type="button"
      role="switch"
      aria-checked={value}
      onClick={() => onChange(!value)}
      className="flex w-full items-center gap-3.5 rounded-[18px] bg-card p-4 text-left transition-colors duration-150 hover:bg-card-hover"
    >
      <MicVocal className="size-5 shrink-0 text-accent" />
      {text}
      <span className={cx("relative h-7 w-12 shrink-0 rounded-full transition-colors duration-150", value ? "bg-accent" : "bg-line-strong")}>
        <span className={cx("absolute top-0.5 left-0.5 size-6 rounded-full bg-accent-ink transition-transform duration-150", value && "translate-x-5")} />
      </span>
    </button>
  );
}

/** "Music | Shayari" at the top of Create: each is its own page. */
export function CreateKindSwitch({ value }: { value: "music" | "shayari" }) {
  const router = useRouter();
  return (
    <div className="mb-6">
      <Segmented
        label="What to create"
        value={value}
        onChange={(v) => v !== value && router.push(v === "music" ? "/app/create" : "/app/create/shayari")}
        options={[
          { value: "music", label: "Music", caption: "a song from your idea", icon: <Music className="size-4" aria-hidden /> },
          { value: "shayari", label: "Shayari", caption: "poetry to share", icon: <Feather className="size-4" aria-hidden /> },
        ]}
      />
    </div>
  );
}
