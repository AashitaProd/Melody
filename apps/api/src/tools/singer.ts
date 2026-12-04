/** Change singer: the vocals re-sung in the user's own voice or an AI voice (Seed-VC). */
import { readFile } from 'node:fs/promises';
import { z } from 'zod';
import { HttpError } from '../errors.ts';
import { OWN_VOICE_ERROR_PREFIX, OwnVoiceConverter, OwnVoiceError } from '../music/own-voice.ts';
import type { StemSplitClient } from '../music/split.ts';
import type { Repo } from '../repo.ts';
import type { AudioStorage } from '../storage/storage.ts';
import { ToolError } from './audio.ts';
import type { Tool } from './runner.ts';
import { AI_VOICES, voiceKey } from './voices.ts';

/** The user's own voice, among the voice ids. */
export const MY_VOICE = 'mine';

const ParamsSchema = z.object({
  voice: z.string().min(1).max(40),
  /** Moves the new singer up or down; 0 lets the voice service fit the pitch to the voice. */
  semitones: z.number().int().min(-12).max(12).default(0),
});

interface Deps {
  repo: Pick<Repo, 'getVoiceProfile'>;
  storage: AudioStorage;
  splitter: Pick<StemSplitClient, 'splitAudio' | 'convert' | 'download'>;
  converter?: Pick<OwnVoiceConverter, 'prepareReference'>;
}

export function singerTool(deps: Deps): Tool {
  const converter = deps.converter ?? new OwnVoiceConverter(deps.splitter as StemSplitClient, deps.storage);

  /** Where the voice's recording is. */
  const recordingUrl = async (userId: string, voice: string): Promise<string> => {
    if (voice === MY_VOICE) {
      const profile = await deps.repo.getVoiceProfile(userId);
      if (!profile?.consentVerified || !profile.consentAudioUrl) {
        throw new HttpError(409, 'no_voice_recording', 'Take the voice test first, so the song can be sung in your voice.');
      }
      return profile.consentAudioUrl;
    }
    if (!AI_VOICES.some((v) => v.id === voice) || !(await deps.storage.get(voiceKey(voice)))) {
      throw new HttpError(404, 'not_found', 'This voice is not available. Please pick another.');
    }
    return voiceKey(voice);
  };

  return {
    id: 'singer',
    gpu: true,
    async parse(raw, userId) {
      const p = ParamsSchema.parse(raw);
      await recordingUrl(userId, p.voice);
      return p;
    },
    async run(ctx) {
      const { voice, semitones } = ctx.run.params as z.infer<typeof ParamsSchema>;
      const source = await recordingUrl(ctx.run.userId, voice);
      try {
        ctx.progress('Preparing the voice', 8);
        const reference =
          voice === MY_VOICE
            ? await converter.prepareReference(source)
            : // prepareReference takes URLs, so the AI voice's key is looked up through its own storage view.
              await new OwnVoiceConverter(deps.splitter as StemSplitClient, { get: (k) => deps.storage.get(k), keyForUrl: (k) => k }).prepareReference(source);
        ctx.progress('Separating vocals and music', 15);
        const split = await deps.splitter.splitAudio(await readFile(ctx.input), 'audio/flac');
        ctx.progress('Singing it in the new voice', 35);
        const made = await deps.splitter.convert(split.id, reference, { semitones });
        ctx.progress('Saving', 90);
        if (!made.tracks.full) throw new Error('the voice service returned no mixed track');
        const durationMs = split.durationMs;
        await ctx.put({ id: 'full', label: 'New singer', durationMs }, await deps.splitter.download(made.tracks.full), 'mp3');
        await ctx.put({ id: 'vocals', label: 'New vocals only', durationMs }, await deps.splitter.download(made.tracks.vocals), 'mp3');
        const instrumental = split.tracks.instrumental;
        if (instrumental) await ctx.put({ id: 'instrumental', label: 'Music only', durationMs }, await deps.splitter.download(instrumental), 'mp3');
      } catch (err) {
        if (err instanceof OwnVoiceError) throw new ToolError(sentence(err.message.replace(OWN_VOICE_ERROR_PREFIX, '')));
        throw err;
      }
    },
  };
}

const sentence = (s: string) => s.charAt(0).toUpperCase() + s.slice(1);
