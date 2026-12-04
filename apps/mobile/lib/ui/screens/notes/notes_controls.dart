// Small controls of the note editor: chips, the play button, the loudness
// slider and the tempo dialog.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/core.dart';
import '../../../core/note_edit.dart';
import '../../theme.dart';
import '../../widgets/common.dart';

/// A compact control in the editor's settings row. [on] gives it the accent.
class EditorChip extends StatelessWidget {
  const EditorChip({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.trailing,
    this.on = false,
    this.tooltip,
  });

  final String label;
  final IconData? icon;
  final IconData? trailing;
  final bool on;
  final VoidCallback? onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final fg = on ? c.accent : c.text;
    final chip = Pressable(
      onTap: onTap,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 150),
        opacity: onTap == null ? 0.4 : 1,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: on ? c.accentSoft : c.fill,
            borderRadius: BorderRadius.circular(UiRadius.control - 3),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 16, color: on ? c.accent : c.textMuted), const SizedBox(width: 6)],
              Text(
                label,
                style: context.text.labelLarge?.copyWith(color: fg, fontWeight: FontWeight.w600, fontSize: 13.5),
              ),
              if (trailing != null) ...[const SizedBox(width: 2), Icon(trailing, size: 16, color: c.textMuted)],
            ],
          ),
        ),
      ),
    );
    return tooltip == null ? chip : Tooltip(message: tooltip, child: chip);
  }
}

/// A square icon button of the editor's toolbars.
class EditorIconButton extends StatelessWidget {
  const EditorIconButton({super.key, required this.icon, required this.label, required this.onPressed, this.color});

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return IconButton(
      onPressed: onPressed,
      tooltip: label,
      icon: Icon(icon, size: 22),
      color: color ?? c.text,
      disabledColor: c.textFaint.withValues(alpha: 0.5),
      constraints: const BoxConstraints.tightFor(width: 42, height: 44),
      padding: EdgeInsets.zero,
      style: IconButton.styleFrom(
        minimumSize: const Size(42, 44),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(UiRadius.control - 3)),
      ),
    );
  }
}

/// Play / pause with the time it is at.
class PlayButton extends StatelessWidget {
  const PlayButton({super.key, required this.playing, required this.position, required this.onPressed});

  final bool playing;
  final ValueNotifier<double> position;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      label: playing ? 'Pause' : 'Play',
      child: Pressable(
        onTap: onPressed,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 150),
          opacity: onPressed == null ? 0.4 : 1,
          child: Container(
            height: 44,
            padding: const EdgeInsets.only(left: 12, right: 16),
            decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(22)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: c.accentInk, size: 24),
                const SizedBox(width: 6),
                ValueListenableBuilder<double>(
                  valueListenable: position,
                  builder: (context, ms, _) => SizedBox(
                    width: 38,
                    child: Text(
                      formatMs(ms),
                      style: monoStyle(fontSize: 14, color: c.accentInk, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// How hard the chosen notes are played. One undo step per drag.
class LoudnessSlider extends StatefulWidget {
  const LoudnessSlider({super.key, required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  State<LoudnessSlider> createState() => _LoudnessSliderState();
}

class _LoudnessSliderState extends State<LoudnessSlider> {
  double? _draft;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final v = _draft ?? widget.value.toDouble();
    return Row(
      children: [
        Icon(Icons.volume_up_rounded, size: 18, color: c.textMuted),
        const SizedBox(width: 8),
        Text('Loudness', style: context.text.bodySmall?.copyWith(color: c.textMuted)),
        Expanded(
          child: Slider(
            value: v,
            min: 1,
            max: 127,
            activeColor: c.accent,
            inactiveColor: c.border,
            label: '${v.round()}',
            semanticFormatterCallback: (v) => '${v.round()} of 127',
            onChanged: (v) => setState(() => _draft = v),
            onChangeEnd: (v) {
              setState(() => _draft = null);
              widget.onChanged(v.round());
            },
          ),
        ),
        SizedBox(
          width: 30,
          child: Text(
            '${v.round()}',
            textAlign: TextAlign.right,
            style: monoStyle(fontSize: 12.5, color: c.textMuted),
          ),
        ),
      ],
    );
  }
}

String formatBpm(double bpm) =>
    bpm == bpm.roundToDouble() ? '${bpm.round()}' : bpm.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');

/// Asks for a new tempo. Null when cancelled.
Future<double?> askTempo(BuildContext context, double bpm) => showDialog<double>(
  context: context,
  builder: (_) => _TempoDialog(bpm: bpm),
);

class _TempoDialog extends StatefulWidget {
  const _TempoDialog({required this.bpm});
  final double bpm;

  @override
  State<_TempoDialog> createState() => _TempoDialogState();
}

class _TempoDialogState extends State<_TempoDialog> {
  late final _ctl = TextEditingController(text: formatBpm(widget.bpm));
  String? _error;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _done() {
    final v = double.tryParse(_ctl.text.trim().replaceAll(',', '.'));
    if (v == null || v < minBpm || v > maxBpm) {
      setState(() => _error = 'Between ${minBpm.round()} and ${maxBpm.round()}');
      return;
    }
    Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Tempo'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _ctl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _done(),
            decoration: InputDecoration(suffixText: 'bpm', errorText: _error),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Sets the grid and the tempo of the MIDI file. The notes stay where they are.',
            style: context.text.bodySmall?.copyWith(color: context.colors.textMuted),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        TextButton(onPressed: _done, child: const Text('Set')),
      ],
    );
  }
}
