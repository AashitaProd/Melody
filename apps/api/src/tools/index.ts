/** The studio tools of this server. */
import { join } from 'node:path';
import { z } from 'zod';
import { MASTER_LOUDNESS } from '../shared.ts';
import type { MasterLoudness, MasterPreset, ToolSource } from '../shared.ts';
import { master, MasterParamsSchema } from './master.ts';
import type { AceStepClient } from '../music/acestep.ts';
import type { StemSplitClient } from '../music/split.ts';
import type { LineTimer } from '../music/timing.ts';
import type { Repo } from '../repo.ts';
import type { AudioStorage } from '../storage/storage.ts';
import { extendTool, remixTool, replaceTool } from './edits.ts';
import { midiTool } from './midi.ts';
import type { Tool } from './runner.ts';
import { singerTool } from './singer.ts';
import { songTool } from './song.ts';
import { stemsTool } from './stems.ts';

export const ToolSourceSchema: z.ZodType<ToolSource> = z.discriminatedUnion('kind', [
  z.object({ kind: z.literal('song'), songId: z.string().min(1).max(100) }),
  z.object({ kind: z.literal('upload'), uploadId: z.uuid(), name: z.string().trim().max(120).optional() }),
  z.object({ kind: z.literal('run'), runId: z.string().regex(/^run-[0-9a-f-]{36}$/), output: z.string().min(1).max(40) }),
]);

const MasterBodySchema = MasterParamsSchema.extend({ reference: ToolSourceSchema.optional() });

const NO_SPLITTER = 'The music computer is not set up on this server.';

export interface ToolDeps {
  repo: Repo;
  storage: AudioStorage;
  aceStep?: AceStepClient;
  splitter?: StemSplitClient;
  timer?: LineTimer;
}

/** A tool that needs the stem service, which this server does not have. */
const off = (id: Tool['id']): Tool => ({ id, gpu: true, unavailable: () => NO_SPLITTER, parse: () => ({}), run: async () => {} });

export function allTools({ repo, storage, aceStep, splitter, timer }: ToolDeps): Tool[] {
  return [
    splitter ? singerTool({ repo, storage, splitter }) : off('singer'),
    extendTool(aceStep),
    remixTool(aceStep),
    replaceTool(aceStep),
    splitter ? stemsTool(splitter) : off('stems'),
    masterTool(),
    midiTool(splitter),
    splitter ? songTool({ repo, storage, splitter, timer }) : off('song'),
  ];
}

export function masterTool(): Tool {
  return {
    id: 'master',
    gpu: false,
    parse: (p) => MasterBodySchema.parse(p),
    sources: (p) => (p.reference ? [p.reference as ToolSource] : []),
    async run(ctx) {
      const p = ctx.run.params as { preset: MasterPreset; loudness: MasterLoudness; reference?: ToolSource };
      const reference = p.reference ? (await ctx.load(p.reference)).path : undefined;
      const out = join(ctx.dir, 'master.flac');
      const info = await master(ctx.ffmpeg, ctx.input, out, ctx.dir, { preset: p.preset, targetLufs: MASTER_LOUDNESS[p.loudness], reference }, ctx.progress);
      await ctx.put({ id: 'master', label: 'Mastered', durationMs: Math.round(ctx.seconds * 1000) }, out, 'flac');
      return { info: { ...info } };
    },
  };
}
