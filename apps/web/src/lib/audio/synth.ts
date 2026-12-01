"use client";

/**
 * Song playback for the studio.
 *
 * When the API has generated audio (`song.audio.instrumental` + `maleVocal` / `femaleVocal`),
 * those stems are played with AudioBufferSourceNodes: the instrumental, the partner's vocal,
 * and optionally a quiet guide of your own part.
 *
 * Otherwise (no audio yet, stems failed to load, or transpose/tempo changed, which a plain
 * buffer can't do without also changing the other) it falls back to a Web Audio synth:
 * a soft pad + bass + light kick/click at song.bpm, and an oscillator "guide vocal"
 * for every melody note.
 */
import { isUserLine, midiToHz, type Part, type SingChoice, type Song } from "@songmate/shared";
import { getAudioContext } from "./mic";

export type Timbre = Part | "pure";

interface Voice {
  osc: OscillatorNode[];
}

/** Schedules one sung note. Returns the nodes so they can be stopped early. */
function scheduleVoice(
  ctx: AudioContext,
  dest: AudioNode,
  midi: number,
  start: number,
  dur: number,
  gain: number,
  timbre: Timbre,
): Voice {
  const freq = midiToHz(midi);
  const out = ctx.createGain();
  out.gain.setValueAtTime(0, start);
  const attack = Math.min(0.05, dur * 0.3);
  const release = Math.min(0.12, dur * 0.4);
  out.gain.linearRampToValueAtTime(gain, start + attack);
  out.gain.setValueAtTime(gain, Math.max(start + attack, start + dur - release));
  out.gain.linearRampToValueAtTime(0, start + dur);

  const filter = ctx.createBiquadFilter();
  filter.type = "lowpass";
  filter.frequency.value = timbre === "male" ? 1300 : timbre === "female" ? 2400 : timbre === "both" ? 1800 : 4000;
  filter.Q.value = 0.8;
  filter.connect(out);
  out.connect(dest);

  // Vibrato that fades in, like a held sung note.
  const lfo = ctx.createOscillator();
  lfo.frequency.value = 5.4;
  const lfoGain = ctx.createGain();
  lfoGain.gain.setValueAtTime(0, start);
  lfoGain.gain.linearRampToValueAtTime(timbre === "pure" ? 0 : 14, start + Math.min(0.35, dur));
  lfo.connect(lfoGain);

  const types: OscillatorType[] = timbre === "pure" ? ["sine", "triangle"] : ["sawtooth", "triangle"];
  const osc = types.map((type, i) => {
    const o = ctx.createOscillator();
    o.type = type;
    o.frequency.value = freq;
    o.detune.value = i === 0 ? -4 : 4;
    lfoGain.connect(o.detune);
    const g = ctx.createGain();
    g.gain.value = i === 0 ? (timbre === "pure" ? 0.8 : 0.35) : 0.65;
    o.connect(g);
    g.connect(filter);
    o.start(start);
    o.stop(start + dur + 0.05);
    return o;
  });
  lfo.start(start);
  lfo.stop(start + dur + 0.05);
  return { osc: [...osc, lfo] };
}

/** Plays a single reference note right now (used by the coach's pitch-match exercise). */
export async function playNote(midi: number, durSec = 1.4, gain = 0.22): Promise<void> {
  const ctx = await getAudioContext();
  scheduleVoice(ctx, ctx.destination, midi, ctx.currentTime + 0.03, durSec, gain, "pure");
}

export type PlaybackSource = "stems" | "synth";

interface Stems {
  instrumental: AudioBuffer;
  male?: AudioBuffer;
  female?: AudioBuffer;
}

async function fetchArrayBuffer(url: string): Promise<ArrayBuffer> {
  const res = await fetch(url);
  if (!res.ok) throw new Error(`Audio ${res.status}`);
  return res.arrayBuffer();
}

export interface PlayerOptions {
  choice: SingChoice;
  transpose: number;
  /** Playback rate: 0.75–1.25. Pitch is unchanged. */
  tempo: number;
  /** Quiet guide for the user's own lines. */
  guideOwn: boolean;
  click: boolean;
  /** Use the generated stems when they are usable (default true). */
  preferStems?: boolean;
}

const MAJOR_TRIADS = {
  I: [0, 4, 7],
  IV: [5, 9, 12],
  vi: [-3, 0, 4],
};

export class SongPlayer {
  private ctx: AudioContext | null = null;
  private bus: GainNode | null = null;
  private nodes: AudioScheduledSourceNode[] = [];
  private ctxStart = 0;
  private songStart = 0;
  private rangeEnd = 0;
  private stemData: Promise<{ instrumental: ArrayBuffer; male?: ArrayBuffer; female?: ArrayBuffer } | null> | null = null;
  private stems: Stems | null = null;
  private stemsFailed = false;
  playing = false;
  /** What the last play() used. */
  source: PlaybackSource = "synth";

  constructor(
    private song: Song,
    public opts: PlayerOptions,
  ) {
    this.rangeEnd = song.durationMs;
  }

  /** True when the song has generated stems we can try to play. */
  get hasStems(): boolean {
    return Boolean(this.song.audio?.instrumental) && !this.stemsFailed;
  }

  /** Stems play at original key and speed only; anything else uses the synth. */
  get stemsUsable(): boolean {
    return this.hasStems && this.opts.preferStems !== false && this.opts.transpose === 0 && this.opts.tempo === 1;
  }

  /** Starts downloading the stems (decoded on first play). Safe to call repeatedly. */
  preload() {
    const a = this.song.audio;
    if (this.stemData || !a?.instrumental) return;
    const opt = (url?: string) => (url ? fetchArrayBuffer(url).catch(() => undefined) : Promise.resolve(undefined));
    this.stemData = Promise.all([fetchArrayBuffer(a.instrumental), opt(a.maleVocal), opt(a.femaleVocal)])
      .then(([instrumental, male, female]) => ({ instrumental, male, female }))
      .catch(() => {
        this.stemsFailed = true;
        return null;
      });
  }

  private async loadStems(ctx: AudioContext): Promise<Stems | null> {
    if (this.stems) return this.stems;
    this.preload();
    const data = await this.stemData;
    if (!data) return null;
    try {
      const decode = (b?: ArrayBuffer) => (b ? ctx.decodeAudioData(b.slice(0)).catch(() => undefined) : Promise.resolve(undefined));
      const [instrumental, male, female] = await Promise.all([ctx.decodeAudioData(data.instrumental.slice(0)), decode(data.male), decode(data.female)]);
      this.stems = { instrumental, male, female };
      return this.stems;
    } catch {
      this.stemsFailed = true;
      return null;
    }
  }

  /** Current song position in ms (song time, i.e. already corrected for tempo). */
  get positionMs(): number {
    if (!this.playing || !this.ctx) return this.songStart;
    return this.songStart + Math.max(0, this.ctx.currentTime - this.ctxStart) * 1000 * this.opts.tempo;
  }

  get endMs() {
    return this.rangeEnd;
  }

  async play(fromMs: number, toMs = this.song.durationMs) {
    const ctx = await getAudioContext();
    this.ctx = ctx;
    const stems = this.stemsUsable ? await this.loadStems(ctx) : null;
    this.silence();
    const bus = ctx.createGain();
    bus.gain.value = 0.9;
    const comp = ctx.createDynamicsCompressor();
    bus.connect(comp);
    comp.connect(ctx.destination);
    this.bus = bus;
    const t0 = ctx.currentTime + 0.06;
    this.ctxStart = t0;
    this.songStart = fromMs;
    this.rangeEnd = toMs;
    if (stems && this.stemsUsable) {
      this.source = "stems";
      this.scheduleStems(ctx, bus, stems, fromMs, toMs, t0);
    } else {
      this.source = "synth";
      this.schedule(ctx, bus, fromMs, toMs, t0);
    }
    this.playing = true;
  }

  pause() {
    this.songStart = this.positionMs;
    this.playing = false;
    this.silence();
  }

  async seek(ms: number, toMs = this.song.durationMs) {
    if (this.playing) await this.play(ms, toMs);
    else {
      this.songStart = ms;
      this.rangeEnd = toMs;
    }
  }

  /** Changes options; reschedules from the current position if playing. */
  async update(opts: Partial<PlayerOptions>) {
    const pos = this.positionMs;
    this.opts = { ...this.opts, ...opts };
    if (this.playing) await this.play(pos, this.rangeEnd);
    else this.songStart = pos;
  }

  dispose() {
    this.playing = false;
    this.silence();
  }

  private silence() {
    const bus = this.bus;
    if (bus && this.ctx) {
      const now = this.ctx.currentTime;
      bus.gain.cancelScheduledValues(now);
      bus.gain.setValueAtTime(bus.gain.value, now);
      bus.gain.linearRampToValueAtTime(0, now + 0.03);
      setTimeout(() => bus.disconnect(), 80);
    }
    for (const n of this.nodes) {
      try {
        n.stop((this.ctx?.currentTime ?? 0) + 0.05);
      } catch {
        // already stopped
      }
    }
    this.nodes = [];
    this.bus = null;
  }

  private scheduleStems(ctx: AudioContext, bus: GainNode, stems: Stems, from: number, to: number, t0: number) {
    const { choice, guideOwn, click } = this.opts;
    const play = (buf: AudioBuffer | undefined, gain: number) => {
      if (!buf || gain <= 0 || from / 1000 >= buf.duration) return;
      const src = ctx.createBufferSource();
      src.buffer = buf;
      const g = ctx.createGain();
      g.gain.value = gain;
      src.connect(g);
      g.connect(bus);
      src.start(t0, from / 1000, Math.max(0, Math.min(buf.duration - from / 1000, (to - from) / 1000)));
      this.nodes.push(src);
    };
    play(stems.instrumental, 0.8);
    // Partner = the other part's vocal. For "both"/"solo" you sing everything, so vocals are guide-only.
    const own = guideOwn ? 0.25 : 0;
    play(stems.male, choice === "female" ? 0.9 : own);
    play(stems.female, choice === "male" ? 0.9 : own);
    if (click) {
      const beatMs = 60000 / this.song.bpm;
      for (let b = Math.ceil(from / beatMs); b * beatMs < to; b++) this.nodes.push(this.click(ctx, bus, t0 + (b * beatMs - from) / 1000, b % 4 === 0));
    }
  }

  /** Chord root (major tonic, in MIDI) for each bar, following the tonic each line's melody resolves to. */
  private chordForBar(bar: number, barMs: number): { tonic: number; triad: number[] } {
    const lines = this.song.lines;
    const ms = bar * barMs + barMs / 2;
    let idx = lines.findIndex((l) => ms >= l.startMs && ms < l.endMs);
    let barInLine = 0;
    if (idx < 0) {
      idx = ms < (lines[0]?.startMs ?? 0) ? 0 : lines.length - 1;
      const tonicMidi = lines[idx]?.notes.at(-1)?.midi ?? 60;
      return { tonic: tonicMidi, triad: MAJOR_TRIADS.I };
    }
    const line = lines[idx];
    barInLine = Math.floor((ms - line.startMs) / barMs);
    const tonic = line.notes.at(-1)?.midi ?? 60;
    const triad = barInLine === 0 ? (idx % 2 === 0 ? MAJOR_TRIADS.I : MAJOR_TRIADS.vi) : MAJOR_TRIADS.IV;
    return { tonic, triad };
  }

  private schedule(ctx: AudioContext, bus: GainNode, from: number, to: number, t0: number) {
    const { tempo, transpose, choice, guideOwn, click } = this.opts;
    const at = (ms: number) => t0 + (ms - from) / 1000 / tempo;
    const secs = (ms: number) => ms / 1000 / tempo;
    const beatMs = 60000 / this.song.bpm;
    const barMs = beatMs * 4;
    const track = (v: Voice) => this.nodes.push(...v.osc);

    // Pad + bass, one chord per bar.
    const padBus = ctx.createGain();
    padBus.gain.value = 1;
    const padFilter = ctx.createBiquadFilter();
    padFilter.type = "lowpass";
    padFilter.frequency.value = 900;
    padBus.connect(padFilter);
    padFilter.connect(bus);
    for (let bar = Math.floor(from / barMs); bar * barMs < to; bar++) {
      const s = Math.max(from, bar * barMs);
      const e = Math.min(to, (bar + 1) * barMs);
      if (e - s < 40) continue;
      const { tonic, triad } = this.chordForBar(bar, barMs);
      const base = 48 + ((((tonic + transpose) % 12) + 12) % 12); // C3..B3
      for (const iv of triad) track(this.padNote(ctx, padBus, base + iv, at(s), secs(e - s), 0.03));
      track(this.padNote(ctx, padBus, base - 12 + (triad === MAJOR_TRIADS.IV ? 5 : triad === MAJOR_TRIADS.vi ? -3 : 0), at(s), secs(e - s), 0.07, "sine"));
    }

    // Beat: soft kick on 1 & 3, click on every beat when enabled.
    for (let b = Math.ceil(from / beatMs); b * beatMs < to; b++) {
      const t = at(b * beatMs);
      if (b % 2 === 0) this.nodes.push(this.kick(ctx, bus, t));
      if (click) this.nodes.push(this.click(ctx, bus, t, b % 4 === 0));
    }

    // Guide vocals.
    for (const line of this.song.lines) {
      if (line.endMs <= from || line.startMs >= to) continue;
      const mine = isUserLine(line.part, choice);
      const gain = mine ? (guideOwn ? 0.05 : 0) : 0.15;
      if (gain === 0) continue;
      for (const n of line.notes) {
        const s = Math.max(from, n.startMs);
        const e = Math.min(to, n.startMs + n.durMs);
        if (e - s < 30) continue;
        track(scheduleVoice(ctx, bus, n.midi + transpose, at(s), secs(e - s), gain, line.part));
      }
    }
  }

  private padNote(ctx: AudioContext, dest: AudioNode, midi: number, start: number, dur: number, gain: number, type: OscillatorType = "sawtooth"): Voice {
    const g = ctx.createGain();
    g.gain.setValueAtTime(0, start);
    g.gain.linearRampToValueAtTime(gain, start + Math.min(0.25, dur / 3));
    g.gain.setValueAtTime(gain, start + Math.max(0.25, dur - 0.2));
    g.gain.linearRampToValueAtTime(0, start + dur + 0.05);
    g.connect(dest);
    const osc = [-6, 6].map((detune) => {
      const o = ctx.createOscillator();
      o.type = type;
      o.frequency.value = midiToHz(midi);
      o.detune.value = type === "sine" ? 0 : detune;
      o.connect(g);
      o.start(start);
      o.stop(start + dur + 0.1);
      return o;
    });
    return { osc };
  }

  private kick(ctx: AudioContext, dest: AudioNode, t: number): OscillatorNode {
    const o = ctx.createOscillator();
    const g = ctx.createGain();
    o.frequency.setValueAtTime(130, t);
    o.frequency.exponentialRampToValueAtTime(45, t + 0.12);
    g.gain.setValueAtTime(0.0001, t);
    g.gain.exponentialRampToValueAtTime(0.28, t + 0.005);
    g.gain.exponentialRampToValueAtTime(0.0001, t + 0.18);
    o.connect(g);
    g.connect(dest);
    o.start(t);
    o.stop(t + 0.2);
    return o;
  }

  private click(ctx: AudioContext, dest: AudioNode, t: number, accent: boolean): OscillatorNode {
    const o = ctx.createOscillator();
    const g = ctx.createGain();
    o.type = "square";
    o.frequency.value = accent ? 1800 : 1200;
    g.gain.setValueAtTime(0.0001, t);
    g.gain.exponentialRampToValueAtTime(accent ? 0.05 : 0.03, t + 0.002);
    g.gain.exponentialRampToValueAtTime(0.0001, t + 0.04);
    o.connect(g);
    g.connect(dest);
    o.start(t);
    o.stop(t + 0.05);
    return o;
  }
}
