import 'package:flutter/material.dart';

import '../../../state/create_song_form.dart';
import '../../theme.dart';
import '../common.dart';
import '../create_flow_widgets.dart';

/// "Earlier lyrics (n)": the takes that "New ideas" replaced, to bring one back.
class EarlierLyricsButton extends StatelessWidget {
  const EarlierLyricsButton({super.key, required this.list, required this.isDuet, required this.onPick});

  final List<Suggestion> list;
  final bool isDuet;
  final ValueChanged<Suggestion> onPick;

  @override
  Widget build(BuildContext context) {
    if (list.isEmpty) return const SizedBox.shrink();
    return TextButton.icon(
      onPressed: () => showEarlierLyrics(context, list: list, isDuet: isDuet, onPick: onPick),
      icon: const Icon(Icons.history_rounded, size: 18),
      label: Text('Earlier lyrics (${list.length})'),
      style: TextButton.styleFrom(foregroundColor: context.colors.textMuted),
    );
  }
}

/// A sheet with the earlier lyrics, newest first; "Bring back" puts one among the suggestions.
Future<void> showEarlierLyrics(
  BuildContext context, {
  required List<Suggestion> list,
  required bool isDuet,
  required ValueChanged<Suggestion> onPick,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (sheet) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.75,
    maxChildSize: 0.95,
    builder: (sheet, scroll) => ListView.separated(
      controller: scroll,
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xl),
      itemCount: list.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.md),
      itemBuilder: (sheet, i) {
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Earlier lyrics', style: sheet.text.headlineSmall),
                const SizedBox(height: 4),
                Text(
                  'Takes that "New ideas" replaced. Bring one back to pick it.',
                  style: sheet.text.bodyMedium?.copyWith(color: sheet.colors.textMuted),
                ),
              ],
            ),
          );
        }
        final s = list[i - 1];
        return AppCard(
          color: Colors.transparent,
          borderColor: sheet.colors.border,
          padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.sm, AppSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 260),
                child: ClipRect(
                  child: SingleChildScrollView(
                    physics: const ClampingScrollPhysics(),
                    padding: const EdgeInsets.only(right: AppSpacing.sm),
                    child: LyricsPreview(lyrics: s.lyrics, isDuet: isDuet),
                  ),
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () {
                    Navigator.of(sheet).pop();
                    onPick(s);
                  },
                  icon: const Icon(Icons.undo_rounded, size: 18),
                  label: const Text('Bring back'),
                ),
              ),
            ],
          ),
        );
      },
    ),
  ),
);
