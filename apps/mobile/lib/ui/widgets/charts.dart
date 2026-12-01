import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../core/core.dart';
import '../theme.dart';

/// Accuracy trend line (fl_chart). [compact] hides axes for small cards.
class AccuracyChart extends StatelessWidget {
  const AccuracyChart({super.key, required this.points, this.compact = false, this.height = 160});

  final List<ProgressPoint> points;
  final bool compact;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // One point gives fl_chart a zero-width x range: the axes collapse to the
    // left edge. Show the same hint as the home card instead.
    if (points.length < 2) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
        child: Text(
          'Sing a few takes and your accuracy trend shows up here.',
          style: context.text.bodySmall?.copyWith(color: c.textMuted),
        ),
      );
    }
    final spots = [for (var i = 0; i < points.length; i++) FlSpot(i.toDouble(), points[i].accuracy.toDouble())];
    final minY = (points.map((p) => p.accuracy).reduce((a, b) => a < b ? a : b) - 8).clamp(0, 100).toDouble();
    final maxY = (points.map((p) => p.accuracy).reduce((a, b) => a > b ? a : b) + 6).clamp(0, 100).toDouble();
    return SizedBox(
      height: height,
      child: LineChart(
        LineChartData(
          minY: minY,
          maxY: maxY,
          minX: 0,
          maxX: (points.length - 1).toDouble(),
          gridData: FlGridData(
            show: !compact,
            drawVerticalLine: false,
            horizontalInterval: 10,
            getDrawingHorizontalLine: (_) => FlLine(color: c.border, strokeWidth: 1, dashArray: const [3, 3]),
          ),
          borderData: FlBorderData(show: false),
          titlesData: compact
              ? const FlTitlesData(show: false)
              : FlTitlesData(
                  topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 32,
                      interval: 10,
                      getTitlesWidget: (v, meta) => SideTitleWidget(
                        meta: meta,
                        child: Text('${v.round()}', style: monoStyle(color: c.textFaint, fontSize: 10)),
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 24,
                      interval: 1,
                      getTitlesWidget: (v, meta) {
                        final i = v.round();
                        if (i < 0 || i >= points.length || (i % 3 != 0 && i != points.length - 1)) {
                          return const SizedBox.shrink();
                        }
                        final d = points[i].date;
                        return SideTitleWidget(
                          meta: meta,
                          child: Text(d.substring(8), style: monoStyle(color: c.textFaint, fontSize: 10)),
                        );
                      },
                    ),
                  ),
                ),
          lineTouchData: LineTouchData(
            enabled: !compact,
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => c.text,
              tooltipBorderRadius: BorderRadius.circular(AppRadius.sm),
              getTooltipItems: (spots) => spots
                  .map((s) => LineTooltipItem(
                        '${points[s.x.round()].date.substring(5)}\n${s.y.round()}%',
                        monoStyle(color: c.bg, fontWeight: FontWeight.w600, fontSize: 12),
                      ))
                  .toList(),
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              isCurved: true,
              curveSmoothness: 0.25,
              preventCurveOverShooting: true,
              barWidth: 2,
              color: c.accent,
              dotData: FlDotData(
                show: true,
                checkToShowDot: (s, _) => s.x == spots.last.x,
                getDotPainter: (_, _, _, _) =>
                    FlDotCirclePainter(radius: 3.5, color: c.card, strokeWidth: 2, strokeColor: c.accent),
              ),
              belowBarData: BarAreaData(show: true, color: c.tint(c.accent, 8)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Daily practice minutes as bars (fl_chart).
class MinutesChart extends StatelessWidget {
  const MinutesChart({super.key, required this.points, this.height = 120});

  final List<ProgressPoint> points;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final maxM = points.isEmpty ? 0 : points.map((p) => p.minutes).reduce((a, b) => a > b ? a : b);
    // No bars to draw: a blank box with stray day labels reads as broken.
    if (maxM == 0) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
        child: Text(
          'Your practice time shows up here once you start singing.',
          style: context.text.bodySmall?.copyWith(color: c.textMuted),
        ),
      );
    }
    return SizedBox(
      height: height,
      child: BarChart(
        BarChartData(
          maxY: (maxM + 4).toDouble(),
          gridData: const FlGridData(show: false),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 20,
                getTitlesWidget: (v, meta) {
                  final i = v.round();
                  if (i < 0 || i >= points.length) return const SizedBox.shrink();
                  const days = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
                  final d = DateTime.tryParse(points[i].date);
                  return SideTitleWidget(
                    meta: meta,
                    child: Text(d == null ? '' : days[d.weekday - 1],
                        style: TextStyle(color: c.textFaint, fontSize: 10)),
                  );
                },
              ),
            ),
          ),
          barTouchData: BarTouchData(
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => c.text,
              tooltipBorderRadius: BorderRadius.circular(AppRadius.sm),
              getTooltipItem: (g, _, r, _) => BarTooltipItem(
                '${r.toY.round()} min',
                monoStyle(color: c.bg, fontWeight: FontWeight.w600, fontSize: 12),
              ),
            ),
          ),
          barGroups: [
            for (var i = 0; i < points.length; i++)
              BarChartGroupData(x: i, barRods: [
                BarChartRodData(
                  toY: points[i].minutes.toDouble(),
                  width: 10,
                  borderRadius: BorderRadius.circular(AppRadius.xs),
                  color: points[i].minutes == 0 ? c.border : c.accent,
                ),
              ]),
          ],
        ),
      ),
    );
  }
}
