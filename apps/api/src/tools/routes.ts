/** /api/tools: what the tools can do, uploads, runs and downloads. */
import { Hono } from 'hono';
import type { Context } from 'hono';
import { z } from 'zod';
import type { Env } from '../app.ts';
import { HttpError } from '../errors.ts';
import { GUEST_USER_ID } from '../repo.ts';
import type { ToolId } from '../shared.ts';
import { DOWNLOAD_FORMATS } from './audio.ts';
import { ToolSourceSchema } from './index.ts';
import type { ToolRunner } from './runner.ts';
import type { VoiceChoice } from './voices.ts';

const StartBodySchema = z.object({ tool: z.string().min(1).max(20), source: ToolSourceSchema, params: z.unknown().optional() });
/** An edited note file: at most as long as the audio can be, plus some room. */
const NotesSchema = z.object({
  bpm: z.number().min(20).max(400),
  notes: z
    .array(
      z.object({
        midi: z.number().int().min(0).max(127),
        startMs: z.number().int().min(0).max(1_200_000),
        durMs: z.number().int().min(10).max(600_000),
        velocity: z.number().int().min(1).max(127),
      }),
    )
    .min(1, 'Keep at least one note.')
    .max(10_000, 'That is too many notes to save.'),
});
const FormatSchema = z.enum(DOWNLOAD_FORMATS).optional();

const FILE_TYPE: Record<string, string> = { mp3: 'audio/mpeg', wav: 'audio/wav', flac: 'audio/flac', mid: 'audio/midi' };

export interface ToolsInfo {
  voices: VoiceChoice[];
  fourStems: boolean;
}

type ReadUpload = (c: Context<Env>) => Promise<{ bytes: Uint8Array; ext: string }>;

export function toolRoutes(runner: ToolRunner | undefined, readUpload: ReadUpload, info: () => Promise<ToolsInfo>) {
  const app = new Hono<Env>();
  const tools = () => {
    if (!runner) throw new HttpError(503, 'tools_unavailable', 'The studio tools are not available on this server.');
    return runner;
  };

  // What can be run here, the AI voices to choose from, and whether stems can be split in 4.
  app.get('/', async (c) => c.json({ tools: tools().status(), ...(await info()) }));

  app.post('/uploads', async (c) => {
    const t = tools();
    // All guests share one account, so a guest's recording would be everybody's.
    if (c.get('userId') === GUEST_USER_ID) throw new HttpError(403, 'sign_in_required', 'Sign in to use your own recordings.');
    const { bytes, ext } = await readUpload(c);
    const name = (c.req.query('name') ?? '').trim().slice(0, 120) || 'My recording';
    return c.json(await t.upload(c.get('userId'), name, bytes, ext), 201);
  });

  app.get('/runs', async (c) => c.json({ runs: await tools().list(c.get('userId')) }));

  app.post('/runs', async (c) => {
    const t = tools();
    const raw = await c.req.json().catch(() => {
      throw new HttpError(400, 'invalid_json', 'Request body must be valid JSON.');
    });
    const b = StartBodySchema.parse(raw);
    return c.json(await t.start(c.get('userId'), b.tool as ToolId, b.source, b.params), 202);
  });

  app.get('/runs/:id', async (c) => c.json(await tools().get(c.get('userId'), c.req.param('id'))));

  app.delete('/runs/:id', async (c) => {
    await tools().remove(c.get('userId'), c.req.param('id'));
    return c.body(null, 204);
  });

  app.get('/runs/:id/outputs/:output/download', async (c) => {
    const format = FormatSchema.parse(c.req.query('format'));
    const { bytes, ext, name } = await tools().download(c.get('userId'), c.req.param('id'), c.req.param('output'), format);
    const plain = name.replace(/[^A-Za-z0-9 ()._-]/g, '_');
    return c.body(bytes as Uint8Array<ArrayBuffer>, 200, {
      'Content-Type': FILE_TYPE[ext] ?? 'application/octet-stream',
      'Content-Disposition': `attachment; filename="${plain}.${ext}"; filename*=UTF-8''${encodeURIComponent(`${name}.${ext}`)}`,
      'Cache-Control': 'no-store',
      'X-Content-Type-Options': 'nosniff',
    });
  });

  // The notes of a MIDI result, as numbers instead of a file.
  app.get('/runs/:id/outputs/:output/notes', async (c) => c.json(await tools().notes(c.get('userId'), c.req.param('id'), c.req.param('output'))));

  app.put('/runs/:id/outputs/:output/notes', async (c) => {
    const t = tools();
    const raw = await c.req.json().catch(() => {
      throw new HttpError(400, 'invalid_json', 'Request body must be valid JSON.');
    });
    return c.json(await t.saveNotes(c.get('userId'), c.req.param('id'), c.req.param('output'), NotesSchema.parse(raw)));
  });

  return app;
}
