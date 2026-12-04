/** Saves a result (or a recording) as a new song in the library, with the vocals split off and the words timed, ready to sing. */
import { randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { join } from 'node:path';
import { z } from 'zod';
import { computePartGates } from '../duet.ts';
import { ACESTEP_LANGUAGE, songAudioPrefix } from '../music/acestep.ts';
import type { StemSplitClient } from '../music/split.ts';
import type { LineTimer } from '../music/timing.ts';
import type { Repo } from '../repo.ts';
import { buildLines, GENRES, LANGUAGES, newSong } from '../shared.ts';
import type { LyricLine, Song } from '../shared.ts';
import type { AudioStorage } from '../storage/storage.ts';
import { ToolError } from './audio.ts';
import { chainLines, typedLines } from './lyrics.ts';
import type { Tool } from './runner.ts';

const ParamsSchema = z.object({
  title: z.string().trim().min(1).max(120),
  /** The words; unset: worked out from the song it came from. */
  lyrics: z.string().trim().max(8000).optional(),
  language: z.enum(LANGUAGES).optional(),
  genre: z.enum(GENRES).optional(),
});
const MAX_LINES = 80;

interface Deps {
  repo: Pick<Repo, 'saveSong' | 'deleteSong'>;
  storage: AudioStorage;
  splitter: Pick<StemSplitClient, 'splitAudio' | 'gate' | 'download'>;
  timer?: LineTimer;
}

/** The lines inside the song's length; planned times that run past the end are squeezed to fit. */
function fit(lines: LyricLine[], durationMs: number): LyricLine[] {
  const last = lines.at(-1)?.endMs ?? 0;
  const scale = last > durationMs ? (durationMs * 0.97) / last : 1;
  // Word times are measured on one audio; these lines are for new audio.
  return lines.map(({ words: _measured, ...l }) => ({
    ...l,
    startMs: Math.round(l.startMs * scale),
    endMs: Math.round(l.endMs * scale),
    notes: scale === 1 ? l.notes : l.notes.map((n) => ({ ...n, startMs: Math.round(n.startMs * scale), durMs: Math.round(n.durMs * scale) })),
  }));
}

export function songTool(deps: Deps): Tool {
  return {
    id: 'song',
    // Mostly waiting for the line timing on this computer, so it doesn't hold up the GPU tools.
    gpu: false,
    parse: (raw) => ParamsSchema.parse(raw),
    async run(ctx) {
      const p = ctx.run.params as z.infer<typeof ParamsSchema>;
      const origin = ctx.song;
      const id = `song-${randomUUID()}`;
      const made = newSong({ thoughts: p.title, mood: 'happy', genre: p.genre ?? 'pop', language: p.language ?? 'english', isDuet: false, tempo: 'medium' });
      // An imported song's copy is an ordinary song: its words and times are no longer the import's.
      const { audio: _audio, catalog: _catalog, ...kept } = origin ?? made;
      // A remix in another style belongs to that style.
      const restyled = [...ctx.chain].reverse().find((r) => r.tool === 'remix' && r.params.genre)?.params.genre as Song['genre'] | undefined;
      const draft: Song = {
        ...kept,
        id,
        title: p.title,
        source: 'ai',
        language: p.language ?? kept.language,
        genre: p.genre ?? restyled ?? kept.genre,
        ownVoice: false,
        durationMs: Math.round(ctx.seconds * 1000),
        createdAt: new Date().toISOString(),
        coverGradient: made.coverGradient,
        status: 'ready',
        archived: false,
        lines: [],
      };
      const own = origin ? chainLines(origin, ctx.chain) : [];
      const typed = p.lyrics ? typedLines(p.lyrics) : undefined;
      // Typed words that are the same as before keep the times the song already had.
      const lines =
        typed && typed.join('\n') !== own.map((l) => l.text).join('\n')
          ? buildLines(id, typed.map((text, i) => ({ section: own[i]?.section ?? 'verse', part: own[i]?.part ?? 'both', text })), draft.bpm)
          : own;
      if (!lines.length) throw new ToolError('Add the words of the song, so there is something to sing.');
      if (lines.length > MAX_LINES) throw new ToolError(`A song can have at most ${MAX_LINES} lines.`);
      draft.lines = fit(lines, draft.durationMs).map((l, i) => ({ ...l, id: `${id}-l${i}` }));
      if (draft.isDuet && !draft.lines.some((l) => l.part !== 'both')) draft.isDuet = false;

      ctx.progress('Separating vocals and music', 10);
      const split = await deps.splitter.splitAudio(await readFile(ctx.input), 'audio/flac');
      const { vocals, instrumental } = split.tracks;
      if (!vocals || !instrumental) throw new Error('the stem service returned no vocals or music');
      const vocalBytes = await deps.splitter.download(vocals);
      ctx.progress('Finding when each line is sung', 35);
      draft.lines = (await deps.timer?.time(draft, vocalBytes, ACESTEP_LANGUAGE[draft.language])) ?? draft.lines;

      ctx.progress('Saving the song', 85);
      const keys: string[] = [];
      const put = async (name: string, bytes: Uint8Array) => {
        const key = `${songAudioPrefix(id)}${Date.now().toString(36)}-${name}.mp3`;
        keys.push(key);
        return deps.storage.put(key, bytes, 'audio/mpeg');
      };
      try {
        const full = join(ctx.dir, 'full.mp3');
        await ctx.ffmpeg(['-i', ctx.input, '-c:a', 'libmp3lame', '-b:a', '256k', full]);
        draft.audio = { full: await put('full', new Uint8Array(await readFile(full))), instrumental: await put('instrumental', await deps.splitter.download(instrumental)) };
        if (draft.isDuet) {
          const { tracks } = await deps.splitter.gate(split.id, computePartGates(draft.lines, draft.durationMs));
          draft.audio.maleVocal = await put('male', await deps.splitter.download(tracks.male));
          draft.audio.femaleVocal = await put('female', await deps.splitter.download(tracks.female));
        } else {
          draft.audio.maleVocal = await put('vocals', vocalBytes);
        }
        ctx.progress('Saving the song', 98);
        await deps.repo.saveSong(ctx.run.userId, draft);
      } catch (err) {
        for (const key of keys) await deps.storage.delete(key).catch(() => {});
        throw err;
      }
      return { songId: id };
    },
  };
}

