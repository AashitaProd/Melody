import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/core.dart';
import '../../state/app_store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/range_strip.dart';
import 'pitch_match_screen.dart';
import 'sing_studio_screen.dart';
import 'voice_test_screen.dart';

/// Icon + colour + label for each exercise kind.
(IconData, Color, String) _kindStyle(ExerciseKind kind, AppPalette c) => switch (kind) {
  ExerciseKind.warmup => (Icons.local_fire_department_outlined, c.accent3, 'Warm-up'),
  ExerciseKind.pitch => (Icons.music_note_outlined, c.accent2, 'Pitch match'),
  ExerciseKind.range => (Icons.height_rounded, c.male, 'Range'),
  ExerciseKind.breath => (Icons.air_rounded, c.success, 'Breath'),
  ExerciseKind.trickySpot => (Icons.replay_rounded, c.female, 'Tricky spot'),
};

/// Coach tab: today's plan, exercises and tricky spots from recent takes.
class CoachScreen extends StatelessWidget {
  const CoachScreen({super.key});

  @override
  Widget build(BuildContext context) {
    // GET /api/coach/plan: built on the server from the voice profile + recent takes.
    final store = AppScope.of(context);
    final c = context.colors;
    final plan = store.dailyPlan;
    final done = plan.where((e) => e.done ?? false).length;
    final totalMin = plan.fold<int>(0, (s, e) => s + e.minutes);
    final doneMin = plan.where((e) => e.done ?? false).fold<int>(0, (s, e) => s + e.minutes);
    final spots = _recentTrickySpots(store);
    final bottomPad = 60 + MediaQuery.paddingOf(context).bottom + AppSpacing.xl;

    return ColoredBox(
      color: c.bg,
      child: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: c.accent,
          backgroundColor: c.card,
          onRefresh: () => store.loadPlan(silent: true),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.xl, AppSpacing.lg, bottomPad),
            children: [
              PageHeader(
                title: 'Today\'s practice',
                subtitle: plan.isEmpty
                    ? 'Your daily plan is built from your voice profile and recent takes.'
                    : '${plan.length} exercises · about $totalMin minutes, built for your voice',
                action: store.profile != null && !store.planRes.isLoading
                    ? _RefreshButton(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          store.loadPlan(refresh: true);
                        },
                      )
                    : null,
              ),
              if (store.profile == null || store.planNeedsVoiceTest) ...[
                AppCard(
                  color: c.accentSoft,
                  borderColor: c.tint(c.accent, 30),
                  padding: const EdgeInsets.all(AppSpacing.md),
                  onTap: () => pushPage(context, const VoiceTestScreen()),
                  child: Row(
                    children: [
                      IconBadge(Icons.graphic_eq_rounded, color: c.accent, size: 36),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Text(
                          'Take the 1-minute voice test so exercises fit your range.',
                          style: context.text.bodyMedium?.copyWith(color: c.text),
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, color: c.textMuted),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
              ],
              AppCard(
                padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, AppSpacing.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _PlanHeader(
                      done: done,
                      total: plan.length,
                      doneMin: doneMin,
                      totalMin: totalMin,
                      streak: store.streakDays,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _ProgressLine(frac: plan.isEmpty ? 0 : done / plan.length),
                    const SizedBox(height: AppSpacing.sm),
                    if (plan.isEmpty && store.planRes.isPending)
                      const LoadingView(label: 'Building your plan…', compact: true)
                    else if (plan.isEmpty && store.planRes.hasError)
                      ErrorView(error: store.planRes.error!, compact: true, onRetry: store.loadPlan)
                    else if (plan.isEmpty)
                      EmptyState(
                        icon: Icons.self_improvement_rounded,
                        title: store.planNeedsVoiceTest ? 'No plan yet' : 'Nothing planned today',
                        message: store.planNeedsVoiceTest
                            ? 'Take the voice test and your coach will build a daily plan for your range.'
                            : 'Sing a song and your coach will pick exercises from your takes.',
                      ),
                    for (var i = 0; i < plan.length; i++) ...[
                      if (i > 0) Divider(height: 1, thickness: 1, color: c.border),
                      _ExerciseRow(exercise: plan[i], onTap: () => _open(context, plan[i])),
                    ],
                    if (plan.isNotEmpty && done == plan.length) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Notice(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: 'Plan complete — great work! ',
                                style: TextStyle(fontWeight: FontWeight.w600, color: c.text),
                              ),
                              const TextSpan(text: 'Your streak is safe. Come back tomorrow for a fresh plan.'),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                    ],
                  ],
                ),
              ),
              if (spots.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.xxl),
                const SectionHeader('Tricky spots', subtitle: 'From your recent takes'),
                AppCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      for (var i = 0; i < spots.length; i++) ...[
                        if (i > 0) Divider(height: 1, thickness: 1, color: c.border),
                        _TrickySpotRow(spot: spots[i]),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  static void _open(BuildContext context, Exercise e) {
    final store = AppScope.read(context);
    switch (e.kind) {
      case ExerciseKind.pitch:
        pushPage(context, PitchMatchScreen(exerciseId: e.id));
      case ExerciseKind.trickySpot:
        final songId = e.songId;
        if (songId == null || store.songById(songId) == null) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('That song is no longer in your library.')));
          return;
        }
        pushPage(
          context,
          SingStudioScreen(songId: songId, choice: suggestedChoice(store.profile), loopLineId: e.lineId, tempo: 0.85),
        );
      case ExerciseKind.warmup:
      case ExerciseKind.range:
      case ExerciseKind.breath:
        showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          builder: (_) => _GuidedSheet(exercise: e),
        );
    }
  }
}

class _Spot {
  final Take take;
  final Song song;
  final LyricLine line;
  final LineScore? score;
  const _Spot(this.take, this.song, this.line, this.score);
}

List<_Spot> _recentTrickySpots(AppStore store) {
  final takes = [...store.takes]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  final seen = <String>{};
  final out = <_Spot>[];
  for (final t in takes) {
    final score = t.score;
    final song = store.songById(t.songId);
    if (score == null || song == null) continue;
    for (final id in score.trickySpots) {
      if (!seen.add(id)) continue;
      final line = song.lines.where((l) => l.id == id).firstOrNull;
      if (line == null) continue;
      out.add(_Spot(t, song, line, score.lines.where((l) => l.lineId == id).firstOrNull));
      if (out.length >= 4) return out;
    }
  }
  return out;
}

/// Small secondary "Refresh" button for the page header (web `Button variant=secondary size=sm`).
class _RefreshButton extends StatelessWidget {
  const _RefreshButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Tooltip(
      message: 'Build a new plan',
      child: Semantics(
        button: true,
        label: 'Build a new plan',
        excludeSemantics: true,
        child: Pressable(
          onTap: onTap,
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: c.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.refresh_rounded, size: 16, color: c.text),
                const SizedBox(width: 6),
                Text(
                  'Refresh',
                  style: context.text.labelLarge?.copyWith(color: c.text, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PlanHeader extends StatelessWidget {
  const _PlanHeader({
    required this.done,
    required this.total,
    required this.doneMin,
    required this.totalMin,
    required this.streak,
  });

  final int done;
  final int total;
  final int doneMin;
  final int totalMin;
  final int streak;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final muted = context.text.bodySmall?.copyWith(color: c.textMuted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text('Daily plan', style: context.text.titleLarge)),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '$done/$total',
                    style: monoStyle(fontSize: 13, color: c.text),
                  ),
                  const TextSpan(text: ' done'),
                ],
              ),
              style: muted,
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '$doneMin',
                    style: monoStyle(fontSize: 12, color: c.textMuted),
                  ),
                  const TextSpan(text: ' of '),
                  TextSpan(
                    text: '$totalMin',
                    style: monoStyle(fontSize: 12, color: c.textMuted),
                  ),
                  const TextSpan(text: ' min done'),
                ],
              ),
              style: muted,
            ),
            const SizedBox(width: AppSpacing.md),
            Icon(Icons.local_fire_department_outlined, color: c.accent3, size: 15),
            const SizedBox(width: 3),
            Flexible(
              child: Text('$streak-day streak', overflow: TextOverflow.ellipsis, style: muted),
            ),
          ],
        ),
      ],
    );
  }
}

/// Thin 4px progress line (web `h-1 rounded-full bg-line` with a success fill).
class _ProgressLine extends StatelessWidget {
  const _ProgressLine({required this.frac});

  final double frac;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.full),
      child: SizedBox(
        height: 4,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: frac.clamp(0.0, 1.0)),
          duration: const Duration(milliseconds: 500),
          curve: Curves.easeOutCubic,
          builder: (_, v, _) => Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: c.border),
              FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: v,
                child: ColoredBox(color: c.success),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExerciseRow extends StatelessWidget {
  const _ExerciseRow({required this.exercise, required this.onTap});

  final Exercise exercise;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final e = exercise;
    final done = e.done ?? false;
    final (icon, color, label) = _kindStyle(e.kind, c);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconBadge(icon, color: color, size: 36),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      decoration: done ? TextDecoration.lineThrough : null,
                      decorationColor: c.textFaint,
                      color: done ? c.textMuted : c.text,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: label),
                        const TextSpan(text: ' · '),
                        TextSpan(
                          text: '${e.minutes}',
                          style: monoStyle(fontSize: 12, color: c.textFaint),
                        ),
                        const TextSpan(text: ' min'),
                      ],
                    ),
                    style: context.text.bodySmall?.copyWith(color: c.textFaint),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    e.description,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.bodySmall?.copyWith(color: c.textMuted, height: 1.4),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Semantics(
              button: true,
              toggled: done,
              label: done ? 'Mark ${e.title} as not done' : 'Mark ${e.title} as done',
              excludeSemantics: true,
              child: Pressable(
                onTap: () {
                  HapticFeedback.lightImpact();
                  AppScope.read(context).toggleExercise(e.id).catchError((Object err) {
                    if (context.mounted) showError(context, err);
                  });
                },
                child: SizedBox(
                  width: 40,
                  height: 40,
                  child: Center(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      child: Icon(
                        done ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                        key: ValueKey(done),
                        size: 24,
                        color: done ? c.success : c.textFaint,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TrickySpotRow extends StatelessWidget {
  const _TrickySpotRow({required this.spot});

  final _Spot spot;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = spot;
    final cents = s.score?.avgCentsOff;
    final verdict = s.score?.verdict;
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: c.part(s.line.part), shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  s.song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.bodySmall?.copyWith(color: c.textFaint),
                ),
              ),
              if (verdict != null)
                Text(
                  '${capitalize(verdict.name)}${cents == null || cents == 0 ? '' : ' · ${cents > 0 ? '+' : ''}$cents¢'}',
                  style: monoStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: c.verdict(verdict)),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '“${s.line.text}”',
            style: displayStyle(fontSize: 17, fontWeight: FontWeight.w600, color: c.text, height: 1.35),
          ),
          const SizedBox(height: AppSpacing.md),
          GhostButton(
            label: 'Practice this line',
            icon: Icons.repeat_rounded,
            height: 40,
            expand: false,
            onPressed: () => pushPage(
              context,
              SingStudioScreen(songId: s.song.id, choice: s.take.choice, loopLineId: s.line.id, tempo: 0.85),
            ),
          ),
        ],
      ),
    );
  }
}

/// Bottom sheet with guided steps and a timer for warm-up / range / breath.
class _GuidedSheet extends StatefulWidget {
  const _GuidedSheet({required this.exercise});

  final Exercise exercise;

  @override
  State<_GuidedSheet> createState() => _GuidedSheetState();
}

class _GuidedSheetState extends State<_GuidedSheet> {
  Timer? _timer;
  late int _remaining = widget.exercise.minutes * 60;
  bool _running = false;
  int _elapsed = 0;

  static const _steps = {
    ExerciseKind.warmup: [
      'Relax your jaw, neck and shoulders.',
      'Close your lips loosely and blow so they buzz ("brrr").',
      'Keep the buzz going and slide from low to high and back.',
      'Repeat 5–6 times. Stay easy — no pushing.',
    ],
    ExerciseKind.range: [
      'Start on a comfortable low note.',
      'Sing a five-note scale up and down on "ah": 1-2-3-4-5-4-3-2-1.',
      'Move up a semitone and repeat.',
      'Stop as soon as anything feels tight — that\'s today\'s edge.',
    ],
    ExerciseKind.breath: [
      'Sit tall, one hand on your belly.',
      'Breathe in through your nose for 4.',
      'Hold gently for 7.',
      'Breathe out slowly through your lips for 8. Repeat 4 times.',
    ],
  };

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _toggle() {
    HapticFeedback.selectionClick();
    if (_running) {
      _timer?.cancel();
      setState(() => _running = false);
      return;
    }
    setState(() => _running = true);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() {
        _remaining = math.max(0, _remaining - 1);
        _elapsed++;
      });
      if (_remaining == 0) {
        t.cancel();
        HapticFeedback.heavyImpact();
        setState(() => _running = false);
      }
    });
  }

  /// 4-7-8 breathing phase label for the breath exercise.
  String get _breathPhase {
    final t = _elapsed % 19;
    if (t < 4) return 'Breathe in · ${4 - t}';
    if (t < 11) return 'Hold · ${11 - t}';
    return 'Breathe out · ${19 - t}';
  }

  double get _breathScale {
    final t = _elapsed % 19;
    if (t < 4) return 0.6 + 0.4 * (t + 1) / 4;
    if (t < 11) return 1;
    return 1 - 0.4 * (t - 10) / 8;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final e = widget.exercise;
    final (icon, color, label) = _kindStyle(e.kind, c);
    final store = AppScope.of(context);
    final p = store.effectiveProfile;
    final steps = _steps[e.kind] ?? const <String>[];
    final mm = (_remaining ~/ 60).toString();
    final ss = (_remaining % 60).toString().padLeft(2, '0');
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconBadge(icon, color: color, size: 44),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: label),
                            const TextSpan(text: ' · '),
                            TextSpan(
                              text: '${e.minutes}',
                              style: monoStyle(fontSize: 12, color: c.textFaint),
                            ),
                            const TextSpan(text: ' min'),
                          ],
                        ),
                        style: context.text.bodySmall?.copyWith(color: c.textFaint),
                      ),
                      const SizedBox(height: 2),
                      Text(e.title, style: context.text.titleLarge),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Text(e.description, style: context.text.bodyMedium?.copyWith(color: c.textMuted)),
            const SizedBox(height: AppSpacing.lg),
            if (e.kind == ExerciseKind.breath)
              SizedBox(
                height: 150,
                child: Center(
                  child: AnimatedScale(
                    scale: _running ? _breathScale : 0.75,
                    duration: const Duration(milliseconds: 950),
                    curve: Curves.easeInOut,
                    child: Container(
                      width: 130,
                      height: 130,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: c.tint(color, 14),
                        border: Border.all(color: c.tint(color, 45), width: 1.5),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        _running ? _breathPhase : 'Ready',
                        textAlign: TextAlign.center,
                        style: context.text.labelLarge?.copyWith(color: c.text),
                      ),
                    ),
                  ),
                ),
              )
            else if (e.kind == ExerciseKind.range)
              AppCard(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(
                      TextSpan(
                        children: [
                          const TextSpan(text: 'Your comfort zone: '),
                          TextSpan(
                            text: '${midiToName(p.comfortLowMidi)} – ${midiToName(p.comfortHighMidi)}',
                            style: monoStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.text),
                          ),
                        ],
                      ),
                      style: context.text.labelLarge?.copyWith(color: c.textMuted),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    RangeStrip(
                      low: p.lowestMidi,
                      high: p.highestMidi,
                      comfortLow: p.comfortLowMidi,
                      comfortHigh: p.comfortHighMidi,
                      height: 48,
                      showLabels: false,
                    ),
                  ],
                ),
              ),
            const SizedBox(height: AppSpacing.lg),
            for (var i = 0; i < steps.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 24,
                      height: 24,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: c.card,
                        shape: BoxShape.circle,
                        border: Border.all(color: c.borderStrong),
                      ),
                      child: Text(
                        '${i + 1}',
                        style: monoStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: c.textMuted),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(steps[i], style: context.text.bodyMedium?.copyWith(color: c.text)),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: AppSpacing.sm),
            Container(
              padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.md, AppSpacing.md),
              decoration: BoxDecoration(
                color: c.bgElevated,
                borderRadius: BorderRadius.circular(AppRadius.lg),
                border: Border.all(color: c.border),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '$mm:$ss',
                    style: monoStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w600,
                      color: _remaining == 0 ? c.success : c.text,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Flexible(
                    child: GhostButton(
                      label: _running ? 'Pause' : (_remaining == 0 ? 'Done' : 'Start timer'),
                      icon: _running ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      expand: false,
                      height: 40,
                      onPressed: _remaining == 0 ? null : _toggle,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            PrimaryButton(
              label: (e.done ?? false) ? 'Already done' : 'Mark done',
              icon: Icons.check_rounded,
              onPressed: () {
                final messenger = ScaffoldMessenger.of(context);
                store.completeExercise(e.id).catchError((Object err) {
                  messenger.showSnackBar(SnackBar(content: Text(errorText(err))));
                });
                Navigator.of(context).pop();
              },
            ),
          ],
        ),
      ),
    );
  }
}
