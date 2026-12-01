// Tiny offline synthesizer: renders the AI partner line, an optional quiet
// guide of the user's own line, a soft chord pad and a click track into a
// single mono 16-bit WAV that `audioplayers` can play.
//
// It is deliberately simple (wavetables + envelopes) so it is fast and robust
// on every platform. Rendering runs through `compute` so the UI stays smooth.
//
// The sing studio plays the server's stems (`song.audio`) when they exist and the
// song isn't transposed or slowed; this synth is the fallback for everything else.
import 'dart:math' as math;
import 'dart:typed_data';

import '../core/core.dart';

const int synthSampleRate = 22050;
const int _tableSize = 4096;

Float32List _table(List<double> harmonics) {
  final t = Float32List(_tableSize);
  var peak = 0.0;
  for (var i = 0; i < _tableSize; i++) {
    var v = 0.0;
    for (var h = 0; h < harmonics.length; h++) {
      v += harmonics[h] * math.sin(2 * math.pi * (h + 1) * i / _tableSize);
    }
    t[i] = v;
    peak = math.max(peak, v.abs());
  }
  for (var i = 0; i < _tableSize; i++) {
    t[i] /= peak;
  }
  return t;
}

final Float32List _sine = _table(const [1]);
// Warm "ooh" vowel-ish timbre for the partner / guide voice.
final Float32List _voice = _table(const [1, 0.55, 0.3, 0.16, 0.08, 0.04]);
// Soft electric-piano-ish pad.
final Float32List _padTable = _table(const [1, 0.25, 0.12]);

/// Adds one enveloped, optionally vibrato'd tone into [out].
void _addTone(
  Float32List out,
  int sr, {
  required double hz,
  required double startSec,
  required double durSec,
  required double gain,
  required Float32List table,
  double attack = 0.03,
  double release = 0.08,
  double vibratoCents = 0,
  double vibratoHz = 5.5,
  double decay = 0, // exponential decay per second (0 = sustain)
}) {
  final start = (startSec * sr).round();
  final len = (durSec * sr).round();
  if (len <= 0 || start >= out.length) return;
  final end = math.min(out.length, start + len);
  final atk = math.max(1, (attack * sr).round());
  final rel = math.max(1, (release * sr).round());
  var phase = 0.0;
  var vibPhase = 0.0;
  final vibInc = vibratoHz / sr;
  final vibOnset = (0.15 * sr).round();
  final vibRamp = 0.3 * sr;
  // cents -> frequency ratio, linearised (accurate to <0.1 cent at ±20 cents).
  final centsToRatio = math.ln2 / 1200;
  final decayMul = decay > 0 ? math.exp(-decay / sr) : 1.0;
  var decayEnv = 1.0;
  final inc0 = hz / sr;
  for (var i = start < 0 ? -start : 0; start + i < end; i++) {
    var inc = inc0;
    if (vibratoCents > 0 && i > vibOnset) {
      vibPhase += vibInc;
      vibPhase -= vibPhase.floorToDouble();
      final depth = math.min(1.0, (i - vibOnset) / vibRamp) * vibratoCents;
      final lfo = _sine[(vibPhase * _tableSize).toInt() & (_tableSize - 1)];
      inc = inc0 * (1 + depth * lfo * centsToRatio);
    }
    phase += inc;
    phase -= phase.floorToDouble();
    var env = 1.0;
    if (i < atk) env = i / atk;
    final fromEnd = len - i;
    if (fromEnd < rel) env = math.min(env, fromEnd / rel);
    if (decay > 0) {
      env *= decayEnv;
      decayEnv *= decayMul;
    }
    out[start + i] += table[(phase * _tableSize).toInt() & (_tableSize - 1)] *
        env *
        gain;
  }
}

/// Root pitch class + minor flag from a key name like "A minor".
({int pc, bool minor}) parseKey(String key) {
  final parts = key.split(' ');
  final pc = noteNames.indexOf(parts.first);
  return (pc: pc < 0 ? 0 : pc, minor: parts.length > 1 && parts[1] == 'minor');
}

class BackingSpec {
  final List<LyricLine> lines;
  final SingChoice choice;
  final int transpose;
  final double tempo; // 0.75 .. 1.25
  final bool guide;
  final bool click;
  final bool pad;
  final int bpm;
  final int durationMs;
  final String key;
  final int sampleRate;

  const BackingSpec({
    required this.lines,
    required this.choice,
    required this.transpose,
    required this.tempo,
    required this.guide,
    required this.bpm,
    required this.durationMs,
    required this.key,
    this.click = true,
    this.pad = true,
    this.sampleRate = synthSampleRate,
  });
}

/// Renders the whole backing for a song (time-stretched by `tempo`, pitch
/// shifted by `transpose`) and returns WAV bytes. Song time `t` maps to audio
/// time `t / tempo`.
Uint8List renderBackingWav(BackingSpec spec) {
  final sr = spec.sampleRate;
  final stretch = 1 / spec.tempo;
  final totalSec = spec.durationMs / 1000 * stretch + 0.4;
  final out = Float32List((totalSec * sr).ceil());

  final beatSec = 60 / spec.bpm * stretch;
  final beats = (totalSec / beatSec).floor();

  // Chord pad: I–V–vi–IV (major) or i–VI–III–VII (minor), one chord per bar.
  if (spec.pad) {
    final k = parseKey(spec.key);
    final root = 48 + k.pc + spec.transpose;
    final prog = k.minor
        ? const [
            [0, 3, 7],
            [8, 12, 15],
            [3, 7, 10],
            [10, 14, 17],
          ]
        : const [
            [0, 4, 7],
            [7, 11, 14],
            [9, 12, 16],
            [5, 9, 12],
          ];
    final barSec = beatSec * 4;
    for (var bar = 0; bar * barSec < totalSec - 0.4; bar++) {
      final chord = prog[bar % prog.length];
      for (final iv in chord) {
        _addTone(
          out,
          sr,
          hz: midiToHz(root + iv),
          startSec: bar * barSec,
          durSec: barSec + 0.15,
          gain: 0.05,
          table: _padTable,
          attack: 0.25,
          release: 0.35,
        );
      }
      // Soft bass note on beat one.
      _addTone(
        out,
        sr,
        hz: midiToHz(root + chord[0] - 12),
        startSec: bar * barSec,
        durSec: barSec * 0.9,
        gain: 0.09,
        table: _sine,
        attack: 0.01,
        release: 0.2,
        decay: 1.2,
      );
    }
  }

  // Click: accent the downbeat.
  if (spec.click) {
    for (var b = 0; b < beats; b++) {
      final down = b % 4 == 0;
      _addTone(
        out,
        sr,
        hz: down ? 2093 : 1568,
        startSec: b * beatSec,
        durSec: 0.05,
        gain: down ? 0.22 : 0.13,
        table: _sine,
        attack: 0.001,
        release: 0.03,
        decay: 60,
      );
    }
  }

  // Partner (AI) vocal tones + optional quiet guide of the user's own lines.
  for (final line in spec.lines) {
    final mine = isUserLine(line.part, spec.choice);
    if (mine && !spec.guide) continue;
    final gain = mine ? 0.09 : 0.3;
    for (final n in line.notes) {
      _addTone(
        out,
        sr,
        hz: midiToHz(n.midi + spec.transpose),
        startSec: n.startMs / 1000 * stretch,
        durSec: n.durMs / 1000 * stretch,
        gain: gain,
        table: _voice,
        attack: 0.04,
        release: 0.09,
        vibratoCents: 18,
      );
    }
  }

  return encodeWav(out, sr);
}

/// A single sustained note (for pitch-match exercises).
Uint8List toneWav(num midi, {int ms = 1600, double gain = 0.5}) {
  const sr = synthSampleRate;
  final out = Float32List((ms / 1000 * sr).ceil());
  _addTone(
    out,
    sr,
    hz: midiToHz(midi),
    startSec: 0,
    durSec: ms / 1000,
    gain: gain,
    table: _voice,
    attack: 0.05,
    release: 0.25,
    vibratoCents: 10,
  );
  return encodeWav(out, sr);
}

/// Mono float samples (-1..1) -> 16-bit PCM WAV bytes. Peaks are normalised.
Uint8List encodeWav(Float32List samples, int sampleRate) {
  var peak = 0.0;
  for (final s in samples) {
    final a = s.abs();
    if (a > peak) peak = a;
  }
  final scale = peak > 0.95 ? 0.95 / peak : 1.0;
  final dataLen = samples.length * 2;
  final b = ByteData(44 + dataLen);
  void str(int o, String s) {
    for (var i = 0; i < s.length; i++) {
      b.setUint8(o + i, s.codeUnitAt(i));
    }
  }

  str(0, 'RIFF');
  b.setUint32(4, 36 + dataLen, Endian.little);
  str(8, 'WAVE');
  str(12, 'fmt ');
  b.setUint32(16, 16, Endian.little); // PCM chunk size
  b.setUint16(20, 1, Endian.little); // PCM
  b.setUint16(22, 1, Endian.little); // mono
  b.setUint32(24, sampleRate, Endian.little);
  b.setUint32(28, sampleRate * 2, Endian.little); // byte rate
  b.setUint16(32, 2, Endian.little); // block align
  b.setUint16(34, 16, Endian.little); // bits per sample
  str(36, 'data');
  b.setUint32(40, dataLen, Endian.little);
  for (var i = 0; i < samples.length; i++) {
    final v = (samples[i] * scale * 32767).round().clamp(-32768, 32767);
    b.setInt16(44 + i * 2, v, Endian.little);
  }
  return b.buffer.asUint8List();
}
