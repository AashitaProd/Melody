/**
 * Finds the lyric lines in the words Whisper wrote down. Only consonants are compared, as sounds, so
 * the same word matches in Devanagari, Gurmukhi and English letters, and however it is split.
 */

import { syllableCount } from '../shared.ts';

export interface HeardWord {
  text: string;
  startMs: number;
  endMs: number;
}

export interface WordMatch {
  /** 0..1, how much of the line was heard. */
  share: number;
  startMs: number;
  endMs: number;
}

const SOUNDS: Record<string, string> = {};
for (const [sound, letters] of [
  ['k', 'कखਕਖ'], ['g', 'गघਗਘ'], ['c', 'चछਚਛ'], ['j', 'जझਜਝ'], ['t', 'टठतथਟਠਤਥ'], ['d', 'डढदधਡਢਦਧ'], ['n', 'नणङञਨਣਙਞ'],
  ['p', 'पफਪਫ'], ['b', 'बभਬਭ'], ['m', 'मਮ'], ['r', 'रਰੜ'], ['l', 'लळਲ'], ['v', 'वਵ'], ['s', 'सशषਸ'],
]) for (const letter of letters) SOUNDS[letter] = sound;

/** The consonant sounds of a word; h, y and nasal marks come and go, so they are left out. */
export function consonants(word: string): string {
  const text = word
    .normalize('NFD')
    .toLowerCase()
    .replace(/[डढ]़/g, 'र')
    .replace(/tion/g, 'sn').replace(/ght/g, 't').replace(/ch+/g, 'C').replace(/sh/g, 's').replace(/ph/g, 'p').replace(/x/g, 'ks')
    .replace(/c(?=[eiy])/g, 's').replace(/[cq]/g, 'k').replace(/f/g, 'p').replace(/z/g, 'j').replace(/w/g, 'v').replace(/C/g, 'c');
  let out = '';
  for (const ch of text) {
    const sound = SOUNDS[ch] ?? (/[kgcjtdnpbmrlvs]/.test(ch) ? ch : '');
    if (sound && out.at(-1) !== sound) out += sound;
  }
  return out;
}

const CLOSE = new Set(['kg', 'td', 'pb', 'cj', 'bv', 'dr', 'cs', 'mn', 'js', 'tr', 'pv'].flatMap((p) => [p, p[1] + p[0]]));
const alike = (a: string, b: string) => (a === b ? 1 : CLOSE.has(a + b) ? 0.3 : -1);
const OPEN = -1.2;
const EXTEND = -0.15;
/** Words of a line further apart than this are not one line. */
const SPLIT_MS = 3000;
/** Whisper stretches a line's first word back over the silence before it; a syllable takes at most this. */
const FIRST_SYLLABLE_MS = 300;

/** For each line, where its words were heard (in order); undefined when none were. */
export function matchWords(texts: string[], words: HeardWord[]): (WordMatch | undefined)[] {
  const a = texts.flatMap((text, line) => text.split(/\s+/).flatMap((w) => [...consonants(w)].map((sound) => ({ sound, line }))));
  const b = words.flatMap((word) => [...consonants(word.text)].map((sound) => ({ sound, word })));
  const n = a.length;
  const m = b.length;
  // Global alignment with cheap long gaps. State 0: paired, 1: lyric not heard, 2: heard, not in the lyrics.
  const score = [0, 1, 2].map(() => Array.from({ length: n + 1 }, () => new Float64Array(m + 1).fill(-Infinity)));
  const prev = [0, 1, 2].map(() => Array.from({ length: n + 1 }, () => new Int8Array(m + 1).fill(-1)));
  score[0][0][0] = 0;
  const step = (to: number, i: number, j: number, pi: number, pj: number, add: (from: number) => number) => {
    for (let from = 0; from < 3; from++) {
      const v = score[from][pi][pj] + add(from);
      if (v > score[to][i][j]) {
        score[to][i][j] = v;
        prev[to][i][j] = from;
      }
    }
  };
  for (let i = 0; i <= n; i++)
    for (let j = 0; j <= m; j++) {
      if (i && j) step(0, i, j, i - 1, j - 1, () => alike(a[i - 1].sound, b[j - 1].sound));
      if (i) step(1, i, j, i - 1, j, (from) => (from === 1 || (i === 1 && j === 0) ? EXTEND : OPEN));
      if (j) step(2, i, j, i, j - 1, (from) => (from === 2 || (i === 0 && j === 1) ? EXTEND : OPEN));
    }
  const hits: HeardWord[][] = texts.map(() => []);
  let i = n;
  let j = m;
  let k = [0, 1, 2].reduce((x, y) => (score[y][n][m] > score[x][n][m] ? y : x));
  while (i > 0 || j > 0) {
    const from = prev[k][i][j];
    if (k === 0 && alike(a[i - 1].sound, b[j - 1].sound) > 0) hits[a[i - 1].line].unshift(b[j - 1].word);
    if (k !== 2) i--;
    if (k !== 1) j--;
    k = from;
  }
  return texts.map((_, line) => {
    // The longest run of hits with no long break; a stray word far away doesn't count.
    const runs: HeardWord[][] = [];
    for (const w of hits[line]) {
      const run = runs.at(-1);
      if (run && w.startMs - run.at(-1)!.endMs < SPLIT_MS) run.push(w);
      else runs.push([w]);
    }
    const run = runs.sort((x, y) => y.length - x.length)[0];
    if (!run) return undefined;
    const startMs = Math.max(run[0].startMs, run[0].endMs - syllableCount(run[0].text) * FIRST_SYLLABLE_MS);
    return { share: run.length / a.filter((x) => x.line === line).length, startMs, endMs: run.at(-1)!.endMs };
  });
}
