import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../state/app_store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'lyrics_editor_screen.dart';
import 'song_detail_screen.dart';

const _steps = [
  ('Composing music', 'Instrumental in your key', Icons.music_note_outlined),
  ('Recording AI voices', 'Male + female guide vocals', Icons.mic_none_rounded),
  ('Splitting parts', 'One vocal track per part', Icons.content_cut_rounded),
];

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
    final step = switch (job.step) {
      JobStep.downloading || JobStep.composing => 0,
      JobStep.recordingVoices => 1,
      JobStep.splittingParts || JobStep.convertingVoice => 2,
      JobStep.done => _steps.length,
    };
    if (step != _step && step < _steps.length) HapticFeedback.selectionClick();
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
    AppScope.read(context).setTab(2);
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
    return PopScope(
      canPop: failed,
      child: Scaffold(
        backgroundColor: c.bg,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight),
                child: IntrinsicHeight(
                  child: AnimatedBuilder(
                    animation: _progress,
                    builder: (context, _) {
                      final v = _progress.value;
                      final step = _done ? _steps.length : _step;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Spacer(flex: 2),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: song != null
                                ? SongCover(song: song, size: 96)
                                : Container(
                                    width: 96,
                                    height: 96,
                                    decoration: BoxDecoration(
                                      color: c.card,
                                      borderRadius: BorderRadius.circular(AppRadius.lg),
                                      border: Border.all(color: c.border),
                                    ),
                                    child: Icon(Icons.music_note_outlined, color: c.textFaint, size: 32),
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
                            Text('${song.key} · ${song.bpm} bpm', style: monoStyle(fontSize: 12.5, color: c.textMuted)),
                          ],
                          const SizedBox(height: AppSpacing.xl),
                          if (!failed) ...[
                            // Progress bar.
                            ClipRRect(
                              borderRadius: BorderRadius.circular(AppRadius.full),
                              child: LinearProgressIndicator(
                                value: v < 0.03 ? 0.03 : v,
                                minHeight: 4,
                                color: c.accent,
                                backgroundColor: c.border,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Text('${(v * 100).round()}%', style: monoStyle(fontSize: 12, color: c.textFaint)),
                            const SizedBox(height: AppSpacing.lg),
                          ],
                          for (var i = 0; i < _steps.length; i++)
                            _StepRow(index: i, current: step, last: i == _steps.length - 1),
                          const Spacer(flex: 3),
                          const SizedBox(height: AppSpacing.xl),
                          if (failed) ...[
                            Notice(tone: NoticeTone.error, child: Text(_error!)),
                            const SizedBox(height: AppSpacing.lg),
                            PrimaryButton(label: 'Try again', icon: Icons.refresh_rounded, onPressed: _start),
                            const SizedBox(height: AppSpacing.sm),
                            GhostButton(
                              label: 'Back to lyrics',
                              onPressed: () => replacePage(context, LyricsEditorScreen(songId: widget.songId)),
                            ),
                          ] else
                            Text(
                              'This usually takes under a minute.',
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

/// One generation step: check / spinner / step icon, title and note,
/// separated by hairlines (web GeneratingScreen).
class _StepRow extends StatelessWidget {
  const _StepRow({required this.index, required this.current, required this.last});

  final int index;
  final int current;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (title, subtitle, icon) = _steps[index];
    final done = index < current;
    final active = index == current;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 13),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: c.border),
          bottom: last ? BorderSide(color: c.border) : BorderSide.none,
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 20,
            height: 20,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: done
                  ? Icon(Icons.check_rounded, key: const ValueKey('done'), color: c.success, size: 18)
                  : active
                  ? Padding(
                      key: const ValueKey('active'),
                      padding: const EdgeInsets.all(2),
                      child: CircularProgressIndicator(strokeWidth: 2, color: c.accent),
                    )
                  : Icon(icon, key: const ValueKey('todo'), color: c.textFaint, size: 18),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: context.text.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: done || active ? c.text : c.textFaint,
                  ),
                ),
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
