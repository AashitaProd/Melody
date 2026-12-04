import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/core.dart';
import '../../state/app_store.dart';
import '../tabs.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'lyrics_editor_screen.dart';
import 'song_detail_screen.dart';

/// One visible generation step: the job step it tracks, a friendly title,
/// a short note and an icon.
typedef GenStep = (JobStep, String, String, IconData);

/// The steps shown for [song]: a found song is downloaded and split; a new
/// song is composed, voiced and split; own-voice songs end with the voice
/// conversion.
List<GenStep> generationSteps(Song? song) {
  final catalog = song?.source == SongSource.catalog;
  return [
    if (catalog)
      (JobStep.downloading, 'Downloading the song', 'Fetching the original track', Icons.download_rounded)
    else ...[
      (JobStep.composing, 'Composing music', 'Instrumental in your key', Icons.music_note_outlined),
      (JobStep.recordingVoices, 'Recording AI voices', 'Male + female guide vocals', Icons.mic_none_rounded),
    ],
    (
      JobStep.splittingParts,
      'Splitting parts',
      catalog ? 'Vocals and music on their own tracks' : 'One vocal track per part',
      Icons.content_cut_rounded,
    ),
    if (song?.ownVoice ?? false)
      (
        JobStep.convertingVoice,
        'Singing it in your voice',
        'Using your voice recording',
        Icons.record_voice_over_outlined,
      ),
  ];
}

/// Index of the active row in [steps] for [step]: every listed step that
/// comes earlier in the job's order is done. `done` is past the last row.
int generationStepIndex(List<GenStep> steps, JobStep step) =>
    step == JobStep.done ? steps.length : steps.where((s) => s.$1.index < step.index).length;

/// Generation screen: starts `POST /api/songs/:id/generate`, polls the job
/// about once a second and opens the finished song.
class GeneratingScreen extends StatefulWidget {
  const GeneratingScreen({super.key, required this.songId});
  final String songId;

  @override
  State<GeneratingScreen> createState() => _GeneratingScreenState();
}

class _GeneratingScreenState extends State<GeneratingScreen> with SingleTickerProviderStateMixin {
  /// Smoothly follows the server's 0..100 progress.
  late final AnimationController _progress = AnimationController(vsync: this, value: 0);

  int _step = 0;
  bool _done = false;

  /// Failure of the start call, the poll, or the job itself.
  String? _error;
  StreamSubscription<JobView>? _job;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    if (!mounted) return;
    final store = AppScope.read(context);
    setState(() {
      _error = null;
      _step = 0;
    });
    _progress.value = 0;
    try {
      // Returns the running job when one already exists for this song.
      final start = await store.startGeneration(widget.songId);
      if (!mounted) return;
      await _job?.cancel();
      _job = store.watchJob(start.jobId).listen(_onJob, onError: (Object e) => _fail(errorText(e)));
    } on ApiException catch (e) {
      _fail(e.userMessage);
    }
  }

  void _onJob(JobView job) {
    if (!mounted) return;
    final steps = generationSteps(AppScope.read(context).songById(widget.songId));
    final step = generationStepIndex(steps, job.step);
    if (step != _step && step < steps.length) HapticFeedback.selectionClick();
    setState(() => _step = step);
    _progress.animateTo(
      (job.progress / 100).clamp(0, 1).toDouble(),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOut,
    );
    if (job.status == JobStatus.done) {
      _finish();
    } else if (job.status == JobStatus.failed) {
      _fail(job.error ?? 'Generation failed. Please try again.');
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    HapticFeedback.heavyImpact();
    setState(() => _error = message);
  }

  Future<void> _finish() async {
    if (_done || !mounted) return;
    _done = true;
    setState(() {});
    _progress.animateTo(1, duration: const Duration(milliseconds: 300));
    HapticFeedback.heavyImpact();
    await Future<void>.delayed(const Duration(milliseconds: 700));
    if (!mounted) return;
    // The song page's back button says "Library": land there, not on Create.
    AppScope.read(context).setTab(AppTab.library);
    replacePage(context, SongDetailScreen(songId: widget.songId));
  }

  @override
  void dispose() {
    _job?.cancel();
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final song = AppScope.of(context).songById(widget.songId);
    final failed = _error != null;
    final steps = generationSteps(song);
    return PopScope(
      canPop: failed,
      child: Scaffold(
        backgroundColor: c.bg,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight),
                child: IntrinsicHeight(
                  child: AnimatedBuilder(
                    animation: _progress,
                    builder: (context, _) {
                      final v = _progress.value;
                      final step = _done ? steps.length : _step;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Spacer(flex: 2),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: song != null
                                ? SongCover(song: song, size: 112)
                                : Container(
                                    width: 112,
                                    height: 112,
                                    decoration: BoxDecoration(
                                      color: c.fill,
                                      borderRadius: BorderRadius.circular(UiRadius.control),
                                    ),
                                    child: Icon(Icons.music_note_outlined, color: c.textFaint, size: 36),
                                  ),
                          ),
                          const SizedBox(height: AppSpacing.xl),
                          Row(
                            children: [
                              if (!failed && !_done) ...[
                                Icon(Icons.graphic_eq_rounded, size: 14, color: c.textMuted),
                                const SizedBox(width: 6),
                              ],
                              Text(
                                failed
                                    ? "We couldn't finish your song"
                                    : _done
                                    ? 'Your song is ready'
                                    : 'Making your song',
                                style: context.text.bodySmall?.copyWith(color: failed ? c.danger : c.textMuted),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            song?.title ?? 'Your song',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.headlineMedium,
                          ),
                          if (song != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              song.source == SongSource.catalog ? songSubtitle(song) : '${song.key} · ${song.bpm} bpm',
                              style: context.text.bodyMedium?.copyWith(color: c.textMuted),
                            ),
                          ],
                          const SizedBox(height: AppSpacing.xl),
                          if (!failed) ...[
                            // Progress bar.
                            ClipRRect(
                              borderRadius: BorderRadius.circular(AppRadius.full),
                              child: LinearProgressIndicator(
                                value: v < 0.03 ? 0.03 : v,
                                minHeight: 6,
                                color: c.accent,
                                backgroundColor: c.fill,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Text('${(v * 100).round()}%', style: monoStyle(fontSize: 12, color: c.textFaint)),
                            const SizedBox(height: AppSpacing.lg),
                          ],
                          for (var i = 0; i < steps.length; i++) _StepRow(step: steps[i], index: i, current: step),
                          const Spacer(flex: 3),
                          const SizedBox(height: AppSpacing.xl),
                          if (failed) ...[
                            Notice(tone: NoticeTone.error, child: Text(_error!)),
                            const SizedBox(height: AppSpacing.lg),
                            PrimaryButton(label: 'Try again', icon: Icons.refresh_rounded, onPressed: _start),
                            const SizedBox(height: AppSpacing.sm),
                            if (song?.source == SongSource.catalog)
                              GhostButton(label: 'Go back', onPressed: () => Navigator.of(context).maybePop())
                            else
                              GhostButton(
                                label: 'Back to lyrics',
                                onPressed: () => replacePage(context, LyricsEditorScreen(songId: widget.songId)),
                              ),
                          ] else
                            Text(
                              song?.source == SongSource.catalog
                                  ? 'This usually takes about a minute.'
                                  : 'This usually takes 2 to 5 minutes, longer when many songs are being made. '
                                        'You can leave this screen: your song keeps going.',
                              textAlign: TextAlign.center,
                              style: context.text.bodySmall?.copyWith(color: c.textFaint),
                            ),
                          const SizedBox(height: AppSpacing.lg),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One generation step: check / spinner / step icon, title and note.
class _StepRow extends StatelessWidget {
  const _StepRow({required this.step, required this.index, required this.current});

  final GenStep step;
  final int index;
  final int current;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (_, title, subtitle, icon) = step;
    final done = index < current;
    final active = index == current;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: done ? c.tint(c.success, 14) : c.fill, shape: BoxShape.circle),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: done
                  ? Icon(Icons.check_rounded, key: const ValueKey('done'), color: c.success, size: 20)
                  : active
                  ? SizedBox(
                      key: const ValueKey('active'),
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2.2, color: c.accent),
                    )
                  : Icon(icon, key: const ValueKey('todo'), color: c.textFaint, size: 18),
            ),
          ),
          const SizedBox(width: AppSpacing.md + 2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.text.titleSmall?.copyWith(color: done || active ? c.text : c.textFaint)),
                const SizedBox(height: 1),
                Text(subtitle, style: context.text.bodySmall?.copyWith(color: c.textMuted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
