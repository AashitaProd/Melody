"use client";

import { GENRES, INSTRUMENTS, RHYTHMS, type Instrument, type SongLyrics } from "@songmate/shared";
import { LIMITS } from "@/lib/lyrics";
import { cap, GENRE_LABEL, INSTRUMENT_LABEL, RHYTHM_LABEL } from "@/lib/songs";
import { Button, Card, Chip, Field, Segmented } from "@/components/ui";
import { SITE_WITHOUT_OWN_VOICE } from "@/components/catalog/available";
import { ChipRow, OwnVoiceTile } from "./parts";
import { isGhazal, type CreateForm } from "./useCreateForm";

const TEMPOS = [
  { value: "slow", label: "Slow", caption: "~76 bpm" },
  { value: "medium", label: "Medium", caption: "~96 bpm" },
  { value: "fast", label: "Fast", caption: "~118 bpm" },
] as const;

/** "How should it sound?" */
export function StyleStep({
  form,
  lyrics,
  onChange,
  onEditLyrics,
  ownVoice,
}: {
  form: CreateForm;
  lyrics: SongLyrics;
  onChange: (p: Partial<CreateForm>) => void;
  onEditLyrics: () => void;
  ownVoice: { available: boolean; loading: boolean };
}) {
  const count = lyrics.lines.filter((l) => l.text.trim()).length;
  const picked = form.instruments;
  const full = picked.length >= LIMITS.instrumentsMax;
  const toggle = (i: Instrument) => onChange({ instruments: picked.includes(i) ? picked.filter((x) => x !== i) : full ? picked : [...picked, i] });

  return (
    <div className="space-y-7">
      <Card className="flex items-center gap-3 py-2 pr-2 pl-4">
        <div className="min-w-0 flex-1 py-1.5">
          <p className="truncate font-semibold">{lyrics.title.trim() || "Untitled"}</p>
          <p className="text-[13px] text-muted">
            {count} {count === 1 ? "line" : "lines"} · {form.isDuet ? "Duet" : "Solo"} · {cap(form.language)}
          </p>
        </div>
        <Button variant="ghost" className="text-accent! hover:text-accent" onClick={onEditLyrics} aria-label="Edit lyrics">
          Edit
        </Button>
      </Card>
      <Field label="Style">
        <ChipRow label="Style" values={GENRES} value={form.genre} text={(g) => GENRE_LABEL[g]} onChange={(genre) => onChange({ genre })} />
      </Field>
      <Field label="Rhythm" hint={form.rhythm !== "auto" ? RHYTHM_LABEL[form.rhythm].beat : isGhazal(form.genre) ? "Auto: a dadra or keherwa taal" : "Auto: fits the style"}>
        <ChipRow label="Rhythm" values={RHYTHMS} value={form.rhythm} text={(r) => RHYTHM_LABEL[r].label} onChange={(rhythm) => onChange({ rhythm })} />
      </Field>
      <div className="grid gap-7 sm:grid-cols-2">
        <Field label="Feel">
          <Segmented
            label="Feel"
            value={form.light}
            onChange={(light) => onChange({ light })}
            options={[
              { value: false, label: "Full", caption: "the whole band" },
              { value: true, label: "Light & soft", caption: "gentle, few instruments" },
            ]}
          />
        </Field>
        <Field label="Tempo">
          <Segmented label="Tempo" value={form.tempo} onChange={(tempo) => onChange({ tempo })} options={[...TEMPOS]} />
        </Field>
      </div>
      <Field label="Instruments" hint={full ? `Up to ${LIMITS.instrumentsMax} instruments` : picked.length ? `${picked.length} picked` : "Optional: the style decides"}>
        <div role="group" aria-label="Instruments" className="flex flex-wrap gap-2">
          {INSTRUMENTS.map((i) => {
            const on = picked.includes(i);
            return (
              <Chip key={i} active={on} disabled={full && !on} onClick={() => toggle(i)} className="min-h-11 disabled:opacity-40">
                {INSTRUMENT_LABEL[i]}
              </Chip>
            );
          })}
        </div>
      </Field>
      {!SITE_WITHOUT_OWN_VOICE && <OwnVoiceTile value={form.ownVoice} {...ownVoice} onChange={(v) => onChange({ ownVoice: v })} />}
    </div>
  );
}
