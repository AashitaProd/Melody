/**
 * The AI voices for "change singer". Each is a short recording of a singer who does not exist, made
 * once on the GPU box (voices-cli.ts) and kept in storage. Only these and the user's own consented
 * voice can be used: never a real artist's.
 */
import type { AudioStorage } from '../storage/storage.ts';

export interface AiVoice {
  id: string;
  name: string;
  description: string;
  /** What the voice sounds like, for the music model. */
  caption: string;
}

export const AI_VOICES: readonly AiVoice[] = [
  { id: 'kabir', name: 'Kabir', description: 'Warm, deep male voice', caption: 'warm deep male baritone lead vocal, close microphone, dry vocal, solo, sparse soft piano' },
  { id: 'arjun', name: 'Arjun', description: 'Clear, light male voice', caption: 'clear light male tenor lead vocal, close microphone, dry vocal, solo, sparse acoustic guitar' },
  { id: 'veer', name: 'Veer', description: 'Rough, powerful male voice', caption: 'raspy gravelly low male baritone rock lead vocal, deep chest voice, close microphone, dry vocal, solo, sparse electric guitar' },
  { id: 'meera', name: 'Meera', description: 'Sweet, high female voice', caption: 'sweet high female soprano lead vocal, close microphone, dry vocal, solo, sparse soft piano' },
  { id: 'anaya', name: 'Anaya', description: 'Soft, breathy female voice', caption: 'soft breathy female lead vocal, intimate, close microphone, dry vocal, solo, sparse acoustic guitar' },
  { id: 'zoya', name: 'Zoya', description: 'Rich, soulful female voice', caption: 'rich soulful female alto lead vocal, close microphone, dry vocal, solo, sparse electric piano' },
];

export const voiceKey = (id: string) => `voices/${id}.mp3`;

export interface VoiceChoice {
  id: string;
  name: string;
  description: string;
  /** A sample to listen to. */
  url: string;
}

/** The AI voices whose recording exists on this server. */
export async function listVoices(storage: AudioStorage, urlFor: (key: string) => string): Promise<VoiceChoice[]> {
  const out: VoiceChoice[] = [];
  for (const { id, name, description } of AI_VOICES) {
    if (await storage.get(voiceKey(id))) out.push({ id, name, description, url: urlFor(voiceKey(id)) });
  }
  return out;
}
