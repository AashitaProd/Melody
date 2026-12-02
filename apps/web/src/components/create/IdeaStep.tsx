"use client";

import { GENRES, LANGUAGES, MOODS } from "@songmate/shared";
import { cap, GENRE_LABEL } from "@/lib/songs";
import { Chip, Field, Segmented } from "@/components/ui";
import { ChipRow } from "./parts";
import type { CreateForm } from "./useCreateForm";

const IDEA_MAX = 400;

const EXAMPLES = [
  "Missing my best friend who moved to another city",
  "Late-night drives with you and old songs on the radio",
  "Monsoon evening, chai, and the first time we met",
  "Finally believing in myself after a hard year",
];

/** "What's on your mind?" */
export function IdeaStep({ form, onChange }: { form: CreateForm; onChange: (p: Partial<CreateForm>) => void }) {
  return (
    <div className="space-y-7">
      <div>
        <textarea
          value={form.thoughts}
          onChange={(e) => onChange({ thoughts: e.target.value.slice(0, IDEA_MAX) })}
          rows={5}
          aria-label="Your idea"
          placeholder="e.g. We met on a rainy evening in Mumbai and I can't stop thinking about it…"
          className="block w-full resize-none rounded-[18px] bg-card p-5 text-lg leading-relaxed placeholder:text-faint"
        />
        {form.thoughts.length > IDEA_MAX - 100 && (
          <p className="mt-1.5 text-right text-[13px] text-muted tabular-nums">
            {form.thoughts.length}/{IDEA_MAX}
          </p>
        )}
        {!form.thoughts.trim() && (
          <div role="group" aria-label="Examples" className="scrollbar-none -mx-4 mt-2 flex gap-2 overflow-x-auto px-4 py-1 sm:mx-0 sm:flex-wrap sm:px-0">
            {EXAMPLES.map((t) => (
              <Chip key={t} aria-pressed={undefined} onClick={() => onChange({ thoughts: t })} className="min-h-11 shrink-0 font-normal">
                {t}
              </Chip>
            ))}
          </div>
        )}
      </div>
      <Field label="Song type">
        <Segmented
          label="Song type"
          value={form.isDuet}
          onChange={(isDuet) => onChange({ isDuet })}
          options={[
            { value: true, label: "Duet", caption: "male + female" },
            { value: false, label: "Solo", caption: "one voice" },
          ]}
        />
      </Field>
      <Field label="Language">
        <ChipRow label="Language" values={LANGUAGES} value={form.language} text={cap} onChange={(language) => onChange({ language })} />
      </Field>
      <Field label="Mood">
        <ChipRow label="Mood" values={MOODS} value={form.mood} text={cap} onChange={(mood) => onChange({ mood })} />
      </Field>
      <Field label="Style">
        <ChipRow label="Style" values={GENRES} value={form.genre} text={(g) => GENRE_LABEL[g]} onChange={(genre) => onChange({ genre })} />
      </Field>
    </div>
  );
}
