import 'package:flutter/material.dart';

import '../../../state/app_store.dart';
import '../../../state/ideas_store.dart';
import '../../theme.dart';

/// Where the idea being written is kept: "Saved", "Saving…", or on this device.
class SaveNote extends StatelessWidget {
  const SaveNote({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final c = context.colors;
    return ListenableBuilder(
      listenable: store.ideas,
      builder: (context, _) {
        final status = store.ideas.statusOf(id);
        final (IconData? icon, String text) = switch (status) {
          SaveStatus.account => (Icons.check_rounded, 'Saved'),
          SaveStatus.saving => (null, 'Saving…'),
          SaveStatus.device when store.signedIn => (Icons.cloud_off_rounded, 'Saved on this device for now'),
          SaveStatus.device => (Icons.check_rounded, 'Saved on this device'),
          null => (null, ''),
        };
        final style = context.text.bodySmall?.copyWith(color: c.textMuted);
        return Semantics(
          liveRegion: true,
          child: SizedBox(
            height: 20,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (status == SaveStatus.saving)
                  SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(strokeWidth: 1.6, color: c.textMuted),
                  )
                else if (icon != null)
                  Icon(icon, size: 14, color: c.textMuted),
                if (text.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style)),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Above the idea: is it saved, starting a new one, and the history.
class IdeaBar extends StatelessWidget {
  const IdeaBar({super.key, required this.id, required this.canStartNew, required this.onNew, required this.onHistory});

  final String id;
  final bool canStartNew;
  final VoidCallback onNew;
  final VoidCallback onHistory;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final c = context.colors;
    final buttonStyle = TextButton.styleFrom(
      foregroundColor: c.text,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      minimumSize: const Size(0, 40),
      textStyle: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: ListenableBuilder(
        listenable: store.ideas,
        builder: (context, _) {
          final started = store.ideas.statusOf(id) != null;
          return Row(
            children: [
              Expanded(child: SaveNote(id: id)),
              if (started)
                TextButton.icon(
                  style: buttonStyle,
                  onPressed: canStartNew ? onNew : null,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('New idea'),
                ),
              TextButton.icon(
                style: buttonStyle,
                onPressed: onHistory,
                icon: const Icon(Icons.history_rounded, size: 18),
                label: const Text('History'),
              ),
            ],
          );
        },
      ),
    );
  }
}
