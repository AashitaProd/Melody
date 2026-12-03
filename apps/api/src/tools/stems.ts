/** Separate vocals and music (2 parts), or vocals, drums, bass and other instruments (4 parts). */
import { readFile } from 'node:fs/promises';
import { z } from 'zod';
import { HttpError } from '../errors.ts';
import type { SplitTrack, StemSplitClient } from '../music/split.ts';
import type { Tool } from './runner.ts';

const ParamsSchema = z.object({ parts: z.union([z.literal(2), z.literal(4)]).default(2) });

const TRACKS: Record<2 | 4, [SplitTrack, string][]> = {
  2: [
    ['vocals', 'Vocals'],
    ['instrumental', 'Music'],
  ],
  4: [
    ['vocals', 'Vocals'],
    ['drums', 'Drums'],
    ['bass', 'Bass'],
    ['other', 'Other instruments'],
  ],
};

export function stemsTool(splitter: Pick<StemSplitClient, 'splitAudio' | 'download' | 'canSplitFour'>): Tool {
  return {
    id: 'stems',
    gpu: true,
    async parse(raw) {
      const p = ParamsSchema.parse(raw);
      if (p.parts === 4 && !(await splitter.canSplitFour())) throw new HttpError(503, 'tool_unavailable', 'Splitting into 4 parts is not available on this server yet. 2 parts works.');
      return p;
    },
    async run(ctx) {
      const { parts } = ctx.run.params as z.infer<typeof ParamsSchema>;
      ctx.progress('Separating the parts', 15);
      const split = await splitter.splitAudio(await readFile(ctx.input), 'audio/flac', { four: parts === 4 });
      for (const [i, [track, label]] of TRACKS[parts].entries()) {
        ctx.progress('Saving the parts', 70 + i * 7);
        const url = split.tracks[track];
        if (!url) throw new Error(`the stem service returned no ${track} track`);
        await ctx.put({ id: track, label, durationMs: split.durationMs }, await splitter.download(url), 'mp3');
      }
    },
  };
}
