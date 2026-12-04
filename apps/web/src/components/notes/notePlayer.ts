"use client";

import { midiToHz, type MidiNote } from "@songmate/shared";
import { getAudioContext } from "@/lib/audio/mic";

/** Notes are handed to the sound card this far ahead, in seconds. */
const AHEAD = 0.2;
const TICK_MS = 40;

/** One soft plucked note. */
function pluck(ctx: AudioContext, out: AudioNode, midi: number, at: number, dur: number, velocity: number): OscillatorNode[] {
  const peak = 0.05 + 0.17 * (velocity / 127) ** 1.5;
  const gain = ctx.createGain();
  gain.gain.setValueAtTime(0, at);
  gain.gain.linearRampToValueAtTime(peak, at + 0.008);
  gain.gain.exponentialRampToValueAtTime(peak * 0.35, at + Math.max(0.05, Math.min(dur, 0.8)));
  gain.gain.setTargetAtTime(0, at + dur, 0.04);
  gain.connect(out);
  return ([["triangle", 1, 1], ["sine", 2, 0.25]] as const).map(([type, times, level]) => {
    const o = ctx.createOscillator();
    o.type = type;
    o.frequency.value = midiToHz(midi) * times;
    const g = ctx.createGain();
    g.gain.value = level;
    o.connect(g).connect(gain);
    o.start(at);
    o.stop(at + dur + 0.3);
    return o;
  });
}

/** Plays the editor's notes, alone or together with the song they came from. */
export class NotePlayer {
  private ctx: AudioContext | null = null;
  private bus: GainNode | null = null;
  private timer: ReturnType<typeof setInterval> | null = null;
  private sounding = new Set<OscillatorNode>();
  private startedAt = 0;
  private fromMs = 0;
  private next = 0;
  private song: HTMLAudioElement | null = null;
  /** Grows with every play and stop, so a slow start can tell it was overtaken. */
  private turn = 0;
  playing = false;

  /** One note, right now. */
  async hear(midi: number, velocity = 90) {
    const ctx = await getAudioContext();
    pluck(ctx, ctx.destination, midi, ctx.currentTime + 0.01, 0.35, velocity);
  }

  /**
   * Plays from `fromMs` to `endMs`. `notes` is asked again all the time, so edits are heard.
   * `song` is played along when given. Rejects when the song can't be played.
   */
  async play(opts: { notes: () => readonly MidiNote[]; fromMs: number; endMs: number; song?: HTMLAudioElement | null; onEnd: () => void }) {
    this.stop();
    const turn = this.turn;
    this.playing = true;
    try {
      const ctx = await getAudioContext();
      if (turn !== this.turn) return;
      this.ctx = ctx;
      this.fromMs = opts.fromMs;
      if (opts.song) {
        this.song = opts.song;
        opts.song.currentTime = opts.fromMs / 1000;
        await opts.song.play();
        if (turn !== this.turn) return;
        this.fromMs = opts.song.currentTime * 1000;
      }
      this.bus = ctx.createGain();
      const limit = ctx.createDynamicsCompressor();
      this.bus.connect(limit).connect(ctx.destination);
      this.startedAt = ctx.currentTime + (opts.song ? 0 : 0.06);
      this.next = this.fromMs;
      const tick = () => {
        const now = this.position();
        if (now >= opts.endMs) {
          this.stop();
          opts.onEnd();
          return;
        }
        const until = Math.min(opts.endMs, now + AHEAD * 1000);
        for (const n of opts.notes()) {
          if (n.startMs < this.next || n.startMs >= until) continue;
          const at = Math.max(ctx.currentTime, this.startedAt + (n.startMs - this.fromMs) / 1000);
          for (const o of pluck(ctx, this.bus!, n.midi, at, n.durMs / 1000, n.velocity)) {
            this.sounding.add(o);
            o.onended = () => this.sounding.delete(o);
          }
        }
        this.next = Math.max(this.next, until);
      };
      tick();
      this.timer = setInterval(tick, TICK_MS);
    } catch (err) {
      if (turn !== this.turn) return;
      this.stop();
      throw err;
    }
  }

  /** Where it is now, in ms. */
  position(): number {
    if (!this.ctx || !this.bus) return this.fromMs;
    return this.fromMs + Math.max(0, this.ctx.currentTime - this.startedAt) * 1000;
  }

  stop() {
    this.turn++;
    if (this.timer) clearInterval(this.timer);
    this.timer = null;
    for (const o of this.sounding) {
      o.onended = null;
      o.stop();
    }
    this.sounding.clear();
    this.bus?.disconnect();
    this.bus = null;
    this.song?.pause();
    this.song = null;
    this.playing = false;
  }
}
