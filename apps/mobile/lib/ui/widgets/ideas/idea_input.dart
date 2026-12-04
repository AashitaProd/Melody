import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../audio/dictation.dart';
import '../../../audio/mic_pitch.dart';
import '../../../state/app_store.dart';
import '../../../state/create_song_form.dart';
import '../../tabs.dart';
import '../../theme.dart';
import '../common.dart';

String _clock(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

/// The idea box: type it, or tap the mic and say it in any language.
class IdeaInput extends StatefulWidget {
  const IdeaInput({super.key, required this.controller, required this.focusNode, required this.onDictating});

  final TextEditingController controller;
  final FocusNode focusNode;

  /// The user is speaking their idea, or it is being written down.
  final ValueChanged<bool> onDictating;

  @override
  State<IdeaInput> createState() => _IdeaInputState();
}

class _IdeaInputState extends State<IdeaInput> {
  Dictation? _dictation;
  bool _wasBusy = false;

  /// The spoken text didn't fit, so its end was left out.
  bool _full = false;

  int? _tab;

  Dictation get _d => _dictation ??= Dictation(transcribe: AppScope.read(context).api.transcribe, onText: _insert)
    ..addListener(_onDictation);

  void _onDictation() {
    final busy = _d.busy;
    if (busy != _wasBusy) {
      _wasBusy = busy;
      widget.onDictating(busy);
    }
    if (mounted) setState(() {});
  }

  void _insert(String text) {
    HapticFeedback.selectionClick();
    final before = widget.controller.text.trimRight();
    final next = before.isEmpty ? text : '$before $text';
    _full = next.length > LyricLimits.thoughtsMax;
    final value = _full ? next.substring(0, LyricLimits.thoughtsMax) : next;
    widget.controller.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    widget.focusNode.requestFocus();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Leaving the Create tab (it stays alive behind the others) lets go of the mic.
    final tab = AppScope.of(context).tab;
    final left = _tab == AppTab.create && tab != AppTab.create;
    _tab = tab;
    if (left && (_dictation?.busy ?? false)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _dictation?.cancel());
    }
  }

  @override
  void dispose() {
    final d = _dictation;
    if (d != null) {
      d.removeListener(_onDictation);
      d.dispose();
      if (_wasBusy) widget.onDictating(false);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final d = _dictation;
    final status = d?.status ?? DictationStatus.idle;
    final busy = status != DictationStatus.idle;
    final canSpeak = !Dictation.serverCantTranscribe;
    final style = displayStyle(fontSize: 19, fontWeight: FontWeight.w500, color: c.text, height: 1.4);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: widget.controller,
                focusNode: widget.focusNode,
                minLines: 4,
                maxLines: 10,
                maxLength: LyricLimits.thoughtsMax,
                readOnly: status == DictationStatus.writing,
                onChanged: (_) {
                  if (_full) setState(() => _full = false);
                },
                // Only near the limit, so a long story is never cut without the person seeing why.
                buildCounter: (_, {required currentLength, required isFocused, maxLength}) =>
                    currentLength > LyricLimits.thoughtsMax - 100 ? Text('$currentLength/$maxLength') : null,
                textCapitalization: TextCapitalization.sentences,
                style: style,
                decoration: InputDecoration(
                  hintText: "e.g. We met on a rainy evening in Mumbai and I can't stop thinking about it…",
                  hintStyle: style.copyWith(color: c.textFaint),
                  filled: false,
                  contentPadding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, AppSpacing.sm),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
              ),
              if (canSpeak || busy)
                Padding(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
                  child: SizedBox(height: 44, child: _micRow(context, status)),
                ),
            ],
          ),
        ),
        if (d?.error != null) ...[
          const SizedBox(height: AppSpacing.sm),
          _DictationError(dictation: d!),
        ],
        if (_full) ...[
          const SizedBox(height: 6),
          Text(
            'That was longer than the box holds, so the end was left out.',
            style: context.text.bodySmall?.copyWith(color: c.textMuted),
          ),
        ],
      ],
    );
  }

  Widget _micRow(BuildContext context, DictationStatus status) {
    final c = context.colors;
    final muted = context.text.bodyMedium?.copyWith(color: c.textMuted);
    final d = _dictation;
    return Row(
      children: [
        switch (status) {
          DictationStatus.idle => const Spacer(),
          DictationStatus.starting => Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: AppSpacing.sm),
              child: Text('Opening your mic…', style: muted),
            ),
          ),
          DictationStatus.recording => Expanded(
            child: Semantics(
              label: 'Listening. Speak now.',
              liveRegion: true,
              child: Row(
                children: [
                  Expanded(child: _Waveform(levels: d!.levels)),
                  const SizedBox(width: AppSpacing.sm),
                  Text(_clock(d.elapsed), style: monoStyle(fontSize: 13, color: c.textMuted)),
                ],
              ),
            ),
          ),
          DictationStatus.writing => Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: AppSpacing.sm),
              child: Row(
                children: [
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 1.8, color: c.textMuted),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(child: Text('Writing down what you said…', style: muted, overflow: TextOverflow.ellipsis)),
                ],
              ),
            ),
          ),
        },
        if (status == DictationStatus.idle)
          _RoundButton(
            icon: Icons.mic_none_rounded,
            tooltip: 'Speak your idea, in any language',
            onTap: () {
              FocusManager.instance.primaryFocus?.unfocus();
              unawaited(_d.start());
            },
          ),
        if (status != DictationStatus.idle) ...[
          const SizedBox(width: AppSpacing.sm),
          _RoundButton(icon: Icons.close_rounded, tooltip: 'Cancel', onTap: () => d?.cancel()),
        ],
        if (status == DictationStatus.recording) ...[
          const SizedBox(width: AppSpacing.sm),
          _RoundButton(icon: Icons.check_rounded, tooltip: 'Done speaking', accent: true, onTap: () => unawaited(d?.finish())),
        ],
      ],
    );
  }
}

/// A 44 px round icon button: soft grey, or the accent for the main action.
class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.tooltip, required this.onTap, this.accent = false});

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        excludeSemantics: true,
        child: Pressable(
          onTap: onTap,
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: accent ? c.accent : c.bg, shape: BoxShape.circle),
            child: Icon(icon, size: 22, color: accent ? c.accentInk : c.text),
          ),
        ),
      ),
    );
  }
}

/// The mic's loudness, newest on the right.
class _Waveform extends StatelessWidget {
  const _Waveform({required this.levels});

  final List<double> levels;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: SizedBox(
        height: 32,
        child: LayoutBuilder(
          builder: (context, box) {
            final fit = (box.maxWidth / 6).floor().clamp(0, levels.length);
            final shown = levels.sublist(levels.length - fit);
            return Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                for (final l in shown)
                  Container(
                    width: 3,
                    height: 32 * (l < 0.1 ? 0.1 : l),
                    margin: const EdgeInsets.symmetric(horizontal: 1.5),
                    decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(2)),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Why the idea couldn't be heard, with a way on: try again, or open the mic settings.
class _DictationError extends StatelessWidget {
  const _DictationError({required this.dictation});

  final Dictation dictation;

  @override
  Widget build(BuildContext context) {
    final d = dictation;
    return Notice(
      tone: Dictation.serverCantTranscribe ? NoticeTone.info : NoticeTone.warn,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(d.error!),
          if (d.canRetry || d.denied)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Wrap(
                spacing: AppSpacing.sm,
                children: [
                  if (d.canRetry)
                    TextButton(onPressed: () => unawaited(d.retry()), child: const Text('Try again')),
                  if (d.denied)
                    TextButton(onPressed: () => unawaited(MicPitchStream.openSettings()), child: const Text('Open settings')),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
