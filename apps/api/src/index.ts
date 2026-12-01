import { serve } from '@hono/node-server';
import Anthropic from '@anthropic-ai/sdk';
import { loadConfig } from './config.ts';
import { createApp } from './app.ts';
import pg from 'pg';
import { GUEST_USER_ID, MemoryRepo } from './repo.ts';
import type { Repo } from './repo.ts';
import { PgRepo } from './db/pg-repo.ts';
import { migrate } from './db/migrate.ts';
import { JobRunner } from './jobs.ts';
import { LiveAi, MockAi } from './ai/service.ts';
import { openAiCaller } from './ai/openai.ts';
import { MockMusicProvider, mockAudioUrls } from './music/mock.ts';
import { ElevenLabsMusicProvider } from './music/elevenlabs.ts';
import { AceStepClient, AceStepMusicProvider } from './music/acestep.ts';
import { StemSplitClient } from './music/split.ts';
import { StemVariants } from './music/variants.ts';
import type { MusicProvider } from './music/provider.ts';
import { mockSongs } from './shared.ts';
import { createStorage } from './storage/index.ts';
import { setBillingEnabled } from './billing.ts';

try {
  process.loadEnvFile('.env');
} catch {
  // no .env: use the process environment
}

const config = loadConfig();
setBillingEnabled(config.billingEnabled);

const demoSongs = config.seedDemoData ? mockSongs.map((s) => ({ ...s, audio: mockAudioUrls(config.publicBaseUrl, s) })) : [];

async function openRepo(): Promise<{ repo: Repo; label: string }> {
  if (!config.databaseUrl) return { repo: new MemoryRepo({ songs: demoSongs }), label: 'memory' };
  const pool = new pg.Pool({ connectionString: config.databaseUrl, max: 10 });
  await migrate(pool);
  const repo = new PgRepo(pool);
  // Give the guest user the demo songs the first time (or again once they've all been deleted).
  if (demoSongs.length && !(await repo.listSongs(GUEST_USER_ID)).length) {
    for (const s of demoSongs) if (!(await repo.getSongById(s.id))) await repo.saveSong(GUEST_USER_ID, s);
  }
  return { repo, label: 'postgres' };
}

const { repo, label: storage } = await openRepo();

const audioStorage = createStorage(config);

const stemSplit = config.stemSplitUrl ? new StemSplitClient({ baseUrl: config.stemSplitUrl, apiKey: config.stemSplitApiKey }) : undefined;
const stemVariants = stemSplit ? new StemVariants(audioStorage, stemSplit) : undefined;

function makeMusicProvider(): MusicProvider {
  if (config.musicProvider === 'elevenlabs') return new ElevenLabsMusicProvider(config.elevenLabsApiKey);
  if (config.musicProvider === 'acestep') {
    return new AceStepMusicProvider(
      new AceStepClient({ baseUrl: config.aceStepUrl!, apiKey: config.aceStepApiKey }),
      stemSplit!,
      audioStorage,
      stemVariants,
    );
  }
  return new MockMusicProvider(config.publicBaseUrl);
}
const provider = makeMusicProvider();

// The Anthropic client is only constructed in live mode, so mock mode can never make a paid call.
function makeAi() {
  if (config.aiMode !== 'live') return new MockAi();
  if (config.aiProvider === 'openai') return new LiveAi(openAiCaller({ apiKey: config.openAiApiKey!, model: config.openAiModel }), 'openai');
  return new LiveAi(new Anthropic());
}
const ai = makeAi();

const app = createApp({
  repo,
  ai,
  jobs: new JobRunner(repo, provider),
  config,
  musicProviderName: provider.name,
  storage: audioStorage,
  maxAudioBytes: config.maxAudioBytes,
  stemVariants,
});

serve({ fetch: app.fetch, port: config.port }, (info) => {
  console.log(`SongMate API on http://localhost:${info.port}  (AI: ${ai instanceof LiveAi ? `live/${ai.provider}` : ai.mode}, music: ${provider.name}, storage: ${storage}, audio: ${audioStorage.name}, seed: ${config.seedDemoData}, billing: ${config.billingEnabled ? 'on' : 'off (all free)'})`);
});
