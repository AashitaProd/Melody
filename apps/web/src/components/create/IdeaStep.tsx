"use client";

import { LANGUAGES, MOODS } from "@songmate/shared";
import { LIMITS } from "@/lib/lyrics";
import { cap } from "@/lib/songs";
import { Chip, Field, Segmented } from "@/components/ui";
import { IdeaInput } from "./IdeaInput";
import { ChipRow } from "./parts";
import { StylePicker } from "./StylePicker";
import { withThoughts, type CreateForm } from "./useCreateForm";

const EXAMPLES = [
  "Missing my best friend who moved to another city",
  "Late-night drives with you and old songs on the radio",
  "Monsoon evening, chai, and the first time we met",
  "Finally believing in myself after a hard year",
];

/** "What's on your mind?" */
export function IdeaStep({
  form,
  onChange,
  onDictating,
}: {
  form: CreateForm;
  onChange: (p: Partial<CreateForm>) => void;
  /** The user is speaking their idea, or it is being written down. */
  onDictating: (on: boolean) => void;
}) {
  return (
    <div className="space-y-7">
      <div>
        <IdeaInput value={form.thoughts} onChange={(thoughts) => onChange(withThoughts(form, thoughts))} onDictating={onDictating} />
        {form.thoughts.length > LIMITS.thoughtsMax - 100 && (
          <p className="mt-1.5 text-right text-[13px] text-muted tabular-nums">
            {form.thoughts.length}/{LIMITS.thoughtsMax}
          </p>
        )}
        {!form.thoughts.trim() && (
          <div role="group" aria-label="Examples" className="scrollbar-none -mx-4 mt-2 flex gap-2 overflow-x-auto px-4 py-1 sm:mx-0 sm:flex-wrap sm:px-0">
            {EXAMPLES.map((t) => (
              <Chip key={t} aria-pressed={undefined} onClick={() => onChange(withThoughts(form, t))} className="min-h-11 shrink-0 font-normal">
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
        <ChipRow label="Language" values={LANGUAGES} value={form.language} text={cap} onChange={(language) => onChange({ language, languagePicked: true })} />
      </Field>
      <Field label="Mood">
        <ChipRow label="Mood" values={MOODS} value={form.mood} text={cap} onChange={(mood) => onChange({ mood })} />
      </Field>
      <StylePicker value={form.genre} mood={form.mood} onChange={(genre) => onChange({ genre })} />
    </div>
  );
}
