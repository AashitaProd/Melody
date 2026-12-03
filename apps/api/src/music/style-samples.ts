/**
 * Short sung samples, one per style and mood, so people can listen before they choose. Made once on
 * the GPU box (samples-cli.ts), kept in AudioStorage under style-samples/ and listed by
 * GET /api/style-samples. A style and mood with no clip is left out of the list.
 */
import { GENRES, MOODS, newSong, relayoutSong } from '../shared.ts';
import type { Genre, Language, Mood, Song } from '../shared.ts';
import type { AudioStorage } from '../storage/storage.ts';
import { MEDIA_ROUTE_PREFIX } from '../storage/storage.ts';

export const sampleKey = (genre: Genre, mood: Mood) => `style-samples/${genre}-${mood}.mp3`;
const MANIFEST_KEY = 'style-samples/index.json';

/** Style → mood → a short content hash, which changes the URL when a clip is made again. */
export type SampleManifest = Partial<Record<Genre, Partial<Record<Mood, string>>>>;
/** Style → mood → the clip's path on this API. */
export type StyleSamples = Partial<Record<Genre, Partial<Record<Mood, string>>>>;

export async function readManifest(storage: AudioStorage): Promise<SampleManifest> {
  const obj = await storage.get(MANIFEST_KEY);
  if (!obj) return {};
  try {
    const v = JSON.parse(Buffer.from(obj.bytes).toString('utf8')) as unknown;
    return v && typeof v === 'object' && !Array.isArray(v) ? (v as SampleManifest) : {};
  } catch {
    return {};
  }
}

export async function writeManifest(storage: AudioStorage, manifest: SampleManifest): Promise<void> {
  await storage.put(MANIFEST_KEY, Buffer.from(JSON.stringify(manifest)), 'application/json');
}

export async function listSamples(storage: AudioStorage): Promise<StyleSamples> {
  const manifest = await readManifest(storage);
  const out: StyleSamples = {};
  for (const genre of GENRES) {
    for (const mood of MOODS) {
      const hash = manifest[genre]?.[mood];
      if (hash) (out[genre] ??= {})[mood] = `${MEDIA_ROUTE_PREFIX}${sampleKey(genre, mood)}?v=${encodeURIComponent(hash)}`;
    }
  }
  return out;
}

// ---------- what each clip is ----------

/** The language each sample is sung in: what the style is usually sung in, of the languages we offer. */
const SAMPLE_LANGUAGE: Partial<Record<Genre, Language>> = {
  bollywood: 'hindi', bollywoodRomantic: 'hindi', bollywoodDance: 'hindi', bollywood90s: 'hindi', retroBollywood: 'hindi',
  ghazal: 'hindi', filmiGhazal: 'hindi', modernGhazal: 'hindi', sufiGhazal: 'hindi', qawwali: 'hindi', sufiRock: 'hindi',
  garba: 'hindi', rajasthaniFolk: 'hindi', baul: 'hindi', hindustani: 'hindi', thumri: 'hindi', bhajan: 'hindi', indianFusion: 'hindi',
  bhangra: 'punjabi', punjabiPop: 'punjabi',
};

type SampleLyrics = Record<Mood, [string, string]>;

/** Two lines a mood, written for these clips. Hindi is in Devanagari and Punjabi in Latin letters, like the app's lyrics. */
const LYRICS: Record<'english' | 'hindi' | 'punjabi', SampleLyrics> = {
  english: {
    happy: ['Sunlight dancing on the floor', 'I could not ask for any more'],
    sad: ['Empty chair beside the door', 'You do not come here anymore'],
    romantic: ['Hold me close beneath the moon', 'Let the night not end too soon'],
    energetic: ['Feel the fire, feel the beat', 'Raise it up and move your feet'],
    calm: ['Slow the river, soft the light', 'Rest your heart with me tonight'],
    nostalgic: ['Old photographs in summer air', 'I close my eyes and I am there'],
    hopeful: ['After every night of rain', 'Morning finds the road again'],
  },
  hindi: {
    happy: ['खिली खिली सी धूप है', 'ये दिल भी आज झूमता'],
    sad: ['सूना सूना आँगन है', 'तेरी राह ये दिल देखता'],
    romantic: ['तेरी बाहों में ये रात', 'चुपके से कहे दिल की बात'],
    energetic: ['उठो चलो कि वक़्त है', 'ये दिल ज़रा भी न रुके'],
    calm: ['धीमी धीमी ये हवा', 'मन को मेरे छू गई'],
    nostalgic: ['वो पुरानी गलियाँ याद हैं', 'वो बचपन के दिन याद हैं'],
    hopeful: ['रात के बाद सवेरा है', 'नया उजाला मेरा है'],
  },
  punjabi: {
    happy: ['Khushiyan di aayi bahaar', 'Nachda ae saara sansaar'],
    sad: ['Sunna sunna ae vehda', 'Tere bina dil nahi lagda'],
    romantic: ['Tere naal hi meri raat', 'Sun le mere dil di baat'],
    energetic: ['Aao saare ral ke nachiye', 'Dhol di taal te gaaiye'],
    calm: ['Thandi thandi pave hawa', 'Dil nu mere mile sukoon'],
    nostalgic: ['Yaad aundian ne oh galiyan', 'Pind diyan oh raahaan'],
    hopeful: ['Raat ton baad savera ae', 'Navaan sooraj mera ae'],
  },
};

/**
 * The song a clip is cut from: a solo at the form's starting tempo, so it sounds like what the app
 * makes. It is twice the clip's length and sings the lines twice, because a 16 s song comes out as
 * 4 s of singing between an intro and silence.
 */
export function sampleSong(genre: Genre, mood: Mood): Song {
  const language = SAMPLE_LANGUAGE[genre] ?? 'english';
  const base = newSong({ thoughts: 'style sample', mood, genre, language, tempo: 'medium', isDuet: false, instruments: [] });
  const words = LYRICS[language as keyof typeof LYRICS][mood];
  const lines = (['verse', 'chorus'] as const).flatMap((section) =>
    words.map((text, i) => ({ id: `${section}-${i}`, section, text, part: 'both' as const, startMs: 0, endMs: 0, notes: [] })),
  );
  return { ...relayoutSong({ ...base, lines }), id: `sample-${genre}-${mood}`, durationMs: SAMPLE_SECONDS * 2000 };
}

export const SAMPLE_SECONDS = 16;
/** A second of the vocal track louder than this has singing in it. */
const SINGING_DB = -35;

/** The `SAMPLE_SECONDS` stretch with the most singing, from the vocal track's loudness in each second. */
export function bestWindow(vocalDb: readonly number[]): { startSec: number; singingSec: number } {
  let best = { startSec: 0, singingSec: -1 };
  for (let start = 0; start <= Math.max(0, vocalDb.length - SAMPLE_SECONDS); start++) {
    const singingSec = vocalDb.slice(start, start + SAMPLE_SECONDS).filter((d) => d > SINGING_DB).length;
    // Of equal stretches take the one that starts a second before the singing does.
    const leadIn = singingSec > 0 && (vocalDb[start] ?? 0) <= SINGING_DB && (vocalDb[start + 1] ?? -99) > SINGING_DB;
    if (singingSec > best.singingSec || (singingSec === best.singingSec && leadIn)) best = { startSec: start, singingSec };
  }
  return best;
}
