import 'package:flutter/material.dart';

import '../../core/core.dart';
import '../screens/catalog_song_screen.dart';
import '../screens/generating_screen.dart';
import '../screens/lyrics_editor_screen.dart';
import '../screens/song_detail_screen.dart';
import '../theme.dart';
import 'common.dart';

/// Colour for a 0..100 score (app-wide palette; `context.colors.score(s)`
/// follows a pinned subtree).
Color scoreColor(int s) => AppPalette.current.score(s);

/// Opens the right screen for a song depending on its status. Catalog songs
/// (found with Search) open their import progress / version picker: they are
/// never drafted or generated.
void openSong(BuildContext context, Song song) {
  if (song.source == SongSource.catalog) {
    pushPage(context, CatalogSongScreen(songId: song.id));
    return;
  }
  switch (song.status) {
    case SongStatus.draft:
      pushPage(context, LyricsEditorScreen(songId: song.id));
    case SongStatus.generating:
      pushPage(context, GeneratingScreen(songId: song.id));
    case SongStatus.ready:
      pushPage(context, SongDetailScreen(songId: song.id));
  }
}

String songMeta(Song s) =>
    '${s.isDuet ? 'Duet' : 'Solo'} · ${genreLabel[s.genre]} · ${formatMs(s.durationMs)}';

/// Small outlined tag with an icon or emoji and a label.
class MetaChip extends StatelessWidget {
  const MetaChip({super.key, required this.label, this.icon, this.emoji, this.color});

  final String label;
  final IconData? icon;
  final String? emoji;

  /// Icon colour; defaults to the faint text colour.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: c.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (emoji != null) ...[Text(emoji!, style: const TextStyle(fontSize: 12.5)), const SizedBox(width: 5)],
          if (icon != null) ...[Icon(icon, size: 14, color: color ?? c.textFaint), const SizedBox(width: 5)],
          Text(label, style: TextStyle(color: c.text, fontSize: 12.5, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}

/// Draft / generating badge (nothing for ready songs unless [showReady]).
class StatusBadge extends StatelessWidget {
  const StatusBadge(this.status, {super.key, this.showReady = false});

  final SongStatus status;
  final bool showReady;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (label, color) = switch (status) {
      SongStatus.draft => ('Draft', c.textMuted),
      SongStatus.generating => ('Generating', c.warning),
      SongStatus.ready => ('Ready', c.success),
    };
    if (status == SongStatus.ready && !showReady) return const SizedBox.shrink();
    return AppBadge(label, color: color);
  }
}

/// Coloured dots for the parts that appear in a song.
class PartDots extends StatelessWidget {
  const PartDots(this.song, {super.key, this.size = 8});

  final Song song;
  final double size;

  @override
  Widget build(BuildContext context) {
    final parts = {for (final l in song.lines) l.part};
    final ordered = [Part.male, Part.female, Part.both].where(parts.contains);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final p in ordered)
          Container(
            width: size,
            height: size,
            margin: const EdgeInsets.only(right: 4),
            decoration: BoxDecoration(color: context.colors.part(p), shape: BoxShape.circle),
          ),
      ],
    );
  }
}

/// Score in a hairline circle: monospace number in the score colour.
class ScoreBadge extends StatelessWidget {
  const ScoreBadge(this.score, {super.key, this.size = 48});

  final int? score;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = context.colors;
    final s = score;
    final c = s == null ? p.textFaint : p.score(s);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: p.tint(c, 8),
        border: Border.all(color: p.tint(c, 45), width: 1.5),
      ),
      child: Text(
        s == null ? '–' : '$s',
        style: monoStyle(color: c, fontWeight: FontWeight.w600, fontSize: size * 0.32),
      ),
    );
  }
}

/// List row for a song.
class SongListTile extends StatelessWidget {
  const SongListTile({super.key, required this.song, this.onTap});

  final Song song;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      onTap: onTap ?? () => openSong(context, song),
      child: Row(
        children: [
          SongCover(song: song, size: 56),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.titleMedium,
                      ),
                    ),
                    const SizedBox(width: 8),
                    StatusBadge(song.status),
                  ],
                ),
                const SizedBox(height: 4),
                Text(songMeta(song),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.bodySmall?.copyWith(color: c.textMuted)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    PartDots(song),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        '${capitalize(song.mood.name)} · ${song.key}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.bodySmall?.copyWith(color: c.textFaint),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: c.textFaint, size: 20),
        ],
      ),
    );
  }
}

/// List row for a recorded take.
class TakeTile extends StatelessWidget {
  const TakeTile({super.key, required this.take, required this.songTitle, this.onTap});

  final Take take;
  final String songTitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.colors;
    final c = choiceColor(take.choice, p);
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      onTap: onTap,
      child: Row(
        children: [
          ScoreBadge(take.score?.overall),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(songTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleSmall),
                const SizedBox(height: 6),
                Row(
                  children: [
                    AppBadge(choiceLabel[take.choice]!, color: c),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        '${relativeDate(take.createdAt)} · ${formatMs(take.durationMs)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.bodySmall?.copyWith(color: p.textFaint),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: p.textFaint, size: 20),
        ],
      ),
    );
  }
}
