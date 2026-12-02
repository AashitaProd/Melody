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

/// A word over the note bars. [first] marks the first word of a phrase.
class LaneWord {
  final WordTiming word;
  final bool mine;
  final bool first;
  final Color color;
  const LaneWord({required this.word, required this.mine, required this.first, required this.color});
}

/// The words of a lane, laid out once so that they scroll without jumping.
/// Owned by the screen: call [dispose] when it goes away.
class LaneWords {
  LaneWords(this.words, {required this.style, required this.palette});

  final List<LaneWord> words;
  final TextStyle style;
  final AppPalette palette;

  static const height = 20.0;
  static const _firstPad = 8.0;

  String? _key;
  List<Rect> _boxes = const [];
  final _painters = <(int, Color?), TextPainter>{};

  /// A word in one colour; null is the dark outline that keeps it readable over the bars.
  TextPainter _painter(int i, Color? color) => _painters[(i, color)] ??= TextPainter(
    text: TextSpan(
      text: words[i].word.text,
      style: color != null
          ? style.copyWith(color: color)
          : style.copyWith(
              foreground: Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 4
                ..strokeJoin = StrokeJoin.round
                ..color = palette.card,
            ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();

  /// Boxes in px with x measured from song time 0. A word goes over its note,
  /// moved up or down when that would cover another word.
  List<Rect> layout({
    required String key,
    required List<LaneNote> notes,
    required double pxPerMs,
    required double Function(double midi) yFor,
    required double midMidi,
    required int transpose,
    required double barH,
    required double top,
    required double bottom,
  }) {
    if (key == _key) return _boxes;
    final bars = [
      for (final n in notes)
        Rect.fromLTRB(n.startMs * pxPerMs, yFor(n.midi.toDouble()) - barH / 2, n.endMs * pxPerMs, yFor(n.midi.toDouble()) + barH / 2),
    ];
    final boxes = <Rect>[];
    for (var i = 0; i < words.length; i++) {
      final lw = words[i];
      final pad = lw.first ? _firstPad : 0.0;
      final w = _painter(i, palette.text).width + pad * 2;
      final x = lw.word.startMs * pxPerMs - pad;
      final midi = lw.word.midi;
      final bar = yFor(midi == null ? midMidi : (midi + transpose).toDouble());
      final above = bar - barH / 2 - height - 1;
      final below = bar + barH / 2 + 1;
      final near = bars.where((b) => b.left < x + w && b.right > x).toList();
      final tries = [above, below, above - height, below + height, above - height * 2, below + height * 2];
      var bestY = above;
      var bestCost = double.infinity;
      for (var t = 0; t < tries.length; t++) {
        final y = tries[t].clamp(top, bottom - height).toDouble();
        var cost = t * 12 + (y - tries[t]).abs() * 2;
        for (final b in boxes.skip(math.max(0, boxes.length - 10))) {
          final ox = math.min(x + w, b.right) - math.max(x, b.left) + 5;
          final oy = math.min(y, b.top) + height - math.max(y, b.top);
          if (ox > 0 && oy > 2) cost += 100 + ox * oy;
        }
        for (final b in near) {
          if (math.min(y + height, b.bottom) - math.max(y, b.top) > 1) cost += 10;
        }
        if (cost < bestCost) {
          bestCost = cost;
          bestY = y;
        }
      }
      boxes.add(Rect.fromLTWH(x, bestY, w, height));
    }
    _key = key;
    return _boxes = boxes;
  }

  void paintWord(Canvas canvas, int i, Rect box, double nowMs) {
    final lw = words[i];
    final done = nowMs >= lw.word.endMs;
    final now = !done && nowMs >= lw.word.startMs;
    final alpha = done
        ? 0.4
        : lw.mine
        ? 1.0
        : 0.55;
    final text = _painter(i, (done ? lw.color : palette.text).withValues(alpha: alpha));
    final at = Offset(box.left + (lw.first ? _firstPad : 0), box.center.dy - text.height / 2);
    if (lw.first) {
      // The first word of a phrase stands out: this is where to come in.
      final pill = RRect.fromRectAndRadius(box, const Radius.circular(height / 2));
      canvas.drawRRect(pill, Paint()..color = palette.card.withValues(alpha: alpha));
      canvas.drawRRect(
        pill,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = lw.color.withValues(alpha: alpha),
      );
    } else {
      _painter(i, null).paint(canvas, at);
    }
    text.paint(canvas, at);
    if (!now) return;
    // Typed in time: the letters fill with the part's colour as they are sung.
    final f = ((nowMs - lw.word.startMs) / math.max(1, lw.word.endMs - lw.word.startMs)).clamp(0.0, 1.0);
    final w = text.width * f;
    final color = lw.color.withValues(alpha: alpha);
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(at.dx, box.top, w, height));
    _painter(i, color).paint(canvas, at);
    canvas.restore();
    canvas.drawRect(Rect.fromLTWH(at.dx, box.bottom - 1.5, w, 2), Paint()..color = color);
  }

  void dispose() {
    for (final p in _painters.values) {
      p.dispose();
    }
    _painters.clear();
  }
}

/// Scrolling "piano roll" lane: target bars for the user's lines, faint bars
/// for the partner, the words over them, and the user's live pitch trace
/// coloured by accuracy.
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
    this.words,
    this.transpose = 0,
    this.palette = UiPalette.dark,
  });

  final AppPalette palette;

  final List<LaneNote> notes;
  final List<TracePoint> trace;
  final double nowMs;
  final int lowMidi;
  final int highMidi;
  final LaneWords? words;

  /// Already in [notes]; the words still carry the song's own pitches.
  final int transpose;

  /// The view is this long, within scroll speeds that leave time to read.
  static const _viewMs = 6000;
  static const _minPxPerMs = 0.07;
  static const _maxPxPerMs = 0.09;

  /// Room above the notes for the Slow button and the live pitch, and below for the legend.
  static const _padTop = 48.0;
  static const _padBottom = 26.0;

  @override
  void paint(Canvas canvas, Size size) {
    final pxPerMs = (size.width / _viewMs).clamp(_minPxPerMs, _maxPxPerMs).toDouble();
    final x0 = math.min(size.width * 0.3, 260.0);
    double xFor(num t) => x0 + (t - nowMs) * pxPerMs;
    final rowH = (size.height - _padTop - _padBottom) / math.max(1, highMidi - lowMidi);
    double yFor(double midi) => size.height - _padBottom - (midi - lowMidi) * rowH;

    final rr = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(AppRadius.lg));
    canvas.save();
    canvas.clipRRect(rr);
    canvas.drawRRect(rr, Paint()..color = palette.card);

    // Only the C and G lines, named: enough to read the height, nothing more.
    final labelStyle = TextStyle(color: palette.textFaint, fontSize: 10, fontWeight: FontWeight.w500);
    for (var m = lowMidi; m <= highMidi; m++) {
      final isC = m % 12 == 0;
      if (!isC && m % 12 != 7) continue;
      final y = yFor(m.toDouble());
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        Paint()
          ..color = palette.text.withValues(alpha: isC ? 0.10 : 0.04)
          ..strokeWidth = 1,
      );
      final tp = TextPainter(
        text: TextSpan(text: midiToName(m), style: labelStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(8, y - tp.height - 1));
      tp.dispose();
    }

    final tMin = nowMs - x0 / pxPerMs;
    final tMax = nowMs + (size.width - x0) / pxPerMs;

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

    // The words, each over the note it is sung on.
    final lane = words;
    if (lane != null) {
      final boxes = lane.layout(
        key: '${size.height}|$pxPerMs|$lowMidi|$highMidi|$transpose',
        notes: notes,
        pxPerMs: pxPerMs,
        yFor: yFor,
        midMidi: (lowMidi + highMidi) / 2,
        transpose: transpose,
        barH: math.max(6.0, rowH * 0.8),
        top: _padTop - LaneWords.height,
        bottom: size.height - _padBottom,
      );
      final scroll = x0 - nowMs * pxPerMs;
      for (var i = 0; i < boxes.length; i++) {
        final box = boxes[i].translate(scroll, 0);
        if (box.left > size.width || box.right < 0) continue;
        lane.paintWord(canvas, i, box, nowMs);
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
