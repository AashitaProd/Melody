import { test } from 'node:test';
import assert from 'node:assert/strict';
import { MemoryRepo } from '../src/repo.ts';
import { JobRunner } from '../src/jobs.ts';
import type { MusicProvider } from '../src/music/provider.ts';
import { mockSongs } from '../src/shared.ts';
import type { LyricLine, Song } from '../src/shared.ts';
import { sleep } from './helpers.ts';

const wordsOf = (l: LyricLine, from: number) => l.text.split(/\s+/).map((_, i) => ({ startMs: from + i * 300, endMs: from + i * 300 + 250 }));

/** A song that was made before, with word times measured on its old audio. */
async function songWithOldWords() {
  const repo = new MemoryRepo();
  const user = await repo.createGuest();
  const song: Song = structuredClone(mockSongs[0]);
  song.id = 'song-words';
  song.lines = song.lines.map((l) => ({ ...l, id: `song-words-${l.id}`, words: wordsOf(l, l.startMs) }));
  await repo.saveSong(user.id, song);
  return { repo, user, song };
}

async function remake(provider: MusicProvider) {
  const { repo, user, song } = await songWithOldWords();
  await new JobRunner(repo, provider).startGeneration(user.id, song);
  for (let i = 0; i < 300; i++) {
    const now = await repo.getSong(user.id, song.id);
    if (now?.status === 'ready') return { before: song, after: now };
    await sleep(10);
  }
  throw new Error('timed out');
}

test('new audio brings its own word times; a line it did not time keeps its times', async () => {
  const provider: MusicProvider = {
    name: 'fake',
    async generate(song) {
      // The first line is timed with words, the second without, the rest not at all.
      const [a, b] = song.lines;
      return { audio: { full: 'https://x.test/f.mp3' }, lines: [{ ...a, startMs: 5000, words: wordsOf(a, 5000) }, { ...b, startMs: 9000, words: undefined }] };
    },
  };
  const { before, after } = await remake(provider);
  assert.deepEqual(after.lines[0].words, wordsOf(before.lines[0], 5000));
  assert.equal(after.lines[1].startMs, 9000);
  assert.equal('words' in after.lines[1], false, 'old word times do not outlive the audio they were measured on');
  assert.deepEqual(after.lines[2], before.lines[2]);
});
