import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../audio/mic_pitch.dart';
import '../../audio/take_recorder.dart';
import '../../core/core.dart';
import '../../state/app_store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/meters.dart';
import '../widgets/onboarding_mic.dart';
import '../widgets/range_strip.dart';

enum _Step { consent, range, result }

/// The line the user reads and sings for the consent check. Reading it in the
/// language you sing in gives a better copy of your voice.
enum _Phrase {
  english('English', 'I\'m creating my SongMate voice profile today.'),
  hindi(
    'हिंदी',
    'यह मेरी आवाज़ है। आज SongMate पर मेरी आवाज़ की प्रोफ़ाइल बन रही है।',
    'Yeh meri awaaz hai. Aaj SongMate par meri awaaz ki profile ban rahi hai.',
  );

  const _Phrase(this.label, this.text, [this.reading]);

  final String label;
  final String text;

  /// The same line in English letters.
  final String? reading;
}

/// Readings (~23 ms apart) a note must hold within ±0.5 semitone to count.
const _stableReadings = 6;

/// Seconds allowed for the range slide.
const _rangeSeconds = 20;

/// Minimum spread (semitones) before the user may finish early.
const _minSpread = 5;

/// Voice test: consent phrase, then a low→high slide measured live with YIN.
class VoiceTestScreen extends StatefulWidget {
  const VoiceTestScreen({super.key, this.onboarding = false});

  final bool onboarding;

  @override
  State<VoiceTestScreen> createState() => _VoiceTestScreenState();
}

class _VoiceTestScreenState extends State<VoiceTestScreen> {
  final MicPitchStream _mic = MicPitchStream();
  StreamSubscription<PitchReading>? _sub;
  MicStartResult? _micResult;
  bool _starting = false;

  _Step _step = _Step.consent;

  // Live reading.
  double? _hz;
  double _rms = 0;

  // Consent step.
  bool _consent = false;
  _Phrase _phrase = _Phrase.english;
  bool _phraseListening = false;
  int _voicedReadings = 0;
  bool get _phraseCaptured => _voicedReadings >= 60; // ~1.4 s of voice

  /// The mic signal while [_phraseListening], uploaded after saving
  /// (`PUT /api/profile/voice/consent-audio`). Capped at ~70 s of audio.
  late final _consentRecorder = TakeRecorder(sampleRate: _mic.sampleRate, maxWavBytes: 3 * 1024 * 1024);
  bool _consentRecorderAttached = false;

  void _setPhraseListening(bool on) {
    _phraseListening = on;
    _consentRecorder.capturing = on;
  }

  // Range step.
  bool _capturing = false;
  Timer? _timer;
  int _elapsedMs = 0;
  final List<double> _window = [];
  int? _low;
  int? _high;
  double _devSum = 0; // sum of |cents| deviation inside stable windows
  int _devCount = 0;

  /// Raw pitch track of the slide, sent to `POST /api/voice/analyze`.
  final List<PitchSample> _samples = [];
  final _captureClock = Stopwatch();

  /// The server's analysis of [_samples] (shown on the result step).
  VoiceAnalysis? _analysis;
  bool _analyzing = false;
  bool _saving = false;

  @override
  void dispose() {
    _timer?.cancel();
    _sub?.cancel();
    _consentRecorder.dispose();
    _mic.dispose();
    super.dispose();
  }

  // ---------------- mic ----------------

  Future<bool> _ensureMic() async {
    if (_mic.isRunning) return true;
    setState(() => _starting = true);
    final r = await _mic.start();
    if (!mounted) return false;
    setState(() {
      _starting = false;
      _micResult = r;
    });
    if (r != MicStartResult.ok) return false;
    _sub ??= _mic.readings.listen(_onReading);
    if (!_consentRecorderAttached) {
      _consentRecorder.attach(_mic.pcm);
      _consentRecorderAttached = true;
    }
    return true;
  }

  Future<void> _stopMic() async {
    _timer?.cancel();
    _consentRecorder.capturing = false;
    await _mic.stop();
    if (!mounted) return;
    setState(() {
      _hz = null;
      _rms = 0;
      _setPhraseListening(false);
      _capturing = false;
    });
  }

  void _onReading(PitchReading r) {
    if (!mounted) return;
    setState(() {
      _hz = r.hz;
      _rms = r.rms;
      if (_step == _Step.consent && _phraseListening && r.hz != null) {
        _voicedReadings++;
        if (_voicedReadings == 60) HapticFeedback.lightImpact();
      }
      if (_step == _Step.range && _capturing) {
        _samples.add(PitchSample(tMs: _captureClock.elapsedMilliseconds, hz: r.hz));
        _trackRange(r);
      }
    });
  }

  void _trackRange(PitchReading r) {
    final midi = r.midi;
    if (midi == null || r.clarity < 0.8 || midi < 33 || midi > 96) {
      _window.clear();
      return;
    }
    _window.add(midi);
    if (_window.length > _stableReadings) _window.removeAt(0);
    if (_window.length < _stableReadings) return;
    final lo = _window.reduce(math.min);
    final hi = _window.reduce(math.max);
    if (hi - lo > 1.0) return; // not stable (±0.5 semitone)
    final mean = _window.reduce((a, b) => a + b) / _window.length;
    for (final m in _window) {
      _devSum += (m - mean).abs() * 100;
      _devCount++;
    }
    final note = mean.round();
    final prevLow = _low;
    final prevHigh = _high;
    _low = _low == null ? note : math.min(_low!, note);
    _high = _high == null ? note : math.max(_high!, note);
    if ((prevLow != null && _low! < prevLow) || (prevHigh != null && _high! > prevHigh)) {
      HapticFeedback.selectionClick();
    }
  }

  int get _spread => (_low == null || _high == null) ? 0 : _high! - _low!;

  int get _stability {
    final a = _analysis;
    if (a != null) return a.stability;
    if (_devCount == 0) return 60;
    final avg = _devSum / _devCount;
    return (100 - avg * 2.2).round().clamp(20, 98);
  }

  // ---------------- steps ----------------

  Future<void> _togglePhrase() async {
    if (_phraseListening) {
      await _stopMic();
      return;
    }
    if (!await _ensureMic()) return;
    setState(() => _setPhraseListening(true));
  }

  Future<void> _goRange() async {
    HapticFeedback.mediumImpact();
    setState(() {
      _step = _Step.range;
      _setPhraseListening(false);
    });
    await _startCapture();
  }

  Future<void> _startCapture() async {
    _timer?.cancel();
    setState(() {
      _window.clear();
      _low = null;
      _high = null;
      _devSum = 0;
      _devCount = 0;
      _elapsedMs = 0;
      _capturing = false;
      _samples.clear();
      _analysis = null;
    });
    if (!await _ensureMic()) return;
    _captureClock
      ..reset()
      ..start();
    setState(() => _capturing = true);
    _timer = Timer.periodic(const Duration(milliseconds: 100), (t) {
      if (!mounted) return;
      setState(() => _elapsedMs += 100);
      if (_elapsedMs >= _rangeSeconds * 1000) {
        t.cancel();
        _finishCapture();
      }
    });
  }

  Future<void> _finishCapture() async {
    _timer?.cancel();
    _captureClock.stop();
    final enough = _spread >= _minSpread;
    await _stopMic();
    if (!mounted) return;
    if (!enough) {
      setState(() {});
      _snack('We need a little more range. Slide from your lowest to your highest note.');
      return;
    }
    await _analyze();
  }

  /// `POST /api/voice/analyze`: the server measures the range from the samples.
  Future<void> _analyze() async {
    setState(() => _analyzing = true);
    try {
      final a = await AppScope.read(context).analyzeVoice(List.of(_samples));
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      setState(() {
        _analysis = a;
        _analyzing = false;
        _step = _Step.result;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _analyzing = false);
      if (e.code == 'not_enough_voice' || e.code == 'validation_error') {
        _snack(e.userMessage); // e.g. "sing for longer"
      } else {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text("Couldn't analyse your voice"),
            content: Text(e.userMessage),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  _analyze();
                },
                child: const Text('Try again'),
              ),
            ],
          ),
        );
      }
    }
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  ({int low, int high, int cLow, int cHigh, VoiceType type}) get _result {
    final a = _analysis;
    if (a != null) {
      return (
        low: a.lowestMidi,
        high: a.highestMidi,
        cLow: a.comfortLowMidi,
        cHigh: a.comfortHighMidi,
        type: a.voiceType,
      );
    }
    final low = _low!;
    final high = _high!;
    var cLow = low + 2;
    var cHigh = high - 2;
    if (cHigh <= cLow) {
      final mid = ((low + high) / 2).floor();
      cLow = math.max(low, mid - 1);
      cHigh = math.min(high, cLow + 2);
      if (cHigh <= cLow) cHigh = cLow + 1;
    }
    return (low: low, high: high, cLow: cLow, cHigh: cHigh, type: classifyVoice(low, high));
  }

  /// `PUT /api/profile/voice` with the analysed profile and the consent flag.
  Future<void> _save() async {
    final store = AppScope.read(context);
    final r = _result;
    final base =
        _analysis?.profile ??
        VoiceProfile(
          userId: 'me',
          lowestMidi: r.low,
          highestMidi: r.high,
          comfortLowMidi: r.cLow,
          comfortHighMidi: r.cHigh,
          voiceType: r.type,
          stability: _stability,
          accuracy: 0,
          consentVerified: false,
          updatedAt: isoNow(),
        );
    // Accuracy is learned from takes, so a retake keeps the current value.
    final profile = base.copyWith(
      accuracy: store.profile?.accuracy ?? base.accuracy,
      consentVerified: _consent && _phraseCaptured,
    );
    setState(() => _saving = true);
    try {
      await store.saveVoiceProfile(profile);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _snack(e.userMessage);
      return;
    }
    // The server needs the saved profile first (409 otherwise).
    _uploadConsentRecording(store, consented: profile.consentVerified);
    if (!mounted) return;
    setState(() => _saving = false);
    _finish();
  }

  /// Encodes the consent-phrase recording and uploads it in the background
  /// (`PUT /api/profile/voice/consent-audio`). Best-effort: it never blocks or
  /// fails the voice test; errors are logged. Only sent when consent was given.
  void _uploadConsentRecording(AppStore store, {required bool consented}) {
    _consentRecorder.capturing = false;
    if (!consented || _consentRecorder.isEmpty) {
      _consentRecorder.clear();
      return;
    }
    // encode() takes the buffered PCM synchronously, so disposing the screen afterwards is fine.
    unawaited(() async {
      try {
        final wav = await _consentRecorder.encode();
        if (wav != null) await store.attachConsentRecording(wav, mimeType: TakeRecorder.contentType);
      } catch (e) {
        debugPrint('[voice] consent recording not uploaded: $e');
      }
    }());
  }

  void _finish() {
    _timer?.cancel();
    _mic.stop();
    final nav = Navigator.of(context);
    if (widget.onboarding) {
      AppScope.read(context).completeOnboarding();
      nav.popUntil((r) => r.isFirst);
    } else {
      nav.pop();
    }
  }

  // ---------------- UI ----------------

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final stepIndex = _step.index;
    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        backgroundColor: c.bg,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () {
            if (_step == _Step.range) {
              _stopMic();
              setState(() => _step = _Step.consent);
            } else {
              Navigator.of(context).maybePop();
            }
          },
        ),
        title: Text('Voice test', style: context.text.titleMedium),
        actions: [
          if (_step != _Step.result)
            TextButton(
              onPressed: _finish,
              child: Text('Skip', style: TextStyle(color: c.textMuted)),
            ),
          const SizedBox(width: 8),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(10),
          child: Semantics(
            label: 'Step ${stepIndex + 1} of 3',
            child: Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, 4),
              child: Row(
                children: [
                  for (var i = 0; i < 3; i++) ...[
                    Expanded(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        height: 6,
                        decoration: BoxDecoration(
                          color: i <= stepIndex ? c.accent : c.border,
                          borderRadius: BorderRadius.circular(AppRadius.full),
                        ),
                      ),
                    ),
                    if (i < 2) const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          child: KeyedSubtree(
            key: ValueKey(_step),
            child: switch (_step) {
              _Step.consent => _buildConsent(),
              _Step.range => _buildRange(),
              _Step.result => _buildResult(),
            },
          ),
        ),
      ),
    );
  }

  Widget _blocked() => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: MicBlockedCard(
        result: _micResult!,
        onRetry: () async {
          setState(() => _micResult = null);
          if (_step == _Step.range) {
            await _startCapture();
          } else {
            await _togglePhrase();
          }
        },
        onSkip: _finish,
      ),
    ),
  );

  /// "Step 1 of 2: consent" eyebrow + display heading + muted lead (web step cards).
  Widget _stepHead(String eyebrow, String title, String lead) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(eyebrow, style: context.text.bodySmall?.copyWith(color: c.textMuted)),
        const SizedBox(height: 4),
        Text(title, style: context.text.headlineSmall),
        const SizedBox(height: AppSpacing.sm),
        Text(lead, style: context.text.bodyMedium?.copyWith(color: c.textMuted, height: 1.5)),
      ],
    );
  }

  Widget _buildConsent() {
    if (_micResult != null && _micResult != MicStartResult.ok) return _blocked();
    final c = context.colors;
    return ListView(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.xl, AppSpacing.lg, AppSpacing.xl),
      children: [
        _stepHead(
          'Step 1 of 2: consent',
          'First, say hi to your coach',
          'Read the line below out loud, then sing it on any note. This confirms the voice profile is really yours.',
        ),
        const SizedBox(height: AppSpacing.xl),
        SegmentedControl<_Phrase>(
          segments: [for (final p in _Phrase.values) Segment(p, p.label)],
          selected: _phrase,
          onChanged: (p) => setState(() => _phrase = p),
        ),
        const SizedBox(height: AppSpacing.lg),
        Container(
          padding: const EdgeInsets.only(left: AppSpacing.lg, top: 4, bottom: 4),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: c.borderStrong, width: 2)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Read, then sing', style: context.text.bodySmall?.copyWith(color: c.textFaint)),
              const SizedBox(height: 6),
              Text(
                '“${_phrase.text}”',
                style: displayStyle(fontSize: 21, fontWeight: FontWeight.w500, color: c.text, height: 1.4),
              ),
              if (_phrase.reading case final reading?) ...[
                const SizedBox(height: 6),
                Text(reading, style: context.text.bodySmall?.copyWith(color: c.textMuted)),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        AppCard(
          child: Row(
            children: [
              Semantics(
                button: true,
                label: _phraseListening ? 'Stop listening' : 'Start listening',
                excludeSemantics: true,
                child: Pressable(
                  onTap: _starting ? null : _togglePhrase,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      ListeningPulse(level: _rms, size: 60, active: _phraseListening),
                      Container(
                        width: 60,
                        height: 60,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _phraseListening ? c.tint(c.danger, 12) : c.accent,
                          border: _phraseListening ? Border.all(color: c.danger, width: 1.5) : null,
                        ),
                        child: _starting
                            ? Padding(
                                padding: const EdgeInsets.all(20),
                                child: CircularProgressIndicator(strokeWidth: 2.2, color: c.accentInk),
                              )
                            : Icon(
                                _phraseListening ? Icons.stop_rounded : Icons.mic_none_rounded,
                                color: _phraseListening ? c.danger : c.accentInk,
                                size: 28,
                              ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      child: Text(
                        _phraseCaptured
                            ? 'Got it — your voice is verified'
                            : _phraseListening
                            ? (_hz == null ? 'Listening… read the line' : 'Hearing you · ${hzToName(_hz!)}')
                            : 'Tap the mic and read the line',
                        key: ValueKey('${_phraseCaptured}_${_phraseListening}_${_hz == null}'),
                        style: context.text.bodyMedium?.copyWith(
                          color: _phraseCaptured ? c.success : c.text,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadius.full),
                      child: LinearProgressIndicator(
                        value: (_voicedReadings / 60).clamp(0.0, 1.0),
                        minHeight: 8,
                        backgroundColor: c.border,
                        valueColor: AlwaysStoppedAnimation(c.success),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Pressable(
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() => _consent = !_consent);
          },
          child: Container(
            padding: const EdgeInsets.fromLTRB(4, AppSpacing.sm, AppSpacing.lg, AppSpacing.sm),
            decoration: BoxDecoration(
              color: c.bgElevated,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: c.border),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Checkbox(value: _consent, onChanged: (v) => setState(() => _consent = v ?? false)),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: 'This is my own voice, ',
                            style: TextStyle(color: c.text, fontWeight: FontWeight.w600),
                          ),
                          const TextSpan(
                            text:
                                'and I consent to SongMate storing my voice profile to coach me. '
                                'I can delete it any time.',
                          ),
                        ],
                      ),
                      style: context.text.bodySmall?.copyWith(color: c.textMuted, height: 1.45),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        PrimaryButton(
          label: 'Continue to range test',
          icon: Icons.arrow_forward_rounded,
          onPressed: _consent ? _goRange : null,
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          'Pitch is analysed on your phone. Your recording of the line is saved with your voice profile.',
          textAlign: TextAlign.center,
          style: context.text.bodySmall?.copyWith(color: c.textFaint),
        ),
      ],
    );
  }

  Widget _buildRange() {
    if (_micResult != null && _micResult != MicStartResult.ok) return _blocked();
    final c = context.colors;
    final remaining = math.max(0, _rangeSeconds * 1000 - _elapsedMs);
    final canFinish = _spread >= _minSpread;
    return LayoutBuilder(
      builder: (context, box) {
        final meter = math.min(box.maxWidth - 48, 280.0);
        return ListView(
          padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.xl, AppSpacing.lg, AppSpacing.xl),
          children: [
            _stepHead(
              'Step 2 of 2: range',
              'Slide from your lowest to your highest note',
              'Sing "ah" and glide slowly down as low as feels easy, then all the way up. Hold each end for a moment.',
            ),
            const SizedBox(height: AppSpacing.lg),
            Center(
              child: PitchMeter(hz: _hz, size: meter, listening: _capturing),
            ),
            const SizedBox(height: AppSpacing.lg),
            Container(
              decoration: BoxDecoration(
                border: Border.symmetric(horizontal: BorderSide(color: c.border)),
              ),
              child: IntrinsicHeight(
                child: Row(
                  children: [
                    Expanded(
                      child: _RangeStat(label: 'Lowest stable', midi: _low, color: c.male),
                    ),
                    VerticalDivider(width: 1, thickness: 1, color: c.border),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(left: AppSpacing.lg),
                        child: _RangeStat(label: 'Highest stable', midi: _high, color: c.female),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            RangeStrip(low: _low, high: _high, liveMidi: _hz == null ? null : hzToMidi(_hz!), height: 70),
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                Icon(Icons.timer_outlined, size: 16, color: _capturing ? c.textMuted : c.textFaint),
                const SizedBox(width: 6),
                _capturing
                    ? Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '${(remaining / 1000).ceil()}',
                              style: monoStyle(fontSize: 13, color: c.text),
                            ),
                            const TextSpan(text: ' s left'),
                          ],
                        ),
                        style: context.text.bodySmall?.copyWith(color: c.textMuted),
                      )
                    : Text('Paused', style: context.text.bodySmall?.copyWith(color: c.textFaint)),
                const Spacer(),
                _spread == 0
                    ? Text('Hold a note to start', style: context.text.bodySmall?.copyWith(color: c.textMuted))
                    : Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: '$_spread', style: monoStyle(fontSize: 13)),
                            const TextSpan(text: ' semitones'),
                          ],
                        ),
                        style: context.text.bodySmall?.copyWith(
                          color: canFinish ? c.success : c.textMuted,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.full),
              child: LinearProgressIndicator(
                value: _elapsedMs / (_rangeSeconds * 1000),
                minHeight: 4,
                backgroundColor: c.border,
                valueColor: AlwaysStoppedAnimation(c.accent),
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
            if (_analyzing)
              const PrimaryButton(label: 'Analysing your voice…', busy: true, onPressed: null)
            else if (_capturing)
              PrimaryButton(
                label: canFinish ? 'I\'m done' : 'Keep sliding…',
                icon: canFinish ? Icons.check_rounded : null,
                onPressed: canFinish ? _finishCapture : null,
              )
            else
              PrimaryButton(
                label: _starting ? 'Starting mic…' : 'Start again',
                icon: Icons.refresh_rounded,
                busy: _starting,
                onPressed: _startCapture,
              ),
            const SizedBox(height: AppSpacing.md),
            if (_capturing) GhostButton(label: 'Restart', icon: Icons.refresh_rounded, onPressed: _startCapture),
            const SizedBox(height: AppSpacing.lg),
            const Notice(child: Text('Find a quiet spot. Sing comfortably — never push into strain.')),
          ],
        );
      },
    );
  }

  Widget _buildResult() {
    final c = context.colors;
    final r = _result;
    final label = voiceTypeRanges[r.type]!.label;
    final verified = _consent && _phraseCaptured;
    final part = const {VoiceType.bass, VoiceType.baritone, VoiceType.tenor}.contains(r.type) ? 'male' : 'female';
    return ListView(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.xl, AppSpacing.lg, AppSpacing.xl),
      children: [
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.xl, AppSpacing.xl, AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('You\'re a', style: context.text.bodyMedium?.copyWith(color: c.textMuted)),
                    Text(label, style: displayStyle(fontSize: 40, color: c.text, height: 1.15)),
                    const SizedBox(height: AppSpacing.xs),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '${midiToName(r.low)} – ${midiToName(r.high)}',
                            style: monoStyle(fontSize: 15, color: c.text),
                          ),
                          TextSpan(text: ' · ${r.high - r.low} semitones'),
                        ],
                      ),
                      style: context.text.bodyLarge?.copyWith(color: c.textMuted),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, thickness: 1, color: c.border),
              Padding(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        border: Border.symmetric(horizontal: BorderSide(color: c.border)),
                      ),
                      child: IntrinsicHeight(
                        child: Row(
                          children: [
                            Expanded(
                              child: _ResultStat(
                                label: 'Comfort zone',
                                value: '${midiToName(r.cLow)}–${midiToName(r.cHigh)}',
                              ),
                            ),
                            VerticalDivider(width: 1, thickness: 1, color: c.border),
                            Expanded(
                              child: _ResultStat(label: 'Span', value: '${r.high - r.low} st', padLeft: true),
                            ),
                            VerticalDivider(width: 1, thickness: 1, color: c.border),
                            Expanded(
                              child: _ResultStat(label: 'Stability', value: '$_stability%', padLeft: true),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    RangeStrip(low: r.low, high: r.high, comfortLow: r.cLow, comfortHigh: r.cHigh, height: 72),
                    const SizedBox(height: AppSpacing.md),
                    Wrap(
                      spacing: AppSpacing.lg,
                      runSpacing: 4,
                      children: [
                        _LegendSwatch(color: c.keyComfortB, label: 'Comfortable'),
                        _LegendSwatch(color: c.keyRange, label: 'Reachable'),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    Text(
                      'We\'ll pick song keys inside your comfort zone and suggest the $part part in duets.',
                      style: context.text.bodySmall?.copyWith(color: c.textMuted, height: 1.45),
                    ),
                    if (!verified) ...[
                      const SizedBox(height: AppSpacing.md),
                      OnboardingHint(
                        icon: Icons.info_outline_rounded,
                        color: c.warning,
                        text: 'Consent phrase not recorded — your profile will be saved as unverified.',
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        PrimaryButton(
          label: _saving ? 'Saving…' : 'Save my voice profile',
          icon: Icons.check_rounded,
          busy: _saving,
          onPressed: _saving ? null : _save,
        ),
        const SizedBox(height: AppSpacing.md),
        GhostButton(
          label: 'Retake',
          icon: Icons.refresh_rounded,
          onPressed: () {
            setState(() => _step = _Step.range);
            _startCapture();
          },
        ),
      ],
    );
  }
}

class _RangeStat extends StatelessWidget {
  const _RangeStat({required this.label, required this.midi, required this.color});

  final String label;
  final int? midi;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(label, style: context.text.bodySmall?.copyWith(color: c.textMuted)),
              ),
            ],
          ),
          const SizedBox(height: 2),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: Text(
              midi == null ? '–' : midiToName(midi!),
              key: ValueKey(midi),
              style: monoStyle(fontSize: 24, fontWeight: FontWeight.w600, color: c.text),
            ),
          ),
        ],
      ),
    );
  }
}

class _ResultStat extends StatelessWidget {
  const _ResultStat({required this.label, required this.value, this.padLeft = false});

  final String label;
  final String value;
  final bool padLeft;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: EdgeInsets.fromLTRB(padLeft ? AppSpacing.md : 0, AppSpacing.md, AppSpacing.sm, AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.text.bodySmall?.copyWith(color: c.textMuted),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: monoStyle(fontSize: 17, fontWeight: FontWeight.w600, color: c.text),
            ),
          ),
        ],
      ),
    );
  }
}

class _LegendSwatch extends StatelessWidget {
  const _LegendSwatch({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
            border: Border.all(color: c.border),
          ),
        ),
        const SizedBox(width: 6),
        Text(label, style: context.text.bodySmall?.copyWith(color: c.textMuted)),
      ],
    );
  }
}
