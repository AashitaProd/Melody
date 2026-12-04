import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../audio/wav_player.dart';
import '../../core/core.dart';
import '../../state/app_store.dart';
import '../tabs.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/meters.dart';
import '../widgets/screens/screen_widgets.dart';
import 'sing_studio_screen.dart';

/// Results for one take: overall score, breakdown, per-line verdicts,
/// tricky spots to practise and coaching tips.
class TakeReviewScreen extends StatefulWidget {
  const TakeReviewScreen({super.key, required this.takeId});
  final String takeId;

  @override
  State<TakeReviewScreen> createState() => _TakeReviewScreenState();
}

class _TakeReviewScreenState extends State<TakeReviewScreen> {
  ApiException? _error;

  /// Loading the take's song when it isn't in the library list.
  bool _songLoading = false;
  ApiException? _songError;

  String get takeId => widget.takeId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _fetch());
  }

  /// `GET /api/takes/:id` when the take isn't in the local list yet, then
  /// `GET /api/songs/:id` when its song isn't either.
  Future<void> _fetch() async {
    if (!mounted) return;
    final store = AppScope.read(context);
    var take = store.takeById(takeId);
    if (take == null) {
      setState(() => _error = null);
      try {
        take = await store.fetchTake(takeId);
      } on ApiException catch (e) {
        if (mounted) setState(() => _error = e);
      }
      if (!mounted) return;
    }
    if (take != null) await _fetchSong(take.songId);
  }

  Future<void> _fetchSong(String songId) async {
    final store = AppScope.read(context);
    if (store.songById(songId) != null) return;
    setState(() {
      _songLoading = true;
      _songError = null;
    });
    try {
      await store.refreshSong(songId);
    } on ApiException catch (e) {
      if (mounted) setState(() => _songError = e);
    }
    if (mounted) setState(() => _songLoading = false);
  }

  /// Back to the Library (the take or its song is gone).
  void _toLibrary() {
    AppScope.read(context).setTab(AppTab.library);
    Navigator.of(context).popUntil((r) => r.isFirst);
  }

  Widget _plain(Widget body) => Scaffold(
    backgroundColor: context.colors.bg,
    appBar: AppBar(backgroundColor: context.colors.bg, scrolledUnderElevation: 0),
    body: body,
  );

  Widget _notFound() => _plain(
    Center(
      child: SingleChildScrollView(
        child: EmptyState(
          icon: Icons.mic_none_rounded,
          title: 'Take not found',
          message: 'This take may have been deleted along with its song.',
          action: PrimaryButton(label: 'Go to library', expand: false, height: 44, onPressed: _toLibrary),
        ),
      ),
    ),
  );

  static const _verdictLabel = {
    Verdict.great: 'Great',
    Verdict.good: 'Good',
    Verdict.sharp: 'Sharp',
    Verdict.flat: 'Flat',
    Verdict.late: 'Late',
    Verdict.missed: 'Missed',
  };

  String _headline(int s) => s >= 85
      ? 'Stage ready!'
      : s >= 70
      ? 'Nice take!'
      : s >= 50
      ? 'Getting there'
      : 'Warm-up done';

  String _sub(int s) => s >= 85
      ? 'That was a confident, in-tune performance.'
      : s >= 70
      ? 'Solid singing. A couple of lines to polish.'
      : s >= 50
      ? 'Good start. Practise the tricky spots below.'
      : 'Every take teaches your coach more about your voice.';

  String _centsInfo(LineScore l) {
    if (l.verdict == Verdict.missed) return 'not heard';
    final c = l.avgCentsOff;
    if (c.abs() <= 15) return 'right on pitch';
    return c > 0 ? '$c¢ sharp on average' : '${-c}¢ flat on average';
  }

  (String, String) _unscored(TakeScore? score) => (
    'No score for this take',
    score != null ? 'No lines were scored.' : 'This take was not scored. Try singing it again.',
  );

  void _practise(BuildContext context, Take take, String lineId) {
    HapticFeedback.selectionClick();
    pushPage(
      context,
      SingStudioScreen(songId: take.songId, choice: take.choice, loopLineId: lineId, tempo: 0.85),
      fullscreen: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final take = store.takeById(takeId);
    final song = take == null ? null : store.songById(take.songId);
    if (take == null) {
      if (_error?.isNotFound ?? false) return _notFound();
      if (_error != null) {
        return _plain(ErrorView(error: _error!, title: "Couldn't load this take", onRetry: _fetch));
      }
      return _plain(const LoadingView(label: 'Loading your take…'));
    }
    if (song == null) {
      if (_songError?.isNotFound ?? false) return _notFound();
      if (_songError != null) {
        return _plain(
          ErrorView(
            error: _songError!,
            title: "Couldn't load the song for this take",
            onRetry: () => _fetchSong(take.songId),
          ),
        );
      }
      return _plain(LoadingView(label: _songLoading ? 'Loading the song…' : 'Loading your take…'));
    }
    final score = take.score;
    final linesById = {for (final l in song.lines) l.id: l};
    LyricLine? lineById(String id) => linesById[id];

    // A line without notes can't be sung right or wrong, so it isn't shown as missed.
    final lines = [
      for (final ls in score?.lines ?? const <LineScore>[])
        if (lineById(ls.lineId)?.notes.isNotEmpty ?? true) ls,
    ];
    final scored = score != null && lines.isNotEmpty;
    final lineScores = {for (final l in lines) l.lineId: l};
    final c = context.colors;
    final choiceCol = choiceColor(take.choice, c);
    final tricky = [
      for (final id in score?.trickySpots ?? const <String>[])
        if (lineById(id)?.notes.isNotEmpty ?? false) id,
    ];
    final (title, sub) = scored ? (_headline(score.overall), _sub(score.overall)) : _unscored(score);

    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Container(
              height: 52,
              padding: const EdgeInsets.fromLTRB(8, 0, 16, 0),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: c.separator, width: 0.5)),
              ),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(Icons.close_rounded, color: c.textMuted),
                    tooltip: 'Close',
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          song.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.titleMedium?.copyWith(height: 1.2),
                        ),
                        Text(
                          songSubtitle(song),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.bodySmall?.copyWith(color: c.textMuted, height: 1.2),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(shortDate(take.createdAt), style: context.text.bodySmall?.copyWith(color: c.textFaint)),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                children: [
                  // Score hero.
                  AppCard(
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (scored) ...[
                          Center(child: ScoreRing(score: score.overall, size: 180)),
                          const SizedBox(height: 20),
                        ],
                        Text(title, textAlign: TextAlign.center, style: context.text.headlineMedium),
                        const SizedBox(height: 6),
                        Text(
                          sub,
                          textAlign: TextAlign.center,
                          style: context.text.bodyMedium?.copyWith(color: c.textMuted),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(color: choiceCol, shape: BoxShape.circle),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '${choiceLabel[take.choice]} · ',
                              style: context.text.bodySmall?.copyWith(color: c.textMuted),
                            ),
                            Text(formatMs(take.durationMs), style: monoStyle(fontSize: 12, color: c.textMuted)),
                          ],
                        ),
                        if (scored) ...[
                          const SizedBox(height: 20),
                          Divider(color: c.border, height: 1),
                          const SizedBox(height: 18),
                          StatBar(label: 'Pitch', value: score.pitch),
                          const SizedBox(height: 14),
                          StatBar(label: 'Timing', value: score.timing),
                          const SizedBox(height: 14),
                          StatBar(label: 'Stability', value: score.stability),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  _RecordingCard(
                    // A new source (local file → uploaded URL) rebuilds the player.
                    key: ValueKey(store.recordingFor(take.id) ?? take.audioUrl),
                    local: store.recordingFor(take.id),
                    remoteUrl: take.audioUrl == null ? null : store.api.resolveMediaUrl(take.audioUrl!),
                    uploadFailed: store.uploadStateFor(take.id) == TakeUploadState.failed,
                  ),
                  if (tricky.isNotEmpty) ...[
                    const SizedBox(height: 28),
                    const SectionHeader('Tricky spots', subtitle: 'Loop the line slowly until it clicks'),
                    AppCard(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Column(
                        children: [
                          for (var i = 0; i < tricky.length; i++) ...[
                            if (i > 0) Divider(color: c.border, height: 1),
                            _TrickyCard(
                              line: lineById(tricky[i])!,
                              showPart: song.isDuet,
                              score: lineScores[tricky[i]],
                              info: lineScores[tricky[i]] == null ? '' : _centsInfo(lineScores[tricky[i]]!),
                              onPractise: () => _practise(context, take, tricky[i]),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  if (scored && score.tips.isNotEmpty) ...[
                    const SizedBox(height: 28),
                    const SectionHeader('Coach tips'),
                    AppCard(
                      child: Column(
                        children: [
                          for (var i = 0; i < score.tips.length; i++) ...[
                            if (i > 0) const SizedBox(height: 10),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(top: 8, right: 10),
                                  child: Container(
                                    width: 4,
                                    height: 4,
                                    decoration: BoxDecoration(color: c.textFaint, shape: BoxShape.circle),
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    score.tips[i],
                                    style: context.text.bodyMedium?.copyWith(color: c.textMuted),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  if (scored) ...[
                    const SizedBox(height: 28),
                    const SectionHeader('Line by line'),
                    AppCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          for (var i = 0; i < lines.length; i++) ...[
                            if (i > 0) Divider(color: c.border, height: 1, indent: 16, endIndent: 16),
                            _LineRow(
                              line: lineById(lines[i].lineId),
                              score: lines[i],
                              verdict: _verdictLabel[lines[i].verdict]!,
                              info: _centsInfo(lines[i]),
                              onTap: () => _practise(context, take, lines[i].lineId),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Container(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.paddingOf(context).bottom),
              decoration: BoxDecoration(
                color: c.bg,
                border: Border(top: BorderSide(color: c.separator, width: 0.5)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: GhostButton(label: 'Done', onPressed: () => Navigator.pop(context)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: PrimaryButton(
                      label: 'Sing again',
                      icon: Icons.mic_none_rounded,
                      onPressed: () => replacePage(context, SingStudioScreen(songId: song.id, choice: take.choice)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Play my take": the recording kept on this device (plays at once, even
/// when its upload failed), else the uploaded `audioUrl`.
class _RecordingCard extends StatefulWidget {
  const _RecordingCard({super.key, required this.local, required this.remoteUrl, required this.uploadFailed});

  final LocalRecording? local;
  final String? remoteUrl;
  final bool uploadFailed;

  @override
  State<_RecordingCard> createState() => _RecordingCardState();
}

class _RecordingCardState extends State<_RecordingCard> {
  AudioPlayer? _player;
  final List<StreamSubscription<Object?>> _subs = [];
  PlayerState _state = PlayerState.stopped;
  Duration _pos = Duration.zero;
  Duration? _dur;
  bool _loading = false;
  bool _broken = false;

  bool get _hasAudio => widget.local != null || widget.remoteUrl != null;

  Source? get _source {
    final l = widget.local;
    if (l?.path != null) return DeviceFileSource(l!.path!, mimeType: l.mimeType);
    if (l?.bytes != null) return BytesSource(l!.bytes!, mimeType: l.mimeType);
    final url = widget.remoteUrl;
    return url == null ? null : UrlSource(url);
  }

  Future<AudioPlayer?> _ensurePlayer() async {
    final existing = _player;
    if (existing != null) return existing;
    final source = _source;
    if (source == null) return null;
    setState(() => _loading = true);
    await WavPlayer.configureSession();
    final p = AudioPlayer();
    _subs
      ..add(p.onPlayerStateChanged.listen((s) => mounted ? setState(() => _state = s) : null))
      ..add(p.onPositionChanged.listen((d) => mounted ? setState(() => _pos = d) : null))
      ..add(p.onDurationChanged.listen((d) => mounted ? setState(() => _dur = d) : null))
      ..add(p.onPlayerComplete.listen((_) => mounted ? setState(() => _pos = Duration.zero) : null));
    try {
      await p.setReleaseMode(ReleaseMode.stop);
      await p.setSource(source);
      _dur ??= await p.getDuration();
    } catch (e) {
      debugPrint('take playback failed: $e');
      for (final s in _subs) {
        unawaited(s.cancel());
      }
      _subs.clear();
      unawaited(p.dispose());
      if (mounted) {
        setState(() {
          _loading = false;
          _broken = true;
        });
      }
      return null;
    }
    if (!mounted) {
      unawaited(p.dispose());
      return null;
    }
    setState(() => _loading = false);
    // Paused with every other sound while the mic listens (dictation).
    WavPlayer.track(p);
    return _player = p;
  }

  Future<void> _toggle() async {
    HapticFeedback.selectionClick();
    final p = await _ensurePlayer();
    if (p == null) return;
    try {
      if (_state == PlayerState.playing) {
        await p.pause();
      } else {
        await p.resume();
      }
    } catch (e) {
      debugPrint('take playback failed: $e');
    }
  }

  Future<void> _seek(double ms) async {
    final p = _player;
    if (p == null) return;
    setState(() => _pos = Duration(milliseconds: ms.round()));
    try {
      await p.seek(_pos);
    } catch (_) {}
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    final player = _player;
    if (player != null) WavPlayer.untrack(player);
    player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final muted = context.text.bodySmall?.copyWith(color: c.textMuted);
    if (!_hasAudio) {
      return AppCard(
        child: Row(
          children: [
            Icon(Icons.mic_off_outlined, size: 18, color: c.textFaint),
            const SizedBox(width: 10),
            Expanded(
              child: Text('No recording was saved for this take. Sing again to hear yourself back.', style: muted),
            ),
          ],
        ),
      );
    }
    final total = _dur?.inMilliseconds ?? 0;
    final pos = total > 0 ? _pos.inMilliseconds.clamp(0, total).toDouble() : 0.0;
    final playing = _state == PlayerState.playing;
    final enabled = !_loading && !_broken;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Tooltip(
                message: playing ? 'Pause' : 'Play my take',
                child: Semantics(
                  button: true,
                  enabled: enabled,
                  label: playing ? 'Pause' : 'Play my take',
                  excludeSemantics: true,
                  child: Pressable(
                    onTap: enabled ? _toggle : null,
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 150),
                      opacity: enabled || _loading ? 1 : 0.4,
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle),
                        child: _loading
                            ? Padding(
                                padding: const EdgeInsets.all(11),
                                child: CircularProgressIndicator(strokeWidth: 2, color: c.accentInk),
                              )
                            : Icon(
                                playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                color: c.accentInk,
                                size: 22,
                              ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Play my take', style: context.text.titleSmall),
                    if (total > 0)
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 3,
                          overlayShape: SliderComponentShape.noOverlay,
                          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                        ),
                        child: Slider(value: pos, max: total.toDouble(), onChanged: _player == null ? null : _seek),
                      ),
                  ],
                ),
              ),
              if (total > 0) ...[
                const SizedBox(width: 8),
                Text('${formatMs(pos)} / ${formatMs(total)}', style: monoStyle(fontSize: 11.5, color: c.textMuted)),
              ],
            ],
          ),
          if (_broken) ...[
            const SizedBox(height: 10),
            Text("This recording can't be played right now.", style: muted),
          ] else if (widget.uploadFailed) ...[
            const SizedBox(height: 10),
            Text("We couldn't save this recording to your account, so it only plays on this device.", style: muted),
          ],
        ],
      ),
    );
  }
}

/// One tricky line inside the "Tricky spots" card (web: a divided list).
class _TrickyCard extends StatelessWidget {
  const _TrickyCard({
    required this.line,
    required this.score,
    required this.info,
    required this.onPractise,
    this.showPart = true,
  });

  final LyricLine line;

  /// The line's part tag (duets only).
  final bool showPart;
  final LineScore? score;
  final String info;
  final VoidCallback onPractise;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = score;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (showPart) ...[PartTag(line.part, compact: true), const SizedBox(width: 8)],
              Text(sectionLabel[line.section]!, style: context.text.bodySmall?.copyWith(color: c.textMuted)),
              const Spacer(),
              if (s != null)
                Text(
                  '${s.accuracy}%',
                  style: monoStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.score(s.accuracy)),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text('“${line.text}”', style: context.text.titleMedium),
          if (info.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(info, style: context.text.bodySmall?.copyWith(color: c.textMuted)),
          ],
          const SizedBox(height: 4),
          TextButton.icon(
            onPressed: onPractise,
            style: TextButton.styleFrom(
              foregroundColor: c.accent,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(0, 36),
              visualDensity: VisualDensity.compact,
            ).copyWith(alignment: Alignment.centerLeft),
            icon: const Icon(Icons.repeat_rounded, size: 16),
            label: const Text('Practice this line'),
          ),
        ],
      ),
    );
  }
}

class _LineRow extends StatelessWidget {
  const _LineRow({
    required this.line,
    required this.score,
    required this.verdict,
    required this.info,
    required this.onTap,
  });

  final LyricLine? line;
  final LineScore score;
  final String verdict;
  final String info;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = c.verdict(score.verdict);
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              Container(
                width: 2,
                height: 32,
                decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(AppRadius.full)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      line?.text ?? 'Line',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodyMedium?.copyWith(fontSize: 15),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$info · timing ${score.timing}%',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodySmall?.copyWith(color: c.textMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                verdict,
                style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w500),
              ),
              SizedBox(
                width: 40,
                child: Text(
                  '${score.accuracy}%',
                  textAlign: TextAlign.right,
                  style: monoStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.score(score.accuracy)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
