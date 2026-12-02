"use client";

import { useEffect, useState } from "react";
import { GHAZAL_GENRES, INSTRUMENTS, type CreateSongInput, type Genre, type Instrument, type Language, type Mood, type Rhythm, type SongLyrics } from "@songmate/shared";
import { newIdempotencyKey } from "@/lib/api";
import { cleanLyrics, LIMITS, thoughtsFor } from "@/lib/lyrics";

export type CreateStep = "idea" | "pick" | "edit" | "style";

/** Which lyrics: the user's own, or the suggestion with this id. */
export type LyricsSource = "own" | (string & {});

export interface Suggestion {
  id: string;
  lyrics: SongLyrics;
  /** The user changed it, so "New ideas" keeps it. */
  edited: boolean;
}

/** Everything the Create flow collects (port of apps/mobile/lib/state/create_song_form.dart). */
export interface CreateForm {
  step: CreateStep;
  thoughts: string;
  mood: Mood;
  genre: Genre;
  language: Language;
  isDuet: boolean;
  tempo: CreateSongInput["tempo"];
  rhythm: Rhythm;
  light: boolean;
  instruments: Instrument[];
  ownVoice: boolean;
  /** Null until the first answer. Editing a suggestion changes it here, so it survives going back. */
  suggestions: Suggestion[] | null;
  /** The inputs `suggestions` were asked for (suggestKey). */
  askedFor: string | null;
  /** The suggestion in view on the pick step. */
  shown: string | null;
  /** Lyrics typed from scratch; null until the user starts. */
  own: SongLyrics | null;
  editing: LyricsSource | null;
  /** The lyrics the song will use. */
  picked: LyricsSource | null;
}

export const EMPTY_FORM: CreateForm = {
  step: "idea",
  thoughts: "",
  mood: "romantic",
  genre: "pop",
  language: "english",
  isDuet: true,
  tempo: "medium",
  rhythm: "auto",
  light: false,
  instruments: [],
  ownVoice: false,
  suggestions: null,
  askedFor: null,
  shown: null,
  own: null,
  editing: null,
  picked: null,
};

const NO_LYRICS: SongLyrics = { title: "", lines: [] };

export const canSuggest = (f: CreateForm) => f.thoughts.trim().length >= LIMITS.thoughtsMin;

/** The inputs the suggestions depend on. */
export const suggestInput = (f: CreateForm) => ({ thoughts: f.thoughts.trim(), mood: f.mood, genre: f.genre, language: f.language, isDuet: f.isDuet });
export const suggestKey = (f: CreateForm) => JSON.stringify(suggestInput(f));

export function lyricsOf(f: CreateForm, source: LyricsSource | null): SongLyrics | null {
  if (source === null) return null;
  if (source === "own") return f.own ?? NO_LYRICS;
  return f.suggestions?.find((s) => s.id === source)?.lyrics ?? null;
}

export function withLyrics(f: CreateForm, source: LyricsSource, lyrics: SongLyrics): CreateForm {
  if (source === "own") return { ...f, own: lyrics };
  return { ...f, suggestions: f.suggestions?.map((s) => (s.id === source ? { ...s, lyrics, edited: true } : s)) ?? null };
}

/** True when the user would lose lyrics they wrote or chose. */
export function hasUnsavedLyrics(f: CreateForm): boolean {
  const typed = (l: SongLyrics | null) => !!l && (!!l.title.trim() || l.lines.some((x) => x.text.trim()));
  return typed(f.own) || f.picked !== null || !!f.suggestions?.some((s) => s.edited);
}

export const isGhazal = (g: Genre) => GHAZAL_GENRES.includes(g);

/** The POST /api/songs/draft body (without the voice profile). Own voice needs a voice recording. */
export function toInput(f: CreateForm, lyrics: SongLyrics, ownVoiceAllowed: boolean): CreateSongInput {
  const clean = cleanLyrics(lyrics, f.isDuet);
  return {
    thoughts: thoughtsFor(f.thoughts, clean),
    mood: f.mood,
    genre: f.genre,
    language: f.language,
    isDuet: f.isDuet,
    tempo: f.tempo,
    rhythm: f.rhythm,
    light: f.light,
    lyrics: clean,
    // Always in the same order, so the same choices send the same body (and idempotency key).
    instruments: INSTRUMENTS.filter((i) => f.instruments.includes(i)),
    ownVoice: f.ownVoice && ownVoiceAllowed,
  };
}

/** Nothing is being asked for when a form is picked up again, so it can't wait on the pick step. */
export const settled = (f: CreateForm): CreateForm => (f.step === "pick" && !f.suggestions ? { ...f, step: "idea" } : f);

/** The unfinished song, kept in memory so it survives visiting other pages. */
let kept: CreateForm | null = null;

/** Idempotency-Key for POST /api/songs/draft: one per submitted body, so pressing Create again can't make or pay for a second song. */
let draftKey: { body: string; key: string } | null = null;

export function keyFor(body: string): string {
  if (draftKey?.body !== body) draftKey = { body, key: newIdempotencyKey() };
  return draftKey.key;
}

/** The song was created: nothing left to keep. */
export function forgetForm() {
  kept = null;
  draftKey = null;
}

/** Closing the tab loses the form, also while another page is open. */
function warnBeforeUnload(e: BeforeUnloadEvent) {
  if (kept && hasUnsavedLyrics(kept)) e.preventDefault();
}

export function useCreateForm() {
  const [form, setForm] = useState<CreateForm>(() => (kept ? settled(kept) : EMPTY_FORM));
  useEffect(() => {
    kept = form;
    window.addEventListener("beforeunload", warnBeforeUnload); // the same function is only added once
  }, [form]);
  return [form, setForm] as const;
}
