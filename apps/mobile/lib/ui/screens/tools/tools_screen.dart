import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../api/api_client.dart';
import '../../../state/app_store.dart';
import '../../../state/tools_controller.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../../widgets/song_rows.dart';
import '../../widgets/tools/tool_widgets.dart';
import 'tool_info.dart';
import 'tool_run_screen.dart';
import 'tool_screen.dart';

/// Tools tab: the studio tools, and "Your results" (web `ToolsScreen`).
class ToolsScreen extends StatefulWidget {
  const ToolsScreen({super.key});

  /// How often the results are checked while one of them is working.
  @visibleForTesting
  static Duration pollEvery = const Duration(seconds: 4);

  @override
  State<ToolsScreen> createState() => _ToolsScreenState();
}

class _ToolsScreenState extends State<ToolsScreen> {
  late final ToolsController _tools = ToolsController.of(AppScope.read(context));
  Timer? _poll;

  /// The runs that were working at the last look.
  Set<String> _working = const {};

  @override
  void initState() {
    super.initState();
    _tools.addListener(_schedulePoll);
    _tools.addListener(_noticeSongs);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _tools.ensureLoaded();
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _tools.removeListener(_schedulePoll);
    _tools.removeListener(_noticeSongs);
    super.dispose();
  }

  /// A run that saved a song has just finished: the song is new in the library.
  void _noticeSongs() {
    final runs = _tools.runs ?? const <ToolRun>[];
    final saved = runs.any((r) => _working.contains(r.id) && r.status == ToolRunStatus.done && r.songId != null);
    _working = {
      for (final r in runs)
        if (r.status.active) r.id,
    };
    if (saved && mounted) unawaited(AppScope.read(context).loadSongs(silent: true));
  }

  /// Checks the results again in a moment while one of them is working.
  void _schedulePoll() {
    if (!_tools.anyActive || _tools.runsLoading) {
      if (!_tools.anyActive) {
        _poll?.cancel();
        _poll = null;
      }
      return;
    }
    _poll ??= Timer(ToolsScreen.pollEvery, () {
      _poll = null;
      if (mounted) _tools.loadRuns(silent: true);
    });
  }

  Future<void> _refresh() async {
    final store = AppScope.read(context);
    await Future.wait([_tools.refresh(), store.loadSongs(silent: true)]);
  }

  Future<bool> _confirmDelete(ToolRun run) async {
    final danger = context.colors.danger;
    final active = run.status.active;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(active ? 'Stop this?' : 'Delete this result?'),
        content: Text(
          active
              ? 'It stops and is thrown away.'
              : run.songId != null
              ? 'The song stays in your library.'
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
    if (ok != true || !mounted) return false;
    try {
      await _tools.delete(run.id);
    } on ApiException catch (e) {
      if (mounted) showError(context, e);
      return false;
    }
    HapticFeedback.mediumImpact();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ColoredBox(
      color: c.bg,
      child: RefreshIndicator(
        color: c.accent,
        onRefresh: _refresh,
        child: ListenableBuilder(
          listenable: _tools,
          builder: (context, _) {
            final tools = _tools;
            final runs = tools.runs;
            return CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.xl, AppSpacing.xl, 0),
                  sliver: SliverList.list(
                    children: [
                      const PageHeader(
                        title: 'Tools',
                        subtitle: 'Work on a finished song, a recording, or something the tools made.',
                      ),
                      if (tools.infoError != null) ...[
                        Notice(tone: NoticeTone.warn, child: Text(tools.infoError!.userMessage)),
                        const SizedBox(height: AppSpacing.lg),
                      ],
                      ListGroup(
                        dividerIndent: AppSpacing.lg + 40 + AppSpacing.md,
                        children: [for (final t in toolList) _ToolRow(text: t, status: tools.info?.status(t.id))],
                      ),
                      const SizedBox(height: AppSpacing.xxl),
                      const SectionHeader('Your results'),
                    ],
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
                  sliver: SliverToBoxAdapter(
                    child: runs == null && tools.runsError != null
                        ? ErrorView(
                            error: tools.runsError!,
                            compact: true,
                            title: "Couldn't load your results",
                            onRetry: tools.loadRuns,
                          )
                        : runs == null
                        ? const LoadingView(compact: true)
                        : runs.isEmpty
                        ? const EmptyState(
                            icon: Icons.tune_rounded,
                            title: 'Nothing yet',
                            message: 'What the tools make shows up here.',
                          )
                        : ListGroup(
                            dividerIndent: AppSpacing.lg + 44 + AppSpacing.md,
                            children: [
                              for (final r in runs)
                                Dismissible(
                                  key: ValueKey('run-${r.id}'),
                                  direction: DismissDirection.endToStart,
                                  confirmDismiss: (_) => _confirmDelete(r),
                                  background: Container(
                                    color: c.danger,
                                    alignment: AlignmentDirectional.centerEnd,
                                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
                                    child: Icon(
                                      r.status.active ? Icons.stop_circle_outlined : Icons.delete_outline_rounded,
                                      color: Colors.white,
                                    ),
                                  ),
                                  child: ToolRunRow(
                                    run: r,
                                    onTap: () => pushPage(context, ToolRunScreen(runId: r.id)),
                                  ),
                                ),
                            ],
                          ),
                  ),
                ),
                SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xxl + MediaQuery.paddingOf(context).bottom)),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// A tool in the list: its icon, name and one line; greyed out with the
/// reason when the server can't run it.
class _ToolRow extends StatelessWidget {
  const _ToolRow({required this.text, required this.status});

  final ToolText text;
  final ToolStatus? status;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final off = status != null && !status!.available;
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
      child: Row(
        children: [
          IconBadge(text.icon, color: off ? c.textFaint : c.accent),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(text.name, style: context.text.titleMedium),
                const SizedBox(height: 2),
                Text(
                  off ? (status!.reason ?? 'Not available right now.') : text.short,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.bodySmall?.copyWith(color: c.textMuted),
                ),
              ],
            ),
          ),
          if (!off) ...[
            const SizedBox(width: AppSpacing.sm),
            Icon(Icons.chevron_right_rounded, color: c.textFaint, size: 20),
          ],
        ],
      ),
    );
    if (off) return Opacity(opacity: 0.6, child: Semantics(enabled: false, child: row));
    return Semantics(
      button: true,
      child: InkWell(
        onTap: () => pushPage(context, ToolScreen(tool: text.id)),
        child: row,
      ),
    );
  }
}
