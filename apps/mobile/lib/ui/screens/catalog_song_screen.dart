import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/core.dart';
import '../../state/app_store.dart';
import '../theme.dart';
import '../widgets/catalog_widgets.dart';
import '../widgets/common.dart';
import '../widgets/version_picker.dart';
import 'sing_studio_screen.dart';

/// Friendly names for the import job's steps.
const _importSteps = [
  ('Getting the song', Icons.download_rounded),
  ('Separating the voice from the music', Icons.graphic_eq_rounded),
];

enum _Phase { starting, importing, ready, failed }

/// An existing song from search: imports it when needed (with progress),
/// then offers the versions to sing (male / female / both) and opens the
/// studio.
///
/// Open it with a search [hit], or with the [songId] of a catalog song that
/// is already in the library.
class CatalogSongScreen extends StatefulWidget {
  const CatalogSongScreen({super.key, this.hit, this.songId}) : assert(hit != null || songId != null);

  final CatalogHit? hit;
  final String? songId;

  @override
  State<CatalogSongScreen> createState() => _CatalogSongScreenState();
}

class _CatalogSongScreenState extends State<CatalogSongScreen> {
  _Phase _phase = _Phase.starting;
  String? _songId;
  JobStep? _step;
  double _progress = 0;
  String? _error;
  SingVersion? _version;

  StreamSubscription<JobView>? _job;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _songId = widget.songId;
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    _job?.cancel();
    _poll?.cancel();
    super.dispose();
  }

  Song? _songIn(AppStore store) {
    final id = _songId;
    if (id != null) return store.songById(id);
    final hit = widget.hit;
    return hit == null ? null : store.catalogSongFor(hit.videoId);
  }

  String? get _videoId => widget.hit?.videoId ?? _songIn(AppScope.read(context))?.catalog?.videoId;

  Future<void> _start({bool forceImport = false}) async {
    if (!mounted) return;
    final store = AppScope.read(context);
    final existing = forceImport ? null : _songIn(store);
    setState(() {
      _error = null;
      _step = null;
      _progress = 0;
      _phase = _Phase.starting;
    });
    if (existing != null && existing.status == SongStatus.ready) {
      _songId = existing.id;
      _showPicker();
      return;
    }
    if (existing != null && existing.status == SongStatus.generating) {
      // Imported before (maybe from another screen): follow the song itself.
      _songId = existing.id;
      setState(() => _phase = _Phase.importing);
      _pollSong();
      return;
    }
    final videoId = _videoId;
    if (videoId == null) {
      _fail('This song can no longer be found. Search for it again.');
      return;
    }
    try {
      final r = await store.importCatalogSong(videoId);
      if (!mounted) return;
      _songId = r.song.id;
      if (r.song.status == SongStatus.ready) {
        _showPicker();
        return;
      }
      setState(() => _phase = _Phase.importing);
      await _job?.cancel();
      _job = store.watchJob(r.jobId).listen(_onJob, onError: (Object e) => _fail(errorText(e)));
    } on ApiException catch (e) {
      _fail(e.code == 'catalog_unavailable' ? 'Song search is not available on this server right now.' : e.userMessage);
    }
  }

  void _onJob(JobView job) {
    if (!mounted) return;
    if (job.step != _step && _step != null) HapticFeedback.selectionClick();
    setState(() {
      _step = job.step;
      _progress = (job.progress / 100).clamp(0, 1).toDouble();
    });
    if (job.status == JobStatus.done) {
      _showPicker();
    } else if (job.status == JobStatus.failed) {
      _fail(job.error ?? "We couldn't get this song ready. Please try again.");
    }
  }

  /// Without the job id (an import started earlier), refreshes the song until
  /// it is ready.
  void _pollSong() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 2), (_) async {
      final id = _songId;
      if (!mounted || id == null) return;
      try {
        final s = await AppScope.read(context).refreshSong(id);
        if (!mounted) return;
        if (s.status == SongStatus.ready) {
          _poll?.cancel();
          _showPicker();
        } else if (s.status == SongStatus.draft) {
          _poll?.cancel();
          _fail("We couldn't get this song ready. Please try again.");
        }
      } on ApiException catch (e) {
        if (!e.isUnreachable) {
          _poll?.cancel();
          _fail(e.userMessage);
        }
      }
    });
  }

  void _showPicker() {
    if (!mounted) return;
    _job?.cancel();
    _poll?.cancel();
    final store = AppScope.read(context);
    final song = _songIn(store);
    if (song == null) {
      _fail('This song can no longer be found. Search for it again.');
      return;
    }
    if (_phase == _Phase.importing) HapticFeedback.mediumImpact();
    setState(() {
      _phase = _Phase.ready;
      _version ??= defaultVersionFor(song, store.profile);
    });
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _phase = _Phase.failed;
      _error = message;
    });
  }

  void _sing(Song song, SingVersion v) {
    pushPage(context, SingStudioScreen(songId: song.id, choice: v.choice, transpose: v.transpose), fullscreen: true);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = AppScope.of(context);
    final song = _songIn(store);
    final hit = widget.hit;
    final title = song?.title ?? hit?.title ?? '';
    final artist = song?.catalog?.artist ?? hit?.artist ?? '';
    final thumb = song?.catalog?.thumbnailUrl ?? hit?.thumbnailUrl ?? '';

    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final w = box.maxWidth;
            return CatalogThumb(url: thumb, width: w, height: w * 9 / 16, radius: AppRadius.lg);
          },
        ),
        const SizedBox(height: AppSpacing.lg),
        Text(title, style: context.text.headlineSmall),
        if (artist.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(artist, style: context.text.bodyLarge?.copyWith(color: c.textMuted)),
        ],
        const SizedBox(height: AppSpacing.xl),
      ],
    );

    final Widget body;
    Widget? action;
    switch (_phase) {
      case _Phase.starting:
        body = const LoadingView(compact: true);
      case _Phase.importing:
        body = _ImportProgress(step: _step, progress: _progress);
      case _Phase.failed:
        body = ErrorView(
          error: ApiException(code: 'import_failed', message: _error ?? ''),
          title: "Couldn't get this song ready",
          compact: true,
          onRetry: () => _start(forceImport: song?.status == SongStatus.draft),
        );
      case _Phase.ready:
        final versions = song == null ? const <SingVersion>[] : singVersionsFor(song);
        final selected = _version ?? (versions.isEmpty ? null : versions.first);
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Choose your version', style: context.text.titleLarge),
            const SizedBox(height: AppSpacing.md),
            if (selected != null)
              VersionPicker(
                versions: versions,
                selected: selected,
                onChanged: (v) {
                  HapticFeedback.selectionClick();
                  setState(() => _version = v);
                },
              ),
            if (song != null && song.lines.isEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              const Notice(child: Text("No synced lyrics for this one yet. You can still sing along to the music.")),
            ],
          ],
        );
        if (song != null && selected != null) {
          action = PrimaryButton(
            label: 'Start singing',
            icon: Icons.mic_rounded,
            onPressed: () => _sing(song, selected),
          );
        }
    }

    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(backgroundColor: c.bg, elevation: 0, scrolledUnderElevation: 0),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.xl),
        children: [header, body],
      ),
      bottomNavigationBar: action == null
          ? null
          : SafeArea(
              minimum: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.lg),
              child: action,
            ),
    );
  }
}

/// The import job's steps with a progress bar.
class _ImportProgress extends StatelessWidget {
  const _ImportProgress({required this.step, required this.progress});

  final JobStep? step;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final current = switch (step) {
      null || JobStep.downloading => 0,
      JobStep.done => _importSteps.length,
      _ => 1,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Getting it ready to sing', style: context.text.titleLarge),
        const SizedBox(height: 4),
        Text(
          'This takes a minute or two the first time. It keeps going if you leave.',
          style: context.text.bodyMedium?.copyWith(color: c.textMuted),
        ),
        const SizedBox(height: AppSpacing.lg),
        ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.full),
          child: LinearProgressIndicator(
            value: step == null ? null : progress.clamp(0.03, 1),
            minHeight: 6,
            color: c.accent,
            backgroundColor: c.bgElevated,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        for (var i = 0; i < _importSteps.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
            child: Row(
              children: [
                SizedBox(
                  width: 22,
                  height: 22,
                  child: i < current
                      ? Icon(Icons.check_circle_rounded, size: 22, color: c.success)
                      : i == current
                      ? Padding(
                          padding: const EdgeInsets.all(3),
                          child: CircularProgressIndicator(strokeWidth: 2, color: c.accent),
                        )
                      : Icon(_importSteps[i].$2, size: 20, color: c.textFaint),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    _importSteps[i].$1,
                    style: context.text.bodyLarge?.copyWith(color: i <= current ? c.text : c.textFaint),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
