import 'package:flutter/material.dart';

import '../../core/core.dart';
import '../theme.dart';
import 'common.dart';
import 'create_song_tiles.dart';

/// Small "In your voice" label for songs sung with the user's own voice.
class OwnVoiceLabel extends StatelessWidget {
  const OwnVoiceLabel({super.key});

  @override
  Widget build(BuildContext context) =>
      AppBadge('In your voice', color: context.colors.accent, icon: Icons.record_voice_over_outlined);
}

/// Grouped list (iOS settings style): soft grey rounded block, rows separated
/// by hairlines inset past the leading icon or cover.
class ListGroup extends StatelessWidget {
  const ListGroup({super.key, required this.children, this.dividerIndent = AppSpacing.lg});

  final List<Widget> children;

  /// Left inset of the hairline between rows.
  final double dividerIndent;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ClipRRect(
      borderRadius: BorderRadius.circular(UiRadius.card),
      child: ColoredBox(
        color: c.fill,
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) Divider(height: 1, thickness: 0.5, indent: dividerIndent, color: c.separator),
                children[i],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Flat list row for a song (Apple Music style): cover, title, one muted line
/// (artist or style), and a quiet status label. No card around it.
class SongRow extends StatelessWidget {
  const SongRow({super.key, required this.song, this.onTap, this.coverSize = 56});

  final Song song;
  final VoidCallback? onTap;
  final double coverSize;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final status = switch (song.status) {
      SongStatus.draft => 'Draft',
      SongStatus.generating => 'Making…',
      SongStatus.ready => null,
    };
    return Semantics(
      button: true,
      label: song.title,
      child: InkWell(
        onTap: onTap ?? () => openSong(context, song),
        borderRadius: BorderRadius.circular(UiRadius.control),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: Row(
            children: [
              SongCover(song: song, size: coverSize),
              const SizedBox(width: AppSpacing.md + 2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleMedium),
                    const SizedBox(height: 3),
                    Text(
                      [songSubtitle(song), if (song.isDuet) 'Duet'].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodySmall?.copyWith(color: c.textMuted),
                    ),
                    if (song.ownVoice || status != null) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          if (status != null)
                            AppBadge(status, color: song.status == SongStatus.generating ? c.warning : c.textMuted),
                          if (song.ownVoice) const OwnVoiceLabel(),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Icon(Icons.chevron_right_rounded, color: c.textFaint, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

/// Square tile for a horizontal shelf: big cover, title and one muted line
/// (or a status / "In your voice" label).
class SongShelfTile extends StatelessWidget {
  const SongShelfTile({super.key, required this.song, this.size = 148, this.onTap});

  final Song song;
  final double size;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      label: song.title,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap ?? () => openSong(context, song),
        child: SizedBox(
          width: size,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SongCover(song: song, size: size),
              const SizedBox(height: AppSpacing.sm),
              Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleSmall),
              // A song that can't be sung yet shows its status; one in the user's voice says so.
              if (song.status != SongStatus.ready) ...[
                const SizedBox(height: 4),
                StatusBadge(song.status),
              ] else if (song.ownVoice) ...[
                const SizedBox(height: 4),
                const OwnVoiceLabel(),
              ] else ...[
                const SizedBox(height: 1),
                Text(
                  songSubtitle(song),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.bodySmall?.copyWith(color: c.textMuted),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Flat list row for a recorded take: the score in its colour, the song and
/// part, and when it was sung.
class TakeRow extends StatelessWidget {
  const TakeRow({super.key, required this.take, required this.songTitle, this.subtitle, this.onTap});

  final Take take;
  final String songTitle;

  /// Second line; defaults to the part and when it was sung.
  final String? subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final score = take.score?.overall;
    final tone = score == null ? c.textFaint : c.score(score);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(UiRadius.control),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: c.tint(tone, 12), shape: BoxShape.circle),
              child: Text(
                score == null ? '–' : '$score',
                style: monoStyle(fontSize: 16, fontWeight: FontWeight.w700, color: tone),
              ),
            ),
            const SizedBox(width: AppSpacing.md + 2),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(songTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleMedium),
                  const SizedBox(height: 3),
                  Text(
                    subtitle ?? '${choiceLabel[take.choice]} · ${relativeDate(take.createdAt)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.bodySmall?.copyWith(color: c.textMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Icon(Icons.chevron_right_rounded, color: c.textFaint, size: 20),
          ],
        ),
      ),
    );
  }
}

/// Settings-style row for a [ListGroup]: leading icon, title, optional muted
/// subtitle, and a chevron (or a custom [trailing]).
class GroupRow extends StatelessWidget {
  const GroupRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
    this.color,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;

  /// Icon and title colour (e.g. danger); defaults to the text colours.
  final Color? color;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: 14),
        child: Row(
          children: [
            Icon(icon, color: color ?? c.textMuted, size: 22),
            const SizedBox(width: AppSpacing.md + 2),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: context.text.bodyLarge?.copyWith(color: color ?? c.text, height: 1.25)),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodySmall?.copyWith(color: c.textMuted),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            trailing ??
                (onTap == null
                    ? const SizedBox.shrink()
                    : Icon(Icons.chevron_right_rounded, color: c.textFaint, size: 20)),
          ],
        ),
      ),
    );
  }
}
