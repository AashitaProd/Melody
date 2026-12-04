import 'package:flutter/material.dart';

import '../../../api/api_client.dart';
import '../../../state/app_store.dart';
import '../../../state/tools_controller.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../../widgets/create_flow_widgets.dart';
import '../../widgets/tools/tool_widgets.dart';
import 'tool_forms.dart';
import 'tool_info.dart';
import 'tool_run_screen.dart';

/// One tool: what to work on, the tool's choices, and the start button
/// (web `ToolScreen`). [source] picks what to work on up front.
class ToolScreen extends StatefulWidget {
  const ToolScreen({super.key, required this.tool, this.source});

  final ToolId tool;
  final ToolSource? source;

  @override
  State<ToolScreen> createState() => _ToolScreenState();
}

class _ToolScreenState extends State<ToolScreen> {
  /// Null: nothing chosen on this page yet, so [ToolScreen.source] counts.
  PickedSource? _chosen;
  bool _cleared = false;

  /// Bumped on every new choice so the form starts fresh.
  int _formKey = 0;
  Map<String, dynamic>? _params;
  bool _starting = false;
  String? _error;

  ToolsController get _tools => ToolsController.of(AppScope.read(context));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final store = AppScope.read(context);
      _tools.ensureLoaded();
      if (store.songsRes.isPending && !store.songsRes.isLoading) store.loadSongs();
    });
  }

  void _retry() {
    final store = AppScope.read(context);
    store.loadSongs();
    _tools.loadRuns();
  }

  void _pick(PickedSource? s) => setState(() {
    _chosen = s;
    _cleared = s == null;
    _params = null;
    _error = null;
    _formKey++;
  });

  Future<void> _start(PickedSource picked) async {
    final params = _params;
    if (params == null || _starting) return;
    setState(() {
      _starting = true;
      _error = null;
    });
    try {
      final run = await _tools.start(widget.tool, picked.source, params);
      if (!mounted) return;
      replacePage(context, ToolRunScreen(runId: run.id));
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _error = e.userMessage;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final c = context.colors;
    final text = toolText(widget.tool);
    return ListenableBuilder(
      listenable: _tools,
      builder: (context, _) {
        final tools = _tools;
        final choices = buildSourceChoices(store.songs, tools.runs ?? const [], resolve: store.api.resolveMediaUrl);
        final loading =
            (store.songsRes.isPending && store.songs.isEmpty) || (tools.runs == null && tools.runsError == null);
        final error = store.songs.isEmpty ? store.songsRes.error ?? tools.runsError : tools.runsError;
        final wanted = widget.source;
        // A recording isn't listed anywhere; what the run said about it is enough.
        final asked = wanted == null
            ? null
            : choices.find(wanted) ??
                  (wanted is ToolUploadSource
                      ? PickedSource(source: wanted, name: wanted.name ?? 'My recording', durationMs: 0)
                      : null);
        final picked = _chosen ?? (_cleared ? null : asked);
        final missing = _chosen == null && !_cleared && wanted != null && asked == null && !loading && error == null;
        final status = tools.info?.status(widget.tool);
        final off = status != null && !status.available ? (status.reason ?? 'Not available right now.') : null;
        final canStart = picked != null && _params != null && off == null;
        return Scaffold(
          backgroundColor: c.bg,
          appBar: AppBar(backgroundColor: c.bg, surfaceTintColor: Colors.transparent, scrolledUnderElevation: 0),
          body: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => FocusScope.of(context).unfocus(),
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.sm, AppSpacing.xl, AppSpacing.xxl),
              children: [
                PageHeader(title: text.name, subtitle: text.long),
                if (off != null) ...[
                  Notice(tone: NoticeTone.warn, child: Text(off)),
                  const SizedBox(height: AppSpacing.xl),
                ],
                if (missing) ...[
                  const Notice(
                    tone: NoticeTone.warn,
                    child: Text('That song or result is no longer there. Pick another one.'),
                  ),
                  const SizedBox(height: AppSpacing.xl),
                ],
                const FieldLabel('What to work on'),
                ToolSourcePicker(
                  choices: choices,
                  value: picked,
                  loading: loading,
                  error: error,
                  onRetry: _retry,
                  onChanged: _pick,
                ),
                if (picked != null) ...[
                  const SizedBox(height: AppSpacing.xxl),
                  ToolForm(
                    key: ValueKey('${picked.source.key}#$_formKey'),
                    tool: widget.tool,
                    args: ToolFormArgs(
                      picked: picked,
                      choices: choices,
                      info: tools.info,
                      choicesLoading: loading,
                      choicesError: error,
                      onRetryChoices: _retry,
                      onParams: (p) {
                        if (mounted) setState(() => _params = p);
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
          bottomNavigationBar: ColoredBox(
            color: c.bg,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.sm, AppSpacing.xl, AppSpacing.md),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_error != null) ...[
                      Notice(tone: NoticeTone.error, child: Text(_error!)),
                      const SizedBox(height: AppSpacing.sm),
                    ],
                    PrimaryButton(
                      label: text.action,
                      icon: text.icon,
                      busy: _starting,
                      onPressed: canStart ? () => _start(picked) : null,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
