// Dart port of packages/shared/src/music.ts.
import 'dart:math' as math;

import 'js_compat.dart';
import 'types.dart';

const noteNames = [
  'C',
  'C#',
  'D',
  'D#',
  'E',
  'F',
  'F#',
  'G',
  'G#',
  'A',
  'A#',
  'B',
];

const double a4Hz = 440;
const int a4Midi = 69;

double _log2(double x) => math.log(x) / math.ln2;

double hzToMidi(double hz) => a4Midi + 12 * _log2(hz / a4Hz);

double midiToHz(num midi) => a4Hz * math.pow(2, (midi - a4Midi) / 12);

/// e.g. 60 -> "C4"
String midiToName(num midi) {
  final m = jsRound(midi);
  return '${noteNames[((m % 12) + 12) % 12]}${(m / 12).floor() - 1}';
}

String hzToName(double hz) => midiToName(hzToMidi(hz));

/// Cents between a sung frequency and a target midi note (+ = sharp).
int centsOff(double hz, num targetMidi) =>
    jsRound((hzToMidi(hz) - targetMidi) * 100);

class VoiceRange {
  final int low;
  final int high;
  final String label;
  const VoiceRange(this.low, this.high, this.label);
}

/// Typical comfortable ranges (midi) for each voice type.
/// Insertion order matches the TS object (it decides ties in [classifyVoice]).
const Map<VoiceType, VoiceRange> voiceTypeRanges = {
  VoiceType.bass: VoiceRange(40, 64, 'Bass'), // E2–E4
  VoiceType.baritone: VoiceRange(45, 67, 'Baritone'), // A2–G4
  VoiceType.tenor: VoiceRange(48, 72, 'Tenor'), // C3–C5
  VoiceType.alto: VoiceRange(53, 77, 'Alto'), // F3–F5
  VoiceType.mezzo: VoiceRange(57, 81, 'Mezzo-soprano'), // A3–A5
  VoiceType.soprano: VoiceRange(60, 84, 'Soprano'), // C4–C6
};

/// Picks the voice type whose range best overlaps the measured range.
VoiceType classifyVoice(num lowMidi, num highMidi) {
  var best = VoiceType.tenor;
  var bestScore = double.negativeInfinity;
  for (final e in voiceTypeRanges.entries) {
    final r = e.value;
    final overlap = math.min(highMidi, r.high) - math.max(lowMidi, r.low);
    final centreDist = ((lowMidi + highMidi) / 2 - (r.low + r.high) / 2).abs();
    final score = overlap - centreDist * 0.5;
    if (score > bestScore) {
      bestScore = score;
      best = e.key;
    }
  }
  return best;
}

({int low, int high}) rangeOf(List<int> midis) =>
    (low: midis.reduce(math.min), high: midis.reduce(math.max));

/// How many semitones to transpose a melody so it sits inside the singer's
/// comfortable range. Returns a value in [-12, 12]; 0 if already fine.
int bestTranspose(
  num melodyLow,
  num melodyHigh,
  num comfortLow,
  num comfortHigh,
) {
  final melodyCentre = (melodyLow + melodyHigh) / 2;
  final comfortCentre = (comfortLow + comfortHigh) / 2;
  final shift = jsRound(comfortCentre - melodyCentre);
  return math.max(-12, math.min(12, shift));
}

/// Transposes a key name like "G major" by n semitones.
String transposeKey(String key, int semitones) {
  final parts = key.split(' ');
  final idx = noteNames.indexOf(parts.first);
  if (idx < 0) return key;
  final next = noteNames[(((idx + semitones) % 12) + 12) % 12];
  return [next, ...parts.skip(1)].join(' ');
}

String formatMs(num ms) {
  final s = math.max(0, (ms / 1000).floor());
  return '${(s / 60).floor()}:${(s % 60).toString().padLeft(2, '0')}';
}
