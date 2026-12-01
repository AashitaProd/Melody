import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/core.dart';
import '../theme.dart';
import 'meters.dart';

/// A target note bar in the lane (already transposed).
class LaneNote {
  final int startMs;
  final int endMs;
  final int midi;
  final bool mine;
  final Color color;
  const LaneNote({
    required this.startMs,
    required this.endMs,
    required this.midi,
    required this.mine,
    required this.color,
  });
}

/// One point of the user's live pitch trace in song time.
class TracePoint {
  final int tMs;
  final double? midi;
  const TracePoint(this.tMs, this.midi);
}

/// Scrolling "piano roll" lane: target bars for the user's lines, faint bars
/// for the partner, and the user's live pitch trace coloured by accuracy.
///
/// Drawn flat on [palette] (dark by default: the lane lives in Sing Studio,
/// which is pinned to the dark theme). Pass `context.colors` to follow the
/// surrounding theme instead.
class PitchLanePainter extends CustomPainter {
  PitchLanePainter({
    required this.notes,
    required this.trace,
    required this.nowMs,
    required this.lowMidi,
    required this.highMidi,
    this.beforeMs = 2500,
    this.afterMs = 4500,
    this.palette = UiPalette.dark,
  });

  final AppPalette palette;

  final List<LaneNote> notes;
  final List<TracePoint> trace;
  final double nowMs;
  final int lowMidi;
  final int highMidi;
  final int beforeMs;
  final int afterMs;

  static const playheadFrac = 0.32;

  @override
  void paint(Canvas canvas, Size size) {
    final span = (beforeMs + afterMs).toDouble();
    final pxPerMs = size.width / span;
    final x0 = size.width * playheadFrac;
    double xFor(num t) => x0 + (t - nowMs) * pxPerMs;
    final rows = (highMidi - lowMidi + 1).toDouble();
    final rowH = size.height / rows;
    double yFor(double midi) => size.height - (midi - lowMidi + 0.5) * rowH;

    final rr = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(AppRadius.lg));
    canvas.save();
    canvas.clipRRect(rr);
    canvas.drawRRect(rr, Paint()..color = palette.card);

    // Semitone grid, labelled on C and on the edges.
    final labelStyle = TextStyle(color: palette.textFaint, fontSize: 9, fontWeight: FontWeight.w500);
    for (var m = lowMidi; m <= highMidi; m++) {
      final y = yFor(m.toDouble());
      final isC = m % 12 == 0;
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        Paint()
          ..color = isC ? palette.borderStrong : palette.border.withValues(alpha: 0.6)
          ..strokeWidth = isC ? 1 : 0.5,
      );
      if (isC || m == lowMidi || m == highMidi) {
        final tp = TextPainter(
          text: TextSpan(text: midiToName(m), style: labelStyle),
          textDirection: TextDirection.ltr,
        )..layout();
        // Drop an edge label that would sit on top of a nearby C label.
        final semisToC = m == lowMidi ? (12 - m % 12) % 12 : m % 12;
        final crowded = !isC && semisToC > 0 && semisToC * rowH < tp.height + 2;
        if (!crowded) tp.paint(canvas, Offset(6, y - tp.height / 2));
      }
    }

    final tMin = nowMs - beforeMs;
    final tMax = nowMs + afterMs;

    // Target bars.
    for (final n in notes) {
      if (n.endMs < tMin || n.startMs > tMax) continue;
      final active = nowMs >= n.startMs && nowMs < n.endMs;
      final y = yFor(n.midi.toDouble());
      final h = math.max(6.0, rowH * (n.mine ? 0.8 : 0.45));
      final r = RRect.fromRectAndRadius(
        Rect.fromLTRB(xFor(n.startMs), y - h / 2, xFor(n.endMs), y + h / 2),
        Radius.circular(h / 2),
      );
      if (n.mine) {
        canvas.drawRRect(r, Paint()..color = n.color.withValues(alpha: active ? 1 : 0.55));
        if (active) {
          canvas.drawRRect(
            r.inflate(1.5),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5
              ..color = palette.text.withValues(alpha: 0.7),
          );
        }
      } else {
        canvas.drawRRect(r, Paint()..color = n.color.withValues(alpha: 0.2));
      }
    }

    // User trace, octave-folded onto the target (or the lane) and coloured.
    LaneNote? targetAt(int t) {
      for (final n in notes) {
        if (n.mine && t >= n.startMs && t < n.endMs) return n;
      }
      return null;
    }

    final centre = (lowMidi + highMidi) / 2;
    Offset? prev;
    for (final p in trace) {
      if (p.tMs < tMin - 100 || p.tMs > nowMs + 50) {
        prev = null;
        continue;
      }
      final midi = p.midi;
      if (midi == null) {
        prev = null;
        continue;
      }
      final target = targetAt(p.tMs);
      double shown;
      Color color;
      if (target != null) {
        final cents = foldOctave(jsRound((midi - target.midi) * 100));
        shown = target.midi + cents / 100;
        color = centsColor(cents, palette);
      } else {
        // Fold into the octave closest to the lane centre.
        shown = midi;
        while (shown - centre > 6) {
          shown -= 12;
        }
        while (centre - shown > 6) {
          shown += 12;
        }
        color = palette.textMuted;
      }
      shown = shown.clamp(lowMidi.toDouble() - 0.4, highMidi + 0.4);
      final pt = Offset(xFor(p.tMs), yFor(shown));
      if (prev != null && (pt.dx - prev.dx) < 30 && (pt.dy - prev.dy).abs() < rowH * 5) {
        canvas.drawLine(
          prev,
          pt,
          Paint()
            ..color = color
            ..strokeWidth = 3
            ..strokeCap = StrokeCap.round,
        );
      } else {
        canvas.drawCircle(pt, 2, Paint()..color = color);
      }
      prev = pt;
    }

    // Playhead.
    canvas.drawLine(
      Offset(x0, 0),
      Offset(x0, size.height),
      Paint()
        ..color = palette.text.withValues(alpha: 0.45)
        ..strokeWidth = 1,
    );
    // Live dot.
    if (trace.isNotEmpty && trace.last.midi != null && nowMs - trace.last.tMs < 200) {
      final last = trace.last;
      final target = targetAt(last.tMs);
      var shown = last.midi!;
      var color = palette.text;
      if (target != null) {
        final cents = foldOctave(jsRound((shown - target.midi) * 100));
        shown = target.midi + cents / 100;
        color = centsColor(cents, palette);
      } else {
        while (shown - centre > 6) {
          shown -= 12;
        }
        while (centre - shown > 6) {
          shown += 12;
        }
      }
      final y = yFor(shown.clamp(lowMidi.toDouble() - 0.4, highMidi + 0.4));
      canvas.drawCircle(Offset(x0, y), 7, Paint()..color = palette.card);
      canvas.drawCircle(Offset(x0, y), 5, Paint()..color = color);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(PitchLanePainter old) => true;
}
