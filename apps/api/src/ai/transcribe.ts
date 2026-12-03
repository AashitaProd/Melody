import { HttpError } from '../errors.ts';
import { statusError } from './openai.ts';

/** Override with OPENAI_TRANSCRIBE_MODEL (gpt-4o-mini-transcribe costs half, and is weaker in Indian languages). */
export const DEFAULT_TRANSCRIBE_MODEL = 'gpt-4o-transcribe';
const TIMEOUT_MS = 60_000;

export interface SpeechClip {
  bytes: Uint8Array;
  type: string;
  ext: string;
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

/** OpenAI's /audio/transcriptions. No `language` is sent, so the model hears which one it is. */
export function openAiTranscriber(opts: TranscriberOptions): Transcriber {
  const model = opts.model || DEFAULT_TRANSCRIBE_MODEL;
  const baseUrl = (opts.baseUrl ?? 'https://api.openai.com/v1').replace(/\/$/, '');
  const doFetch = opts.fetch ?? globalThis.fetch;

  return async (clip) => {
    const form = new FormData();
    // OpenAI tells the format from the file name.
    form.set('file', new Blob([new Uint8Array(clip.bytes)], { type: clip.type }), `speech.${clip.ext}`);
    form.set('model', model);
    form.set('response_format', 'json');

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
    return body.text.trim();
  };
}
