// Dart port of packages/shared/src/scoring.ts.
import 'dart:math' as math;

import 'js_compat.dart';
import 'music.dart';
import 'types.dart';

/// Lines the user is responsible for, given their part choice.
List<LyricLine> linesForChoice(List<LyricLine> lines, SingChoice choice) {
  return lines.where((l) => isUserLine(l.part, choice)).toList();
}

/// `solo` and `both` ("Both parts") sing every line; `male` / `female` sing their own and the shared ones.
bool isUserLine(Part part, SingChoice choice) =>
    choice == SingChoice.solo || choice == SingChoice.both || part == Part.both || part.name == choice.name;

/// Cents tolerance counted as "on pitch". Octave errors are forgiven (singer in another octave).
const onPitchCents = 50;

/// Map to [-600, 600) so singing an octave below/above counts as the same note.
int foldOctave(int cents) => (((cents + 600) % 1200) + 1200) % 1200 - 600;

/// Scores a take: compares sung pitch samples with the target melody of the user's lines.
/// [transpose] is the semitone shift applied in the studio.
TakeScore scoreTake(
  List<LyricLine> lines,
  List<PitchSample> samples,
  SingChoice choice, [
  int transpose = 0,
]) {
  final mine = linesForChoice(lines, choice);
  final lineScores = <LineScore>[];
  var stabilitySum = 0.0;
  var stabilityCount = 0;

  for (final line in mine) {
    var onPitch = 0;
    var total = 0;
    var voiced = 0;
    var centsSum = 0;
    int? firstVoicedDelay;

    for (final note in line.notes) {
      final inNote = samples.where(
        (s) => s.tMs >= note.startMs && s.tMs < note.startMs + note.durMs,
      );
      final target = note.midi + transpose;
      final cents = <int>[];
      for (final s in inNote) {
        total++;
        final hz = s.hz;
        if (hz == null) continue;
        voiced++;
        firstVoicedDelay ??= s.tMs - line.startMs;
        final c = foldOctave(centsOff(hz, target));
        cents.add(c);
        centsSum += c;
        if (c.abs() <= onPitchCents) onPitch++;
      }
      if (cents.length > 2) {
        final mean = cents.reduce((a, b) => a + b) / cents.length;
        final sd = math.sqrt(
          cents.fold<double>(0, (a, b) => a + (b - mean) * (b - mean)) /
              cents.length,
        );
        stabilitySum += math.max(0, 100 - sd);
        stabilityCount++;
      }
    }

    final accuracy = total == 0 ? 0 : jsRound((onPitch / total) * 100);
    final coverage = total == 0 ? 0.0 : voiced / total;
    final delay = firstVoicedDelay ?? 1000;
    final timing = jsRound(
      math.max(
        0,
        math.min(100, coverage * 100 - math.max(0, delay - 150) / 10),
      ),
    );
    final avgCentsOff = voiced == 0 ? 0 : jsRound(centsSum / voiced);

    var verdict = Verdict.good;
    if (coverage < 0.2) {
      verdict = Verdict.missed;
    } else if (accuracy >= 80) {
      verdict = Verdict.great;
    } else if (delay > 400) {
      verdict = Verdict.late;
    } else if (avgCentsOff > 30) {
      verdict = Verdict.sharp;
    } else if (avgCentsOff < -30) {
      verdict = Verdict.flat;
    }

    lineScores.add(
      LineScore(
        lineId: line.id,
        accuracy: accuracy,
        timing: timing,
        avgCentsOff: avgCentsOff,
        verdict: verdict,
      ),
    );
  }

  int avg(List<int> xs) =>
      xs.isEmpty ? 0 : jsRound(xs.reduce((a, b) => a + b) / xs.length);
  final pitch = avg(lineScores.map((l) => l.accuracy).toList());
  final timing = avg(lineScores.map((l) => l.timing).toList());
  final stability = stabilityCount > 0
      ? jsRound(stabilitySum / stabilityCount)
      : 0;
  final overall = jsRound(pitch * 0.6 + timing * 0.25 + stability * 0.15);

  // Dart's List.sort is not guaranteed stable (JS Array.sort is), so use a
  // stable merge-insertion to keep equal-accuracy lines in original order.
  final candidates = lineScores
      .where((l) => l.verdict != Verdict.great)
      .toList();
  final tricky = _stableSort(candidates, (a, b) => a.accuracy - b.accuracy)
      .take(3)
      .map((l) => l.lineId)
      .toList();

  return TakeScore(
    overall: overall,
    pitch: pitch,
    timing: timing,
    stability: stability,
    lines: lineScores,
    trickySpots: tricky,
    tips: _tipsFor(lineScores),
  );
}

List<T> _stableSort<T>(List<T> xs, int Function(T a, T b) cmp) {
  final indexed = [for (var i = 0; i < xs.length; i++) (i, xs[i])];
  indexed.sort((a, b) {
    final c = cmp(a.$2, b.$2);
    return c != 0 ? c : a.$1 - b.$1;
  });
  return indexed.map((e) => e.$2).toList();
}

List<String> _tipsFor(List<LineScore> lines) {
  final tips = <String>[];
  int count(Verdict v) => lines.where((l) => l.verdict == v).length;
  if (count(Verdict.flat) >= 2) {
    tips.add(
      'You tend to go flat on longer notes — support with more breath and think "up" as you hold.',
    );
  }
  if (count(Verdict.sharp) >= 2) {
    tips.add(
      'Some notes are sharp — relax your throat and avoid pushing on higher notes.',
    );
  }
  if (count(Verdict.late) >= 2) {
    tips.add(
      'Entries are a little late — breathe in one beat before each line starts.',
    );
  }
  if (count(Verdict.missed) >= 1) {
    tips.add(
      'A few lines were missed — try the slower tempo (0.85×) and loop those lines.',
    );
  }
  if (tips.isEmpty) {
    tips.add('Great control! Try transposing up +1 to stretch your range.');
  }
  return tips;
}
