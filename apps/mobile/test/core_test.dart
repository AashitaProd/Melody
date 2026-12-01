// Mirrors packages/shared/src/shared.test.ts for the Dart port in lib/core/.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:songmate/core/core.dart';

Float32List sine(double hz, {int sr = 44100, int n = 2048}) {
  final b = Float32List(n);
  for (var i = 0; i < n; i++) {
    b[i] = 0.5 * math.sin((2 * math.pi * hz * i) / sr);
  }
  return b;
}

void main() {
  test('note maths', () {
    expect(midiToName(60), 'C4');
    expect(midiToName(69), 'A4');
    expect(hzToMidi(440).round(), 69);
    expect(midiToHz(57).round(), 220);
    expect(transposeKey('G major', 2), 'A major');
    expect(transposeKey('C major', -1), 'B major');
  });

  test('YIN detects sung-range sine waves', () {
    for (final hz in [110.0, 196.0, 261.63, 440.0, 660.0]) {
      final r = detectPitch(sine(hz), 44100);
      expect(r.hz, isNotNull, reason: 'no pitch for $hz');
      expect(
        (r.hz! - hz).abs() / hz < 0.01,
        isTrue,
        reason: 'expected $hz, got ${r.hz}',
      );
    }
    expect(detectPitch(Float32List(2048), 44100).hz, isNull);
  });

  test('voice classification', () {
    expect(classifyVoice(41, 63), VoiceType.bass);
    expect(classifyVoice(48, 72), VoiceType.tenor);
    expect(classifyVoice(60, 84), VoiceType.soprano);
  });

  test('transpose fits melody into range', () {
    expect(bestTranspose(60, 72, 48, 60), -12);
    expect(bestTranspose(55, 65, 55, 65), 0);
  });

  test('perfect take scores high, silent take scores low', () {
    final song = mockSongs[0];
    final perfect = <PitchSample>[];
    for (final l in song.lines) {
      for (final n in l.notes) {
        for (var t = n.startMs; t < n.startMs + n.durMs; t += 20) {
          perfect.add(PitchSample(tMs: t, hz: midiToHz(n.midi)));
        }
      }
    }
    final good = scoreTake(song.lines, perfect, SingChoice.male);
    expect(good.overall >= 85, isTrue, reason: 'overall ${good.overall}');
    final silent = scoreTake(
      song.lines,
      perfect.map((s) => PitchSample(tMs: s.tMs, hz: null)).toList(),
      SingChoice.male,
    );
    expect(silent.overall < 20, isTrue, reason: 'overall ${silent.overall}');
    expect(silent.lines.every((l) => l.verdict == Verdict.missed), isTrue);
  });

  test('draft song has parts and melody', () {
    final s = draftSong(
      const CreateSongInput(
        thoughts: 'Summer nights with friends',
        mood: Mood.happy,
        genre: Genre.pop,
        language: Language.english,
        isDuet: true,
        tempo: Tempo.medium,
      ),
    );
    expect(s.lines.any((l) => l.part == Part.male), isTrue);
    expect(s.lines.any((l) => l.part == Part.female), isTrue);
    expect(s.lines.every((l) => l.notes.length >= 3), isTrue);
    expect(s.title, 'Summer Nights Friends');
  });

  // Extra Dart-side checks (not in shared.test.ts).
  test('JS rounding semantics are preserved', () {
    expect(jsRound(-2.5), -2);
    expect(jsRound(2.5), 3);
    expect(midiToName(-1), 'B-2');
  });

  test('JSON round-trips with the TS field names', () {
    final song = mockSongs[1];
    final json = song.toJson();
    expect(json.keys, containsAll(['coverGradient', 'isDuet', 'durationMs']));
    expect(json['lines'][0]['notes'][0].keys, ['midi', 'startMs', 'durMs']);
    final back = Song.fromJson(json);
    expect(back.lines.length, song.lines.length);
    expect(mockDailyPlan[2].toJson()['kind'], 'tricky-spot');
  });

  test('relayoutSong keeps ids sequential after edits', () {
    final song = mockSongs[0];
    final edited = song.copyWith(lines: song.lines.sublist(0, 3));
    final r = relayoutSong(edited);
    expect(r.lines.map((l) => l.id), ['song-1-l0', 'song-1-l1', 'song-1-l2']);
    expect(r.durationMs < song.durationMs, isTrue);
  });
}
