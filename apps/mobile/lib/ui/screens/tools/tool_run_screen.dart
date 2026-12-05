import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../../api/api_client.dart';
import '../../../state/app_store.dart';
import '../../../state/tools_controller.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../../widgets/create_song_tiles.dart';
import '../../widgets/tools/tool_sound.dart';
import '../notes/notes_screen.dart';
import '../song_detail_screen.dart';
import 'tool_info.dart';
import 'tool_screen.dart';

/// A tool's result: progress while it works, then the files it made to play,
/// share and use again (web `ToolRunScreen`).
class ToolRunScreen extends StatefulWidget {
  const ToolRunScreen({super.key, required this.runId});

  final String runId;

  @override
  State<ToolRunScreen> createState() => _ToolRunScreenState();
}

class _ToolRunScreenState extends State<ToolRunScreen> {
  ToolRun? _run;

  /// Loading failed and there is nothing to show.
  ApiException? _error;

  /// Following the run failed while it is shown.
  ApiException? _stuck;
  StreamSubscription<ToolRun>? _sub;

  late final AppStore _store = AppScope.read(context);
  late final ToolsController _tools = ToolsController.of(_store);

  @override
  void initState() {
    super.initState();
    _run = _tools.runById(widget.runId);
    _watch();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  /// Follows the run until it is finished (one fetch when it already is).
  void _watch() {
    _sub?.cancel();
    _sub = _store.api
        .watchToolRun(widget.runId)
        .listen(
          (run) {
            if (!mounted) return;
            final ended = run.status.finished && !(_run?.status.finished ?? false);
            setState(() {
              _run = run;
              _error = null;
              _stuck = null;
            });
            _tools.upsert(run);
            // A saved song is new in your songs.
            if (ended && run.songId != null) unawaited(_store.loadSongs(silent: true));
          },
          onError: (Object e) {
            if (!mounted) return;
            final err = e is ApiException ? e : const ApiException.unreachable();
            setState(() => _run == null ? _error = err : _stuck = err);
          },
          cancelOnError: true,
        );
  }

  void _retry() {
    setState(() {
      _error = null;
      _stuck = null;
    });
    _watch();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final run = _run;
    final appBar = AppBar(backgroundColor: c.bg, surfaceTintColor: Colors.transparent, scrolledUnderElevation: 0);
    if (run == null) {
      final error = _error;
      return Scaffold(
        backgroundColor: c.bg,
        appBar: appBar,
        body: error == null
            ? const LoadingView(label: 'Loading the result…')
            : error.isNotFound
            ? const Center(
                child: EmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'Result not found',
                  message: 'It may have been deleted, or it belongs to another account.',
                ),
              )
            : ErrorView(error: error, title: "Couldn't load this result", onRetry: _retry),
      );
    }
    return Scaffold(
      backgroundColor: c.bg,
      appBar: appBar,
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.sm,
          AppSpacing.xl,
          AppSpacing.xxl + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Text(run.source.name ?? 'My recording', style: context.text.headlineLarge),
          const SizedBox(height: 6),
          Text(
            toolName(run.tool),
            style: context.text.bodyLarge?.copyWith(color: c.accent, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: AppSpacing.xl),
          if (run.status.active)
            _Progress(run: run, stuck: _stuck, onRetry: _retry)
          else if (run.status == ToolRunStatus.failed)
            _Failed(run: run)
          else
            _Results(run: run, onChanged: _retry),
          const SizedBox(height: AppSpacing.xxl),
          _Remove(run: run),
        ],
      ),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.run, required this.stuck, required this.onRetry});

  final ToolRun run;
  final ApiException? stuck;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final step = run.step.isEmpty ? 'Waiting to start' : run.step;
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: true,
            child: Row(
              children: [
                SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: c.accent)),
                const SizedBox(width: AppSpacing.md),
                Expanded(child: Text(step, style: context.text.titleMedium)),
                Text('${run.progress}%', style: monoStyle(fontSize: 13, color: c.textMuted)),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          TweenAnimationBuilder<double>(
            tween: Tween(end: run.progress.clamp(0, 100) / 100),
            duration: const Duration(milliseconds: 700),
            curve: Curves.easeOutCubic,
            builder: (_, v, _) => ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.full),
              child: LinearProgressIndicator(
                value: v,
                minHeight: 6,
                color: c.accent,
                backgroundColor: c.border,
                semanticsLabel: step,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            'You can leave this page. The result will be on the Tools page.',
            style: context.text.bodySmall?.copyWith(color: c.textMuted),
          ),
          if (stuck != null) ...[
            const SizedBox(height: AppSpacing.lg),
            Notice(tone: NoticeTone.error, child: Text(stuck!.userMessage)),
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: GhostButton(
                label: 'Try again',
                icon: Icons.refresh_rounded,
                height: 40,
                expand: false,
                onPressed: onRetry,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Failed extends StatelessWidget {
  const _Failed({required this.run});

  final ToolRun run;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Notice(tone: NoticeTone.error, child: Text(run.error ?? "It didn't work this time. Please try again.")),
      const SizedBox(height: AppSpacing.lg),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: GhostButton(
          label: 'Try again',
          icon: Icons.refresh_rounded,
          height: 44,
          expand: false,
          onPressed: () => replacePage(context, ToolScreen(tool: run.tool, source: run.source)),
        ),
      ),
    ],
  );
}

class _Results extends StatelessWidget {
  const _Results({required this.run, required this.onChanged});

  final ToolRun run;

  /// The run changed elsewhere (notes edited): load it again.
  final VoidCallback onChanged;

  void _openSong(BuildContext context, String id) {
    final song = AppScope.read(context).songById(id);
    if (song != null) {
      openSong(context, song);
    } else {
      pushPage(context, SongDetailScreen(songId: id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final master = run.tool == ToolId.master ? MasterInfo.tryParse(run.info) : null;
    final songId = run.songId;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (songId != null) ...[
          AppCard(
            child: Row(
              children: [
                Expanded(child: Text('It is in your songs on Sing now.', style: context.text.titleMedium)),
                const SizedBox(width: AppSpacing.md),
                PrimaryButton(
                  label: 'Open the song',
                  height: 40,
                  expand: false,
                  onPressed: () => _openSong(context, songId),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
        ],
        if (master != null) ...[_MasterFacts(info: master), const SizedBox(height: AppSpacing.xl)],
        for (final out in run.outputs) ...[
          if (out.isMidi) _MidiResult(run: run, out: out, onEdited: onChanged) else _AudioResult(run: run, out: out),
          const SizedBox(height: AppSpacing.xl),
        ],
      ],
    );
  }
}

String _lufs(double n) => '${n.toStringAsFixed(1).replaceFirst('-', '−')} LUFS';
String _db(double n) => '${n.toStringAsFixed(1).replaceFirst('-', '−')} dB';

class _MasterFacts extends StatelessWidget {
  const _MasterFacts({required this.info});

  final MasterInfo info;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final head = context.text.bodySmall?.copyWith(color: c.textMuted);
    TableRow row(String name, String before, String after) => TableRow(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.separator, width: 0.5)),
      ),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text(name, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text(before, style: monoStyle(fontSize: 13, color: c.textMuted)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text(
            after,
            style: monoStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.text),
          ),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Table(
          columnWidths: const {0: FlexColumnWidth(1.2), 1: FlexColumnWidth(), 2: FlexColumnWidth()},
          children: [
            TableRow(
              children: [
                const SizedBox.shrink(),
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text('Before', style: head),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text('After', style: head),
                ),
              ],
            ),
            row('Loudness', _lufs(info.before.lufs), _lufs(info.after.lufs)),
            row('Highest peak', _db(info.before.peakDb), _db(info.after.peakDb)),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          'Streaming services play songs at about ${_lufs(masterLoudness['streaming']!.toDouble())}.',
          style: context.text.bodySmall?.copyWith(color: c.textMuted),
        ),
      ],
    );
  }
}

const _mimeByEnding = {'mp3': 'audio/mpeg', 'wav': 'audio/wav', 'flac': 'audio/flac', 'mid': 'audio/midi'};

/// Downloads one result and opens the share sheet with it (on iOS that is
/// also how it is saved to Files). Tracks which button is busy.
mixin _Download<T extends StatefulWidget> on State<T> {
  ToolRun get run;
  ToolOutput get out;

  /// The file ending being fetched.
  String? busy;
  String? error;

  Future<void> download(BuildContext buttonContext, String ending, [AudioFormat? format]) async {
    if (busy != null) return;
    HapticFeedback.selectionClick();
    final box = buttonContext.findRenderObject() as RenderBox?;
    final origin = box == null || !box.hasSize ? null : box.localToGlobal(Offset.zero) & box.size;
    setState(() {
      busy = ending;
      error = null;
    });
    try {
      final bytes = await AppScope.read(context).api.downloadToolOutput(run.id, out.id, format: format);
      final name = '${safeFileName('${run.source.name ?? 'Melody'} - ${out.label}')}.$ending';
      final mime = _mimeByEnding[ending] ?? 'application/octet-stream';
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(bytes, mimeType: mime, name: name)],
          fileNameOverrides: [name],
          sharePositionOrigin: origin,
        ),
      );
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.userMessage);
    } catch (e) {
      debugPrint('share failed: $e');
      if (mounted) setState(() => error = "Couldn't share the file. Please try again.");
    }
    if (mounted) setState(() => busy = null);
  }

  Widget shareButton(String label, String ending, [AudioFormat? format]) => Builder(
    builder: (b) {
      final c = b.colors;
      final mine = busy == ending;
      return Pressable(
        onTap: busy == null ? () => download(b, ending, format) : null,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 150),
          opacity: busy == null || mine ? 1 : 0.4,
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(color: c.tint(c.text, 6), borderRadius: BorderRadius.circular(UiRadius.control)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (mine)
                  SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: c.text))
                else
                  Icon(Icons.ios_share_rounded, size: 16, color: c.text),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(color: c.text, fontSize: 14, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget? errorLine() => error == null
      ? null
      : Padding(
          padding: const EdgeInsets.only(top: AppSpacing.md),
          child: Notice(tone: NoticeTone.error, child: Text(error!)),
        );
}

class _AudioResult extends StatefulWidget {
  const _AudioResult({required this.run, required this.out});

  final ToolRun run;
  final ToolOutput out;

  @override
  State<_AudioResult> createState() => _AudioResultState();
}

class _AudioResultState extends State<_AudioResult> with _Download {
  bool _more = false;

  @override
  ToolRun get run => widget.run;
  @override
  ToolOutput get out => widget.out;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final api = AppScope.read(context).api;
    final next = [
      for (final t in toolList)
        if (t.id == ToolId.song ? isWholeSong(run.tool, out.id) : t.id != run.tool) t,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(out.label),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (out.url.isNotEmpty)
                ToolAudioPlayer(
                  url: api.resolveMediaUrl(out.url),
                  label: resultName(run, out.label),
                  durationMs: out.durationMs,
                ),
              const SizedBox(height: AppSpacing.md),
              Text('Save or share', style: context.text.bodySmall?.copyWith(color: c.textMuted)),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [for (final f in AudioFormat.values) shareButton(f.name.toUpperCase(), f.name, f)],
              ),
              ?errorLine(),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () => setState(() => _more = !_more),
            style: TextButton.styleFrom(
              foregroundColor: c.accent,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              minimumSize: const Size(0, 44),
              textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            iconAlignment: IconAlignment.end,
            icon: Icon(_more ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 20),
            label: const Text('Use it in another tool'),
          ),
        ),
        if (_more)
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final t in next)
                ChoicePill(
                  label: t.name,
                  icon: t.icon,
                  selected: false,
                  onTap: () => pushPage(context, ToolScreen(tool: t.id, source: ToolRunSource(run.id, out.id))),
                ),
            ],
          ),
      ],
    );
  }
}

class _MidiResult extends StatefulWidget {
  const _MidiResult({required this.run, required this.out, required this.onEdited});

  final ToolRun run;
  final ToolOutput out;
  final VoidCallback onEdited;

  @override
  State<_MidiResult> createState() => _MidiResultState();
}

class _MidiResultState extends State<_MidiResult> with _Download {
  @override
  ToolRun get run => widget.run;
  @override
  ToolOutput get out => widget.out;

  @override
  Widget build(BuildContext context) {
    final count = run.info?['notes'];
    final sub = [if (count is num) '${count.round()} notes', if (run.info?['edited'] == true) 'edited'].join(', ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(out.label, subtitle: sub.isEmpty ? null : sub),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  PrimaryButton(
                    label: 'Listen and edit',
                    icon: Icons.edit_note_rounded,
                    height: 40,
                    expand: false,
                    onPressed: () async {
                      await pushPage<void>(
                        context,
                        NotesScreen(runId: run.id, output: out.id, title: resultName(run, out.label)),
                      );
                      widget.onEdited();
                    },
                  ),
                  shareButton('MIDI file', 'mid'),
                ],
              ),
              ?errorLine(),
            ],
          ),
        ),
      ],
    );
  }
}

class _Remove extends StatefulWidget {
  const _Remove({required this.run});

  final ToolRun run;

  @override
  State<_Remove> createState() => _RemoveState();
}

class _RemoveState extends State<_Remove> {
  bool _busy = false;

  Future<void> _remove() async {
    final run = widget.run;
    final active = run.status.active;
    final danger = context.colors.danger;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(active ? 'Stop this?' : 'Delete this result?'),
        content: Text(
          active
              ? 'It stops and is thrown away.'
              : run.songId != null
              ? 'The song stays in your songs.'
              : "This can't be undone.",
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.of(d).pop(true),
            style: TextButton.styleFrom(foregroundColor: danger),
            child: Text(active ? 'Stop' : 'Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final tools = ToolsController.of(AppScope.read(context));
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await tools.delete(run.id);
    } on ApiException catch (e) {
      if (mounted) setState(() => _busy = false);
      messenger.showSnackBar(SnackBar(content: Text(e.userMessage)));
      return;
    }
    HapticFeedback.mediumImpact();
    if (mounted) nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final active = widget.run.status.active;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        onPressed: _busy ? null : _remove,
        style: TextButton.styleFrom(
          foregroundColor: c.danger,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          minimumSize: const Size(0, 44),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        icon: _busy
            ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: c.danger))
            : Icon(active ? Icons.stop_circle_outlined : Icons.delete_outline_rounded, size: 20),
        label: Text(active ? 'Stop' : 'Delete result'),
      ),
    );
  }
}
