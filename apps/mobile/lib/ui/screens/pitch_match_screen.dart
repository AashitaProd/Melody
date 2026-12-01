import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../audio/mic_pitch.dart';
import '../../audio/synth.dart';
import '../../audio/wav_player.dart';
import '../../core/core.dart';
import '../../state/app_store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/meters.dart';
import '../widgets/onboarding_mic.dart';

/// Milliseconds the user must hold the note within [onPitchCents].
const _holdMs = 2000;

/// Off-pitch / silent gaps shorter than this don't reset the hold.
const _graceMs = 250;

/// Length of the reference tone.
const _toneMs = 1600;

const _rounds = 5;

enum _Phase { intro, active, done }

/// Coach exercise: hear a note in your comfort range, then hold it for 2 s.
class PitchMatchScreen extends StatefulWidget {
  const PitchMatchScreen({super.key, this.exerciseId});

  /// The daily-plan exercise to mark done on completion.
  final String? exerciseId;

  @override
  State<PitchMatchScreen> createState() => _PitchMatchScreenState();
}

class _PitchMatchScreenState extends State<PitchMatchScreen> {
  final MicPitchStream _mic = MicPitchStream();
  final WavPlayer _player = WavPlayer();
  StreamSubscription<PitchReading>? _sub;
  MicStartResult? _micResult;
  bool _starting = false;

  _Phase _phase = _Phase.intro;
  late List<int> _targets;
  int _round = 0;
  final List<int?> _passMs = []; // time-to-pass per round (null = skipped)

  double? _hz;
  int? _cents;
  double _heldMs = 0;
  DateTime? _lastGood;
  DateTime _toneUntil = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _roundStart = DateTime.now();
  bool _passed = false;
  Timer? _advance;

  bool _targetsReady = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_targetsReady) return;
    _targetsReady = true;
    final p = AppScope.read(context).effectiveProfile;
    _targets = _pickTargets(p.comfortLowMidi, p.comfortHighMidi, widget.exerciseId ?? 'pitch');
  }

  /// Deterministic notes spread across the comfort range.
  static List<int> _pickTargets(int lo, int hi, String seedKey) {
    if (hi <= lo) hi = lo + 4;
    final rnd = seeded(hashString('$seedKey-$lo-$hi'));
    const anchors = [0.35, 0.65, 0.2, 0.8, 0.5];
    final out = <int>[];
    for (final a in anchors) {
      final jitter = (rnd() - 0.5) * 0.12;
      var m = (lo + (hi - lo) * (a + jitter)).round().clamp(lo, hi);
      if (out.isNotEmpty && out.last == m) m = (m + 2 <= hi) ? m + 2 : m - 2;
      out.add(m.clamp(lo, hi));
    }
    return out;
  }

  int get _target => _targets[_round];

  @override
  void dispose() {
    _advance?.cancel();
    _sub?.cancel();
    _mic.dispose();
    _player.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() => _starting = true);
    final r = await _mic.start();
    if (!mounted) return;
    setState(() {
      _starting = false;
      _micResult = r;
    });
    if (r != MicStartResult.ok) return;
    _sub ??= _mic.readings.listen(_onReading);
    setState(() {
      _phase = _Phase.active;
      _round = 0;
      _passMs.clear();
    });
    await _beginRound();
  }

  Future<void> _beginRound() async {
    _advance?.cancel();
    setState(() {
      _heldMs = 0;
      _lastGood = null;
      _passed = false;
      _hz = null;
      _cents = null;
    });
    await _playTarget();
    _roundStart = DateTime.now();
  }

  Future<void> _playTarget() async {
    HapticFeedback.selectionClick();
    _toneUntil = DateTime.now().add(const Duration(milliseconds: _toneMs + 250));
    setState(() {
      _heldMs = 0;
      _lastGood = null;
    });
    await _player.load(toneWav(_target, ms: _toneMs, gain: 0.55));
    await _player.playFrom(Duration.zero);
    _toneUntil = DateTime.now().add(const Duration(milliseconds: _toneMs + 250));
  }

  bool get _tonePlaying => DateTime.now().isBefore(_toneUntil);

  void _onReading(PitchReading r) {
    if (!mounted || _phase != _Phase.active || _passed) return;
    // Ignore the mic while the reference tone plays (it would hear itself).
    if (_tonePlaying) {
      setState(() => _hz = null);
      return;
    }
    final now = r.at;
    final hz = r.hz;
    final cents = hz == null ? null : foldOctave(centsOff(hz, _target));
    final good = cents != null && cents.abs() <= onPitchCents;
    setState(() {
      _hz = hz;
      _cents = cents;
      final last = _lastGood;
      if (good) {
        if (last != null) {
          final dt = now.difference(last).inMilliseconds;
          if (dt <= _graceMs) _heldMs += math.min(dt, 100);
        }
        _lastGood = now;
      } else if (last != null && now.difference(last).inMilliseconds > _graceMs) {
        _heldMs = 0;
        _lastGood = null;
      }
      if (_heldMs >= _holdMs) _pass();
    });
  }

  void _pass() {
    _passed = true;
    _heldMs = _holdMs.toDouble();
    _passMs.add(DateTime.now().difference(_roundStart).inMilliseconds);
    HapticFeedback.heavyImpact();
    _advance = Timer(const Duration(milliseconds: 1400), _next);
  }

  void _skip() {
    _passMs.add(null);
    _next();
  }

  void _next() {
    _advance?.cancel();
    if (!mounted) return;
    if (_round + 1 >= _targets.length) {
      _finishAll();
      return;
    }
    setState(() => _round++);
    _beginRound();
  }

  void _finishAll() {
    _mic.stop();
    _player.stop();
    final id = widget.exerciseId;
    if (id != null && _passMs.any((m) => m != null)) {
      AppScope.read(context).completeExercise(id).catchError((Object err) {
        if (mounted) showError(context, err);
      });
    }
    HapticFeedback.mediumImpact();
    setState(() => _phase = _Phase.done);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final blocked = _micResult != null && _micResult != MicStartResult.ok;
    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        backgroundColor: c.bg,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        shape: Border(bottom: BorderSide(color: c.separator, width: 0.5)),
        title: Text('Match the note', style: context.text.titleMedium),
        actions: [
          if (_phase == _Phase.active)
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.lg),
              child: Center(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${_round + 1}',
                        style: TextStyle(color: c.text),
                      ),
                      TextSpan(text: ' / ${_targets.length}'),
                    ],
                  ),
                  style: monoStyle(fontSize: 13, color: c.textMuted),
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: blocked
            ? Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: MicBlockedCard(
                    result: _micResult!,
                    onRetry: () {
                      setState(() => _micResult = null);
                      _start();
                    },
                    onSkip: () => Navigator.of(context).maybePop(),
                  ),
                ),
              )
            : switch (_phase) {
                _Phase.intro => _buildIntro(),
                _Phase.active => _buildActive(),
                _Phase.done => _buildDone(),
              },
      ),
    );
  }

  Widget _buildIntro() {
    final c = context.colors;
    final p = AppScope.of(context).effectiveProfile;
    return ListView(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.xl, AppSpacing.lg, AppSpacing.xl),
      children: [
        IconBadge(Icons.music_note_outlined, color: c.accent2, size: 48),
        const SizedBox(height: AppSpacing.lg),
        Text('Hear it. Hold it.', style: context.text.headlineMedium),
        const SizedBox(height: AppSpacing.sm),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: 'You\'ll hear $_rounds notes from your comfort zone ('),
              TextSpan(
                text: '${midiToName(p.comfortLowMidi)} – ${midiToName(p.comfortHighMidi)}',
                style: monoStyle(fontSize: 14, color: c.text),
              ),
              const TextSpan(text: '). Sing each one back and hold it within 50 cents for 2 seconds.'),
            ],
          ),
          style: context.text.bodyMedium?.copyWith(color: c.textMuted, height: 1.5),
        ),
        const SizedBox(height: AppSpacing.xl),
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (i, t) in const [
                (Icons.hearing_rounded, 'Listen to the reference note'),
                (Icons.mic_none_rounded, 'Sing it on "ah" or "oo" — any octave counts'),
                (Icons.timelapse_rounded, 'Keep the needle green until the bar fills'),
              ].indexed) ...[
                if (i > 0) Divider(height: 1, thickness: 1, color: c.border),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
                  child: Row(
                    children: [
                      Text('${i + 1}', style: monoStyle(fontSize: 12, color: c.textFaint)),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: OnboardingHint(icon: t.$1, text: t.$2, color: c.text),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        PrimaryButton(
          label: _starting ? 'Starting mic…' : 'Start',
          icon: Icons.play_arrow_rounded,
          busy: _starting,
          onPressed: _start,
        ),
        const SizedBox(height: AppSpacing.md),
        const OnboardingHint(
          icon: Icons.headphones_outlined,
          text: 'Tip: a quiet room works best. Headphones keep the reference tone out of the mic.',
        ),
      ],
    );
  }

  Widget _buildActive() {
    final c = context.colors;
    final listening = !_tonePlaying;
    final progress = (_heldMs / _holdMs).clamp(0.0, 1.0);
    final barColor = _passed ? c.success : c.accent;
    final status = _passed
        ? 'Nailed it!'
        : !listening
        ? 'Listen…'
        : _hz == null
        ? 'Your turn — sing the note'
        : _cents!.abs() <= onPitchCents
        ? 'Hold it…'
        : _cents! > 0
        ? 'A little lower'
        : 'A little higher';
    final statusColor = _passed
        ? c.success
        : (_hz != null && _cents != null && listening ? centsColor(_cents!, c) : c.textMuted);
    return LayoutBuilder(
      builder: (context, box) {
        final meter = math.min(box.maxWidth - 64, 280.0);
        return ListView(
          padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, AppSpacing.xl),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < _targets.length; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: i == _round ? 20 : 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: i < _passMs.length
                          ? (_passMs[i] == null ? c.textFaint : c.success)
                          : i == _round
                          ? c.accent
                          : c.border,
                      borderRadius: BorderRadius.circular(AppRadius.full),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            AppCard(
              padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, AppSpacing.xl),
              child: Column(
                children: [
                  Text('Target', style: context.text.bodySmall?.copyWith(color: c.textFaint)),
                  const SizedBox(height: 2),
                  Text(
                    midiToName(_target),
                    textAlign: TextAlign.center,
                    style: monoStyle(fontSize: 44, fontWeight: FontWeight.w600, color: c.text, height: 1.1),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: Text(
                      status,
                      key: ValueKey('${_passed}_${listening}_${_hz == null}_${_cents == null ? 0 : (_cents! ~/ 50)}'),
                      textAlign: TextAlign.center,
                      style: context.text.titleSmall?.copyWith(color: statusColor, fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  PitchMeter(hz: _hz, targetMidi: _target, size: meter, listening: listening),
                  const SizedBox(height: AppSpacing.md),
                  Semantics(
                    label: 'Hold progress',
                    value: '${(progress * 100).round()}%',
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 280),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(AppRadius.full),
                        child: SizedBox(
                          height: 6,
                          child: TweenAnimationBuilder<double>(
                            tween: Tween(end: progress),
                            duration: const Duration(milliseconds: 120),
                            builder: (_, v, _) => Stack(
                              fit: StackFit.expand,
                              children: [
                                ColoredBox(color: c.border),
                                FractionallySizedBox(
                                  alignment: Alignment.centerLeft,
                                  widthFactor: v,
                                  child: ColoredBox(color: barColor),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (_passed) ...[Icon(Icons.check_rounded, color: c.success, size: 15), const SizedBox(width: 4)],
                      Text(
                        _passed ? '2.0 s held within ±50¢' : 'Hold ${(_heldMs / 1000).toStringAsFixed(1)} / 2.0 s',
                        style: monoStyle(fontSize: 12, color: _passed ? c.success : c.textFaint),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                Expanded(
                  child: GhostButton(
                    label: 'Hear again',
                    icon: Icons.volume_up_outlined,
                    onPressed: _passed ? null : _playTarget,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: _passed
                      ? PrimaryButton(label: 'Next', icon: Icons.arrow_forward_rounded, onPressed: _next)
                      : GhostButton(label: 'Skip', icon: Icons.skip_next_rounded, color: c.textMuted, onPressed: _skip),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _buildDone() {
    final c = context.colors;
    final passed = _passMs.whereType<int>().toList();
    final avg = passed.isEmpty ? 0 : passed.reduce((a, b) => a + b) / passed.length;
    final score = (_passMs.isEmpty ? 0 : passed.length / _passMs.length * 100).round();
    return ListView(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.xl, AppSpacing.lg, AppSpacing.xl),
      children: [
        AppCard(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            children: [
              ScoreRing(score: score, size: 160, label: 'matched'),
              const SizedBox(height: AppSpacing.lg),
              Text(
                passed.length == _targets.length
                    ? 'Perfect run!'
                    : passed.isEmpty
                    ? 'Tough one — try again'
                    : 'Nice work',
                textAlign: TextAlign.center,
                style: context.text.headlineSmall,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                '${passed.length} of ${_passMs.length} notes held'
                '${passed.isEmpty ? '' : ' · avg ${(avg / 1000).toStringAsFixed(1)} s to lock in'}',
                textAlign: TextAlign.center,
                style: context.text.bodyMedium?.copyWith(color: c.textMuted),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < _passMs.length; i++) ...[
                if (i > 0) Divider(height: 1, thickness: 1, color: c.border),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
                  child: Row(
                    children: [
                      Icon(
                        _passMs[i] == null ? Icons.remove_circle_outline_rounded : Icons.check_circle_rounded,
                        color: _passMs[i] == null ? c.textFaint : c.success,
                        size: 18,
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Text(
                        midiToName(_targets[i]),
                        style: monoStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.text),
                      ),
                      const Spacer(),
                      Text(
                        _passMs[i] == null ? 'skipped' : '${(_passMs[i]! / 1000).toStringAsFixed(1)} s',
                        style: _passMs[i] == null
                            ? context.text.bodySmall?.copyWith(color: c.textFaint)
                            : monoStyle(fontSize: 12.5, color: c.textMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        if (widget.exerciseId != null && passed.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          OnboardingHint(icon: Icons.task_alt_rounded, color: c.success, text: 'Marked done in today\'s plan.'),
        ],
        const SizedBox(height: AppSpacing.xl),
        PrimaryButton(label: 'Done', icon: Icons.check_rounded, onPressed: () => Navigator.of(context).maybePop()),
        const SizedBox(height: AppSpacing.md),
        GhostButton(label: 'Go again', icon: Icons.refresh_rounded, onPressed: _start),
      ],
    );
  }
}
