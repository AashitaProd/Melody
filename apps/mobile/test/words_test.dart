// Mirrors packages/shared/src/words.test.ts for the Dart port.
import 'package:flutter_test/flutter_test.dart';
import 'package:songmate/core/core.dart';

MelodyNote note(int midi, int startMs, int durMs) => MelodyNote(midi: midi, startMs: startMs, durMs: durMs);

LyricLine line(String text, int startMs, int endMs, [List<MelodyNote> notes = const [], List<LineWord>? words]) => LyricLine(
  id: 'l1',
  section: SectionKind.values.first,
  text: text,
  part: Part.both,
  startMs: startMs,
  endMs: endMs,
  notes: notes,
  words: words,
);

LineWord word(int startMs, int endMs) => LineWord(startMs: startMs, endMs: endMs);
List<List<int>> spans(List<WordTiming> w) => [for (final x in w) [x.startMs, x.endMs]];

void main() {
  test('syllables in Latin script', () {
    expect(syllableCount('rang'), 1);
    expect(syllableCount('hazaaron'), 3);
    expect(syllableCount('Pehla'), 2);
    expect(syllableCount('jāne'), 2);
    expect(syllableCount('hmm'), 1);
    expect(syllableCount('...'), 1);
  });

  test('syllables in Hindi and Punjabi script', () {
    expect(syllableCount('दिल'), 1);
    expect(syllableCount('पहला'), 3);
    expect(syllableCount('प्यार'), 1);
    expect(syllableCount('ਦਿਲ'), 1);
  });

  test('no words or no time gives no timings', () {
    expect(wordTimings(line('', 0, 1000)), isEmpty);
    expect(wordTimings(line('   ', 0, 1000)), isEmpty);
    expect(wordTimings(line('hello', 500, 500)), isEmpty);
  });

  test('one note per word: each word starts on its note', () {
    final w = wordTimings(line('ek do teen', 1000, 2500, [note(60, 1000, 500), note(62, 1500, 500), note(64, 2000, 500)]));
    expect([for (final x in w) x.text], ['ek', 'do', 'teen']);
    expect([for (final x in w) x.startMs], [1000, 1500, 2000]);
    expect([for (final x in w) x.endMs], [1500, 2000, 2500]);
    expect([for (final x in w) x.midi], [60, 62, 64]);
  });

  test('the first word waits for the first note', () {
    final w = wordTimings(line('rang ke', 1000, 4000, [note(60, 1800, 600), note(62, 2400, 600)]));
    expect(w[0].startMs, 1800);
    expect(w[1].endMs, 3000);
  });

  test('notes out of order or past the line are handled', () {
    final w = wordTimings(line('ek do', 1000, 2000, [note(62, 1500, 900), note(60, 700, 800)]));
    expect(w[0].startMs, 1000);
    expect(w[0].midi, 60);
    expect(w[1].startMs, 1500);
    expect(w[1].endMs, 2000);
  });

  test('a line without notes shares its time and has no pitch', () {
    final w = wordTimings(line('ek do teen', 0, 3200));
    expect(w[0].startMs, 0);
    expect(w[2].endMs, 3000);
    expect(w.every((x) => x.midi == null), isTrue);
    expect(w[2].endMs - w[2].startMs, greaterThan(w[0].endMs - w[0].startMs));
  });

  test('words stay in order, never overlap and keep a readable length', () {
    final lines = [
      line('a b c d e f g h', 0, 400, [note(60, 0, 300)]),
      for (final s in mockSongs) ...s.lines,
    ];
    for (final l in lines) {
      final w = wordTimings(l);
      expect(w.map((x) => x.text).join(' '), l.text.split(RegExp(r'\s+')).where((x) => x.isNotEmpty).join(' '));
      for (var i = 0; i < w.length; i++) {
        expect(w[i].endMs - w[i].startMs, greaterThanOrEqualTo(80), reason: '${l.text}: ${w[i].text}');
        if (i > 0) expect(w[i].startMs, w[i - 1].endMs, reason: '${l.text}: ${w[i].text}');
      }
    }
  });

  test('progress through a line', () {
    final w = wordTimings(line('ek do', 1000, 2000, [note(60, 1000, 500), note(62, 1500, 500)]));
    expect(wordProgress(const [], 0), (index: -1, frac: 0.0));
    expect(wordProgress(w, 999), (index: -1, frac: 0.0));
    expect(wordProgress(w, 1000), (index: 0, frac: 0.0));
    expect(wordProgress(w, 1250), (index: 0, frac: 0.5));
    expect(wordProgress(w, 1500), (index: 1, frac: 0.0));
    expect(wordProgress(w, 9999), (index: 1, frac: 1.0));
  });

  test('measured word times are used as they are', () {
    final w = wordTimings(line('ek do teen', 1000, 4000, [note(60, 1000, 900), note(64, 2100, 1500)], [word(1000, 1600), word(2100, 2600), word(2700, 3500)]));
    expect(spans(w), [[1000, 1600], [2100, 2600], [2700, 3500]]);
    expect([for (final x in w) x.midi], [60, 64, 64]);
  });

  test('measured word times stay inside the line, in order', () {
    final w = wordTimings(line('ek do teen', 1000, 2000, const [], [word(500, 1200), word(900, 5000), word(4000, 4500)]));
    expect(w[0].startMs, 1000);
    expect(w[1].startMs >= w[0].startMs + 80 && w[2].startMs >= w[1].startMs + 80, isTrue);
    expect(w.every((x) => x.endMs > x.startMs && x.endMs <= 2000), isTrue);
  });

  test('measured word times that do not fit the words are not used', () {
    final notes = [note(60, 1000, 500), note(62, 1500, 500), note(64, 2000, 500)];
    expect(spans(wordTimings(line('ek do teen', 1000, 2500, notes, [word(1000, 1100)]))), spans(wordTimings(line('ek do teen', 1000, 2500, notes))));
  });

  test('word times are read from and written to JSON, and dropped when the text changes', () {
    final l = LyricLine.fromJson({
      'id': 'l1', 'section': 'verse', 'text': 'ek do', 'part': 'both', 'startMs': 0, 'endMs': 1000, 'notes': [],
      'words': [{'startMs': 0, 'endMs': 400}, {'startMs': 500, 'endMs': 900}],
    });
    expect(l.words?.length, 2);
    expect(l.toJson()['words'], [{'startMs': 0, 'endMs': 400}, {'startMs': 500, 'endMs': 900}]);
    expect(l.copyWith(part: Part.male).words?.length, 2);
    expect(l.copyWith(text: 'teen char').words, isNull);
    expect(line('ek', 0, 100).toJson().containsKey('words'), isFalse);
  });
}
