import 'package:flutter/material.dart';

import '../../core/core.dart';
import '../theme.dart';

/// Piano-keyboard strip highlighting a vocal range (and comfort range), in
/// the theme's key colours (web `PianoRange`). The live note's key turns green.
class RangeStrip extends StatelessWidget {
  const RangeStrip({
    super.key,
    required this.low,
    required this.high,
    this.comfortLow,
    this.comfortHigh,
    this.liveMidi,
    this.fromMidi = 36, // C2
    this.toMidi = 84, // C6
    this.height = 64,
    this.showLabels = true,
  });

  final int? low;
  final int? high;
  final int? comfortLow;
  final int? comfortHigh;
  final double? liveMidi;
  final int fromMidi;
  final int toMidi;
  final double height;
  final bool showLabels;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: height,
          child: CustomPaint(
            painter: _RangePainter(
              low: low,
              high: high,
              comfortLow: comfortLow,
              comfortHigh: comfortHigh,
              liveMidi: liveMidi,
              from: fromMidi,
              to: toMidi,
              palette: c,
            ),
          ),
        ),
        if (showLabels) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Text(midiToName(fromMidi), style: monoStyle(color: c.textFaint, fontSize: 10.5)),
              const Spacer(),
              if (low != null && high != null)
                Text(
                  '${midiToName(low!)} – ${midiToName(high!)}',
                  style: monoStyle(color: c.textMuted, fontSize: 12),
                ),
              const Spacer(),
              Text(midiToName(toMidi), style: monoStyle(color: c.textFaint, fontSize: 10.5)),
            ],
          ),
        ],
      ],
    );
  }
}

bool _isBlack(int midi) => const {1, 3, 6, 8, 10}.contains(midi % 12);

class _RangePainter extends CustomPainter {
  _RangePainter({
    required this.low,
    required this.high,
    required this.comfortLow,
    required this.comfortHigh,
    required this.liveMidi,
    required this.from,
    required this.to,
    required this.palette,
  });

  final int? low, high, comfortLow, comfortHigh;
  final double? liveMidi;
  final int from, to;
  final AppPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final whites = [for (var m = from; m <= to; m++) if (!_isBlack(m)) m];
    final ww = size.width / whites.length;
    final whiteX = <int, double>{};
    for (var i = 0; i < whites.length; i++) {
      whiteX[whites[i]] = i * ww;
    }

    bool inRange(int m, int? a, int? b) => a != null && b != null && m >= a && m <= b;

    final p = palette;
    final live = liveMidi;
    final cur = live?.round();

    Color keyColor(int m, {required bool black}) {
      if (cur == m) return p.success;
      if (inRange(m, comfortLow, comfortHigh)) return black ? p.keyComfortBlack : p.keyComfortB;
      if (inRange(m, low, high)) return black ? p.keyRangeBlack : p.keyRange;
      return black ? p.keyBlack : p.keyWhite;
    }

    final rrect = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(AppRadius.sm));
    canvas.save();
    canvas.clipRRect(rrect);
    canvas.drawRect(Offset.zero & size, Paint()..color = p.border);

    // White keys.
    for (final m in whites) {
      final r = Rect.fromLTWH(whiteX[m]! + 0.5, 0, ww - 1, size.height);
      canvas.drawRRect(
        RRect.fromRectAndCorners(r, bottomLeft: const Radius.circular(3), bottomRight: const Radius.circular(3)),
        Paint()..color = keyColor(m, black: false),
      );
    }
    // Black keys.
    final bw = ww * 0.62;
    for (var m = from; m <= to; m++) {
      if (!_isBlack(m)) continue;
      final leftWhite = whiteX[m - 1];
      if (leftWhite == null) continue;
      final x = leftWhite + ww - bw / 2;
      final r = Rect.fromLTWH(x, 0, bw, size.height * 0.6);
      canvas.drawRRect(
        RRect.fromRectAndCorners(r, bottomLeft: const Radius.circular(2), bottomRight: const Radius.circular(2)),
        Paint()..color = keyColor(m, black: true),
      );
    }

    // Live marker: a thin line at the exact (fractional) pitch.
    if (live != null && live >= from && live <= to) {
      final x = _xFor(live, whiteX, ww);
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        Paint()
          ..color = p.success
          ..strokeWidth = 2,
      );
    }
    canvas.restore();
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = p.border,
    );
  }

  double _xFor(double midi, Map<int, double> whiteX, double ww) {
    final m = midi.floor();
    final frac = midi - m;
    double centre(int k) {
      if (_isBlack(k)) return (whiteX[k - 1] ?? 0) + ww;
      return (whiteX[k] ?? 0) + ww / 2;
    }

    return centre(m) + (centre(m + 1) - centre(m)) * frac;
  }

  @override
  bool shouldRepaint(_RangePainter old) =>
      old.low != low ||
      old.high != high ||
      old.liveMidi != liveMidi ||
      old.comfortLow != comfortLow ||
      old.comfortHigh != comfortHigh ||
      old.palette != palette;
}
