// The words of the studio: on the note bars and in the typed line.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:songmate/core/core.dart';
import 'package:songmate/ui/theme.dart';
import 'package:songmate/ui/widgets/pitch_lane.dart';
import 'package:songmate/ui/widgets/typed_line.dart';

const _line = LyricLine(
  id: 'l1',
  section: SectionKind.verse,
  text: 'पहला नशा pehla khumaar',
  part: Part.female,
  startMs: 1000,
  endMs: 4000,
  notes: [
    MelodyNote(midi: 60, startMs: 1000, durMs: 700),
    MelodyNote(midi: 64, startMs: 1700, durMs: 800),
    MelodyNote(midi: 67, startMs: 2500, durMs: 1400),
  ],
);

void main() {
  setUpAll(() => useGoogleFonts = false);

  testWidgets('typed line paints before, during and after, wraps, and reads as one line', (tester) async {
    final now = ValueNotifier<double>(0);
    addTearDown(now.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 120,
            child: TypedLine(
              words: wordTimings(_line),
              now: now,
              style: const TextStyle(fontSize: 28),
              color: Colors.pink,
              textColor: Colors.white,
            ),
          ),
        ),
      ),
    );
    expect(find.bySemanticsLabel(_line.text), findsOneWidget);
    expect(tester.getSize(find.byType(TypedLine)).height, greaterThan(60));
    for (final t in [900.0, 1000.0, 1800.0, 3899.0, 9000.0]) {
      now.value = t;
      await tester.pump();
      expect(tester.takeException(), isNull);
    }
  });

  test('lane words keep clear of each other and stay between the button strip and the legend', () {
    final words = wordTimings(_line);
    final lane = LaneWords(
      [
        for (final (i, w) in words.indexed) LaneWord(word: w, mine: true, first: i == 0, color: Colors.pink),
      ],
      style: const TextStyle(fontSize: 15),
      palette: UiPalette.dark,
    );
    addTearDown(lane.dispose);
    final boxes = lane.layout(
      key: 'a',
      notes: [
        for (final n in _line.notes)
          LaneNote(startMs: n.startMs, endMs: n.endMs, midi: n.midi, mine: true, color: Colors.pink),
      ],
      pxPerMs: 0.07,
      yFor: (m) => 182 - (m - 57) * 9,
      midMidi: 64,
      transpose: 0,
      barH: 7,
      top: 28,
      bottom: 182,
    );
    expect(boxes.length, words.length);
    for (final (i, b) in boxes.indexed) {
      expect(b.top, greaterThanOrEqualTo(28));
      expect(b.bottom, lessThanOrEqualTo(182));
      for (final o in boxes.skip(i + 1)) {
        final both = b.intersect(o);
        expect(both.width > 2 && both.height > 2, isFalse, reason: 'word $i is covered');
      }
    }
  });

  testWidgets('lane paints the words', (tester) async {
    final lane = LaneWords(
      [for (final w in wordTimings(_line)) LaneWord(word: w, mine: false, first: true, color: Colors.pink)],
      style: const TextStyle(fontSize: 15),
      palette: UiPalette.dark,
    );
    addTearDown(lane.dispose);
    for (final t in [0.0, 1800.0, 5000.0]) {
      await tester.pumpWidget(
        Center(
          child: SizedBox(
            width: 358,
            height: 208,
            child: CustomPaint(
              painter: PitchLanePainter(
                notes: const [],
                trace: const [],
                nowMs: t,
                lowMidi: 55,
                highMidi: 72,
                words: lane,
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    }
  });
}
