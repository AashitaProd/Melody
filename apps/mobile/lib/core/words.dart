// Port of packages/shared/src/words.ts. Keep the two in step.
import 'dart:math' as math;

import 'js_compat.dart';
import 'types.dart';

/// When one word of a line is sung.
///
/// Songs timed since word timing store it per word ([LyricLine.words],
/// measured from the vocal); for the others it is an estimate: the line's sung
/// time (its notes) is shared out by syllables, and a word starts on a note
/// when one starts close to the estimate.
class WordTiming {
  final String text;
  final int startMs;
  final int endMs;

  /// Pitch to show the word at: the note being sung as the word starts
  /// (null: the line has no notes).
  final int? midi;

  const WordTiming({required this.text, required this.startMs, required this.endMs, required this.midi});
}

/// A note start this close to the estimate is taken as the word's start.
const _snapMs = 260;
const _minWordMs = 80;

/// The last syllable of a line is usually held, so it gets more than its share.
const _hold = 0.6;

/// Accented Latin vowels, split into letter + mark as JavaScript's NFD does.
const _accented = {
  'a': 'àáâäåāăą',
  'e': 'èéêëēĕėęě',
  'i': 'ìíîïĩīĭįı',
  'o': 'òóôöøōŏő',
  'u': 'ùúûüũūŭůűų',
};

final _latinVowels = RegExp('[aeiouỹ]+');
final _indicLetters = RegExp(
  '[ऄ-हक़-ॡਅ-ਹਖ਼-ਫ਼](?![़਼]?[्੍])',
);
final _bareLastConsonant = RegExp(r'[क-हक़-य़ਕ-ਹ]$');
final _notLetter = RegExp(r'[^\p{L}\p{M}]', unicode: true);

/// Rough number of sung syllables: vowel groups in Latin script, letters that
/// carry a vowel in Indic scripts.
int syllableCount(String word) {
  var latin = word.toLowerCase();
  if (latin.codeUnits.any((u) => u >= 0xC0 && u <= 0x24F)) {
    _accented.forEach((base, letters) {
      for (final l in letters.split('')) {
        latin = latin.replaceAll(l, l == 'ĩ' || l == 'ũ' ? '$basẽ' : '$basé');
      }
    });
    latin = latin.replaceAll('ã', 'ã').replaceAll('õ', 'õ');
  }
  var n = 0;
  for (final m in _latinVowels.allMatches(latin)) {
    n += m[0]!.length > 3 ? 2 : 1;
  }
  final indic = _indicLetters.allMatches(word).length;
  // A word's last bare consonant is silent.
  n += indic > 1 && _bareLastConsonant.hasMatch(word.replaceAll(_notLetter, '')) ? indic - 1 : indic;
  return math.max(1, n);
}

class _Span {
  final int midi;
  final int a;
  final int b;
  const _Span(this.midi, this.a, this.b);
}

/// The words of a line with their times, in order: as measured when the line
/// has them, else estimated from its first note to its end.
List<WordTiming> wordTimings(LyricLine line) {
  final words = line.text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty || line.endMs <= line.startMs) return const [];
  final notes = [
    for (final n in line.notes) _Span(n.midi, math.max(line.startMs, n.startMs), math.min(line.endMs, n.endMs)),
  ].where((n) => n.b > n.a).toList()..sort((x, y) => x.a.compareTo(y.a));
  int? pitchAt(int ms) => notes.isEmpty ? null : notes.firstWhere((n) => n.b > ms, orElse: () => notes.last).midi;
  final times = line.words;
  if (times != null && times.length == words.length) return _measured(words, times, line, pitchAt);
  final spans = notes.isNotEmpty
      ? notes
      : [_Span(0, line.startMs, math.max(line.startMs + 1, line.endMs - 200))];

  final weights = [for (final w in words) syllableCount(w).toDouble()];
  weights[weights.length - 1] += _hold;
  final total = weights.fold<double>(0, (x, y) => x + y);
  final sung = spans.fold<int>(0, (s, n) => s + (n.b - n.a));
  double at(double frac) {
    var left = frac * sung;
    for (final n in spans) {
      if (left < n.b - n.a) return n.a + left;
      left -= n.b - n.a;
    }
    return spans.last.b.toDouble();
  }

  final starts = <int>[];
  var acc = 0.0;
  for (var i = 0; i < words.length; i++) {
    final est = at(acc / total);
    acc += weights[i];
    var start = i == 0 ? spans.first.a.toDouble() : est;
    if (i > 0) {
      final prev = starts[i - 1];
      _Span? near;
      for (final n in spans) {
        if ((n.a - est).abs() > _snapMs || n.a <= prev + _minWordMs) continue;
        if (near == null || (n.a - est).abs() < (near.a - est).abs()) near = n;
      }
      if (near != null) start = near.a.toDouble();
      start = math.max(start, (prev + _minWordMs).toDouble());
    }
    starts.add(jsRound(start));
  }
  final end = math.max(starts.last + _minWordMs, spans.last.b);
  return [
    for (var i = 0; i < words.length; i++)
      WordTiming(
        text: words[i],
        startMs: starts[i],
        endMs: i + 1 < words.length ? starts[i + 1] : end,
        midi: pitchAt(starts[i]),
      ),
  ];
}

/// Measured word times, kept inside the line and in order, each at least
/// [_minWordMs] long.
List<WordTiming> _measured(List<String> words, List<LineWord> times, LyricLine line, int? Function(int) pitchAt) {
  final n = words.length;
  final starts = <int>[];
  for (var i = 0; i < n; i++) {
    final lo = i > 0 ? starts[i - 1] + _minWordMs : line.startMs;
    final hi = math.max(lo, line.endMs - (n - i) * _minWordMs);
    starts.add(math.min(hi, math.max(lo, times[i].startMs)));
  }
  return [
    for (var i = 0; i < n; i++)
      () {
        final next = i + 1 < n ? starts[i + 1] : line.endMs;
        // A word ends when it is sung out, or when the next begins.
        final end = math.max<int>(starts[i] + math.min<int>(_minWordMs, next - starts[i]), math.min<int>(next, times[i].endMs));
        return WordTiming(text: words[i], startMs: starts[i], endMs: end, midi: pitchAt(starts[i]));
      }(),
  ];
}

/// How far through its words a line is: the word being sung (-1 before the
/// first) and 0..1 through it.
({int index, double frac}) wordProgress(List<WordTiming> words, num ms) {
  if (words.isEmpty || ms < words.first.startMs) return (index: -1, frac: 0);
  var i = words.length - 1;
  while (i > 0 && ms < words[i].startMs) {
    i--;
  }
  final w = words[i];
  return (index: i, frac: ((ms - w.startMs) / math.max(1, w.endMs - w.startMs)).clamp(0.0, 1.0).toDouble());
}
