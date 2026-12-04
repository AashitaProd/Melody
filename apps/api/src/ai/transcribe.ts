import { HttpError } from '../errors.ts';
import { statusError } from './openai.ts';

/** Override with OPENAI_TRANSCRIBE_MODEL (gpt-4o-mini-transcribe costs half, and is weaker in Indian languages). */
export const DEFAULT_TRANSCRIBE_MODEL = 'gpt-4o-transcribe';
const TIMEOUT_MS = 60_000;

/**
 * The script Hindi / Urdu speech is written in. Both sound the same, so the model picks one at
 * random without a hint. `devanagari` (the default): Hindi letters. `urdu`: Urdu letters, for
 * shayari written in Urdu. `auto`: whatever the model hears.
 */
export const SPEECH_SCRIPTS = ['devanagari', 'urdu', 'auto'] as const;
export type SpeechScript = (typeof SPEECH_SCRIPTS)[number];

export const isSpeechScript = (v: unknown): v is SpeechScript => SPEECH_SCRIPTS.includes(v as SpeechScript);

export interface SpeechClip {
  bytes: Uint8Array;
  type: string;
  ext: string;
  /** Default `devanagari`. */
  script?: SpeechScript;
}

/** Speech to text, in the language that was spoken. Empty when nothing was said. */
export type Transcriber = (clip: SpeechClip) => Promise<string>;

export interface TranscriberOptions {
  apiKey: string;
  model?: string;
  /** Override for tests or a proxy; defaults to https://api.openai.com/v1. */
  baseUrl?: string;
  fetch?: typeof globalThis.fetch;
}

// Arabic-script letters (Urdu, Arabic, Persian), with the presentation forms.
const ARABIC = /[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]/u;
const DEVANAGARI = /[\u0900-\u097F\uA8E0-\uA8FF]/u;

export const hasArabicScript = (text: string) => ARABIC.test(text);
export const hasDevanagari = (text: string) => DEVANAGARI.test(text);

/** Guides the model; it is not text to write down. Kept short: a long prompt can leak into the words. */
const PROMPTS: Record<Exclude<SpeechScript, 'auto'>, string> = {
  devanagari:
    'Transcribe in the spoken language; never translate. Hindi in Devanagari script, not Urdu script. English words (like song, please, best friend) in Latin letters, even inside a Hindi sentence.',
  urdu: 'Transcribe in the spoken language; never translate. Urdu and Hindi in Urdu script, not Devanagari. English words (like song, please, best friend) in Latin letters, even inside an Urdu sentence.',
};

const words = (s: string) => s.toLowerCase().match(/[\p{L}\p{M}\p{N}']+/gu) ?? [];

/** The model wrote (part of) its prompt down, which it does when it hears no words: 4 words in a row from it. */
export function echoesPrompt(text: string, prompt: string): boolean {
  const p = ` ${words(prompt).join(' ')} `;
  const w = words(text);
  for (let i = 0; i + 4 <= w.length; i++) if (p.includes(` ${w.slice(i, i + 4).join(' ')} `)) return true;
  return false;
}

/** The script came out wrong: ask again naming the language, which fixes the script. */
function wrongScript(text: string, script: SpeechScript): 'hi' | 'ur' | null {
  if (script === 'devanagari' && hasArabicScript(text)) return 'hi';
  if (script === 'urdu' && hasDevanagari(text)) return 'ur';
  return null;
}

/**
 * OpenAI's /audio/transcriptions. No `language` is sent, so the model hears which one it is; a
 * prompt asks for Hindi in Devanagari (or Urdu script when the clip asks for it). When the answer
 * is still in the other script, it is asked once more with the language named.
 */
export function openAiTranscriber(opts: TranscriberOptions): Transcriber {
  const model = opts.model || DEFAULT_TRANSCRIBE_MODEL;
  const baseUrl = (opts.baseUrl ?? 'https://api.openai.com/v1').replace(/\/$/, '');
  const doFetch = opts.fetch ?? globalThis.fetch;

  const ask = async (clip: SpeechClip, script: SpeechScript, language?: 'hi' | 'ur'): Promise<string> => {
    const form = new FormData();
    // OpenAI tells the format from the file name.
    form.set('file', new Blob([new Uint8Array(clip.bytes)], { type: clip.type }), `speech.${clip.ext}`);
    form.set('model', model);
    form.set('response_format', 'json');
    if (script !== 'auto') form.set('prompt', PROMPTS[script]);
    if (language) form.set('language', language);

    let res: Response;
    try {
      res = await doFetch(`${baseUrl}/audio/transcriptions`, {
        method: 'POST',
        headers: { authorization: `Bearer ${opts.apiKey}` },
        body: form,
        signal: AbortSignal.timeout(TIMEOUT_MS),
      });
    } catch (err) {
      console.error(`[ai] transcribe: connection error: ${(err as Error).message}`);
      throw new HttpError(503, 'ai_unavailable', "Couldn't reach the AI service. Please try again.");
    }
    if (res.status === 400) {
      console.error(`[ai] transcribe: OpenAI error 400: ${(await res.text().catch(() => '')).slice(0, 300)}`);
      throw new HttpError(422, 'audio_unreadable', "We couldn't understand that recording. Please try again.");
    }
    if (!res.ok) throw await statusError(res, 'transcribe', model);

    const body = (await res.json().catch(() => null)) as { text?: unknown } | null;
    if (typeof body?.text !== 'string') throw new HttpError(502, 'ai_bad_output', 'The AI returned an answer we could not read. Please try again.');
    const text = body.text.trim();
    return script !== 'auto' && echoesPrompt(text, PROMPTS[script]) ? '' : text;
  };

  return async (clip) => {
    const script = clip.script ?? 'devanagari';
    const text = await ask(clip, script);
    const language = wrongScript(text, script);
    if (!language) return text;
    try {
      const again = await ask(clip, script, language);
      // Keep the first answer when the second one is no better (or empty).
      return again && !wrongScript(again, script) ? again : text;
    } catch (err) {
      console.error(`[ai] transcribe: retry in ${language} failed: ${(err as Error).message}`);
      return text;
    }
  };
}
