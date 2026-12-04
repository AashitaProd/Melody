import 'dart:async';

import 'package:flutter/material.dart';

import '../../audio/wav_player.dart';
import '../../core/core.dart';
import '../../state/app_store.dart';
import '../tabs.dart';
import '../theme.dart';
import 'common.dart';
import 'create_flow_widgets.dart';

/// The styles of one music type (or all of them, grouped). A style with a
/// sample in the chosen mood has a play button; listening doesn't choose it.
/// Without samples it is a plain style picker.
class StylePicker extends StatefulWidget {
  const StylePicker({
    super.key,
    required this.selected,
    required this.mood,
    required this.onChanged,
    this.tab = AppTab.create,
  });

  final Genre selected;
  final Mood mood;
  final ValueChanged<Genre> onChanged;

  /// The tab this picker lives on: a sample stops when another tab is
  /// shown. Null for a picker on a pushed page, which only stops when
  /// covered.
  final int? tab;

  /// Replaced in tests.
  @visibleForTesting
  static WavPlayer Function() createPlayer = WavPlayer.new;

  @override
  State<StylePicker> createState() => _StylePickerState();
}

class _StylePickerState extends State<StylePicker> {
  static const _all = 'All';

  late String _group = genreGroups
      .firstWhere((g) => g.$2.contains(widget.selected), orElse: () => genreGroups.first)
      .$1;
  StyleSamples _samples = const {};
  WavPlayer? _player;
  StreamSubscription<void>? _completed;

  /// The sample that plays or is loading.
  String? _playing;

  @override
  void initState() {
    super.initState();
    AppScope.read(context).styleSamples().then(
      (s) {
        if (mounted) setState(() => _samples = s);
      },
      onError: (_) {}, // no samples: choosing a style still works
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Tabs stay built under other tabs and pages.
    final covered = ModalRoute.of(context)?.isCurrent == false;
    final tab = AppScope.of(context).tab;
    final away = widget.tab != null && tab != widget.tab;
    if ((away || covered) && _playing != null) _stop();
  }

  @override
  void didUpdateWidget(StylePicker old) {
    super.didUpdateWidget(old);
    if (old.mood != widget.mood && _playing != null) _stop();
  }

  @override
  void dispose() {
    _completed?.cancel();
    _player?.dispose();
    super.dispose();
  }

  void _stop() {
    _playing = null;
    unawaited(_player?.stop());
  }

  Future<void> _toggle(String url) async {
    if (_playing == url) {
      setState(_stop);
      return;
    }
    setState(() => _playing = url);
    var player = _player;
    if (player == null) {
      player = _player = StylePicker.createPlayer();
      _completed = player.onComplete.listen((_) {
        if (mounted) setState(() => _playing = null);
      });
    }
    await player.stop();
    final ok = await player.loadUrl(url);
    if (!mounted || _playing != url) return;
    if (!ok) {
      setState(() => _playing = null);
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(const SnackBar(content: Text("That sample couldn't be played. Try again in a moment.")));
      return;
    }
    await player.playFrom(Duration.zero);
    // The sample may have been stopped while it was starting.
    if (!mounted || _playing != url) await player.stop();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final shown = [
      for (final g in genreGroups)
        if (_group == _all || _group == g.$1) g,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FieldLabel('Style', hint: genreLabel[widget.selected]),
        PillRow<String>(
          values: [_all, for (final g in genreGroups) g.$1],
          label: (g) => g,
          selected: _group,
          onChanged: (g) => setState(() {
            // The playing sample's stop button may not be shown any more.
            if (g != _group && _playing != null) _stop();
            _group = g;
          }),
        ),
        for (final (label, styles) in shown) ...[
          const SizedBox(height: AppSpacing.md),
          if (_group == _all)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: Text(label, style: context.text.bodySmall?.copyWith(color: c.textMuted)),
            ),
          for (final genre in styles) _row(context, genre),
        ],
      ],
    );
  }

  Widget _row(BuildContext context, Genre genre) {
    final c = context.colors;
    final on = genre == widget.selected;
    final url = _samples[genre]?[widget.mood];
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: on ? c.tint(c.accent, 14) : c.fill,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => widget.onChanged(genre),
          child: Semantics(
            selected: on,
            child: SizedBox(
              height: 48,
              child: Row(
                children: [
                  const SizedBox(width: AppSpacing.lg),
                  Expanded(
                    child: Text(
                      genreLabel[genre]!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: on ? c.accent : c.text,
                        fontSize: 15,
                        fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                  ),
                  if (url != null)
                    IconButton(
                      tooltip: '${_playing == url ? 'Stop' : 'Play'} ${genreLabel[genre]} sample',
                      icon: Icon(_playing == url ? Icons.pause_rounded : Icons.play_arrow_rounded, color: c.accent),
                      onPressed: () => _toggle(url),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
