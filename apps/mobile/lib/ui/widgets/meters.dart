import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/core.dart';
import '../theme.dart';

/// Animated circular score (0..100): hairline track, score-coloured arc,
/// monospace number (web `ScoreRing`).
class ScoreRing extends StatelessWidget {
  const ScoreRing({super.key, required this.score, this.size = 180, this.stroke, this.label = 'Overall'});

  final int score;
  final double size;

  /// Arc width; defaults to size / 20 (min 6), like the web.
  final double? stroke;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = c.score(score);
    final w = stroke ?? (size / 20).clamp(6.0, 14.0);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: score.clamp(0, 100).toDouble()),
      duration: const Duration(milliseconds: 1400),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _RingPainter(v / 100, w, track: c.border, color: color),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  v.round().toString(),
                  style: monoStyle(
                    fontSize: size / 3.8,
                    fontWeight: FontWeight.w600,
                    color: size > 100 ? c.text : color,
                    height: 1.1,
                  ),
                ),
                if (label.isNotEmpty)
                  Text(label, style: context.text.labelSmall?.copyWith(color: c.textMuted)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.t, this.stroke, {required this.track, required this.color});
  final double t;
  final double stroke;
  final Color track;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final r = rect.deflate(stroke / 2);
    canvas.drawArc(
      r,
      0,
      math.pi * 2,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = track,
    );
    if (t <= 0) return;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawArc(r, -math.pi / 2, math.pi * 2 * t, false, p);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.t != t || old.stroke != stroke || old.track != track || old.color != color;
}

/// Colour for a cents error: green within 50, amber within 150, red beyond.
/// Pass [palette] (`context.colors`) inside a subtree pinned to dark.
Color centsColor(num cents, [AppPalette? palette]) {
  final p = palette ?? AppPalette.current;
  final c = cents.abs();
  if (c <= onPitchCents) return p.success;
  if (c <= 150) return p.warning;
  return p.danger;
}

/// Big live pitch meter: note name, Hz, and a needle showing cents.
///
/// With [targetMidi] the needle shows cents off the target (octave-folded);
/// otherwise cents off the nearest semitone.
class PitchMeter extends StatelessWidget {
  const PitchMeter({super.key, required this.hz, this.targetMidi, this.size = 240, this.listening = true});

  final double? hz;
  final int? targetMidi;
  final double size;
  final bool listening;

  @override
  Widget build(BuildContext context) {
    final pal = context.colors;
    final h = hz;
    double? cents;
    String note = '–';
    if (h != null) {
      final midi = hzToMidi(h);
      note = midiToName(midi);
      if (targetMidi != null) {
        cents = foldOctave(centsOff(h, targetMidi!)).toDouble();
      } else {
        cents = (midi - midi.roundToDouble()) * 100;
      }
    }
    final range = targetMidi != null ? 200.0 : 50.0;
    final color = cents == null ? pal.textFaint : centsColor(targetMidi != null ? cents : cents * 0.6, pal);
    return SizedBox(
      width: size,
      height: size * 0.78,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: cents == null ? 0 : (cents / range).clamp(-1.0, 1.0)),
        duration: const Duration(milliseconds: 120),
        builder: (context, needle, _) => CustomPaint(
          painter: _MeterPainter(
            needle: needle,
            active: cents != null,
            color: color,
            target: targetMidi != null,
            palette: pal,
          ),
          child: Align(
            alignment: const Alignment(0, 0.55),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 150),
                  style: displayStyle(fontSize: size * 0.22, color: h == null ? pal.textFaint : pal.text),
                  child: Text(note),
                ),
                Text(
                  h == null
                      ? (listening ? 'Sing something…' : 'Mic off')
                      : '${h.toStringAsFixed(1)} Hz · ${cents! >= 0 ? '+' : ''}${cents.round()}¢',
                  style: h == null
                      ? context.text.bodySmall?.copyWith(color: pal.textMuted)
                      : monoStyle(fontSize: 12, color: pal.textMuted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MeterPainter extends CustomPainter {
  _MeterPainter({
    required this.needle,
    required this.active,
    required this.color,
    required this.target,
    required this.palette,
  });

  final double needle; // -1..1
  final bool active;
  final Color color;
  final bool target;
  final AppPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height * 0.92);
    final r = size.width * 0.46;
    const start = math.pi * 1.1;
    const sweep = math.pi * 0.8;
    final arcRect = Rect.fromCircle(center: c, radius: r);
    // Track.
    canvas.drawArc(
      arcRect,
      start,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10
        ..strokeCap = StrokeCap.round
        ..color = palette.border,
    );
    // In-tune zone (±50 cents when targeting, ±10 otherwise).
    final zone = target ? 50 / 200 : 0.2;
    canvas.drawArc(
      arcRect,
      start + sweep / 2 - sweep / 2 * zone,
      sweep * zone,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10
        ..color = palette.tint(palette.success, 45),
    );
    // Ticks.
    for (var i = 0; i <= 10; i++) {
      final a = start + sweep * i / 10;
      final inner = r - (i % 5 == 0 ? 26 : 20);
      canvas.drawLine(
        c + Offset(math.cos(a), math.sin(a)) * inner,
        c + Offset(math.cos(a), math.sin(a)) * (r - 12),
        Paint()
          ..color = palette.textFaint
          ..strokeWidth = i % 5 == 0 ? 2 : 1,
      );
    }
    if (!active) return;
    final a = start + sweep / 2 + needle * sweep / 2;
    final tip = c + Offset(math.cos(a), math.sin(a)) * r;
    canvas.drawLine(
      c,
      tip,
      Paint()
        ..color = color
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(c, 4, Paint()..color = color);
    canvas.drawCircle(tip, 8, Paint()..color = color);
    canvas.drawCircle(tip, 3, Paint()..color = palette.card);
  }

  @override
  bool shouldRepaint(_MeterPainter old) =>
      old.needle != needle || old.active != active || old.color != color || old.palette != palette;
}

/// Solid accent mic button with a thin expanding ring while listening.
class ListeningPulse extends StatefulWidget {
  const ListeningPulse({super.key, required this.level, this.size = 72, this.active = true});

  final double level; // rms 0..~0.3
  final double size;
  final bool active;

  @override
  State<ListeningPulse> createState() => _ListeningPulseState();
}

class _ListeningPulseState extends State<ListeningPulse> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))
    ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final lvl = (widget.level * 6).clamp(0.0, 1.0);
    return SizedBox(
      width: widget.size * 1.6,
      height: widget.size * 1.6,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) => Stack(
          alignment: Alignment.center,
          children: [
            if (widget.active)
              Container(
                width: widget.size * (1 + 0.6 * _c.value),
                height: widget.size * (1 + 0.6 * _c.value),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: c.accent.withValues(alpha: (1 - _c.value) * 0.5), width: 1.5),
                ),
              ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 90),
              width: widget.size * (1 + 0.15 * lvl),
              height: widget.size * (1 + 0.15 * lvl),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: widget.active ? c.accent : c.card,
                border: widget.active ? null : Border.all(color: c.border),
              ),
              child: Icon(
                widget.active ? Icons.mic_rounded : Icons.mic_off_rounded,
                color: widget.active ? c.accentInk : c.textMuted,
                size: widget.size * 0.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
