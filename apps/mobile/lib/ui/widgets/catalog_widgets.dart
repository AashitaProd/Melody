import 'package:flutter/material.dart';

import '../../core/core.dart';
import '../theme.dart';
import 'common.dart';

/// A catalog song's thumbnail (YouTube artwork), cropped to [width] x
/// [height]. Falls back to a quiet music-note tile while loading or when the
/// image can't be shown.
class CatalogThumb extends StatelessWidget {
  const CatalogThumb({super.key, required this.url, this.width = 64, this.height = 64, this.radius = AppRadius.md});

  final String url;
  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final placeholder = Container(
      color: c.bgElevated,
      alignment: Alignment.center,
      child: Icon(Icons.music_note_rounded, color: c.textFaint, size: (height * 0.4).clamp(16, 40)),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: width,
        height: height,
        child: url.isEmpty
            ? placeholder
            : Image.network(
                url,
                fit: BoxFit.cover,
                // Web: show the image even when its host doesn't allow CORS.
                webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                frameBuilder: (_, child, frame, sync) => sync || frame != null ? child : placeholder,
                errorBuilder: (_, _, _) => placeholder,
              ),
      ),
    );
  }
}

/// One search result: thumbnail, title, artist and length.
class CatalogHitTile extends StatelessWidget {
  const CatalogHitTile({
    super.key,
    required this.hit,
    required this.onTap,
    this.imported = false,
    this.padding = const EdgeInsets.symmetric(vertical: AppSpacing.sm),
  });

  final CatalogHit hit;
  final VoidCallback onTap;

  /// Around the row; a [CatalogList] insets it from the card's edges.
  final EdgeInsetsGeometry padding;

  /// Already in the user's library (opens straight to the version picker).
  final bool imported;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final meta = [if (hit.artist.isNotEmpty) hit.artist, if (hit.durationMs > 0) formatMs(hit.durationMs)].join(' · ');
    return Semantics(
      button: true,
      label: '${hit.title}${hit.artist.isEmpty ? '' : ', ${hit.artist}'}${imported ? ', in your library' : ''}',
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        scale: 0.99,
        child: Padding(
          padding: padding,
          child: Row(
            children: [
              CatalogThumb(url: hit.thumbnailUrl, width: 64, height: 64),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(hit.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleMedium),
                    if (meta.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.bodyMedium?.copyWith(color: c.textMuted),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              if (imported)
                Icon(Icons.check_circle_outline_rounded, color: c.success, size: 20)
              else
                Icon(Icons.chevron_right_rounded, color: c.textFaint, size: 22),
            ],
          ),
        ),
      ),
    );
  }
}

/// Inset of a row inside a [CatalogList] card.
const _listRowPadding = EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md - 2, AppSpacing.lg, AppSpacing.md - 2);

/// Songs in one grouped card with hairlines between them (web `CatalogList`).
/// [imported] marks the ones already in the library.
class CatalogList extends StatelessWidget {
  const CatalogList({super.key, required this.hits, required this.onOpen, this.imported});

  final List<CatalogHit> hits;
  final ValueChanged<CatalogHit> onOpen;
  final bool Function(CatalogHit hit)? imported;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ClipRRect(
      borderRadius: BorderRadius.circular(UiRadius.card),
      child: ColoredBox(
        color: c.fill,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < hits.length; i++) ...[
              if (i > 0)
                Divider(height: 1, thickness: 0.5, indent: AppSpacing.md + 64 + AppSpacing.md, color: c.separator),
              CatalogHitTile(
                key: ValueKey(hits[i].videoId),
                hit: hits[i],
                padding: _listRowPadding,
                imported: imported?.call(hits[i]) ?? false,
                onTap: () => onOpen(hits[i]),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Placeholder rows for a [CatalogList] while it loads (web `CatalogListSkeleton`).
class CatalogListSkeleton extends StatelessWidget {
  const CatalogListSkeleton({super.key, this.label = 'Loading', this.rows = 5});

  final String label;
  final int rows;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget bar(double widthFactor, double height) => FractionallySizedBox(
      alignment: Alignment.centerLeft,
      widthFactor: widthFactor,
      child: Container(
        height: height,
        decoration: BoxDecoration(color: c.cardHover, borderRadius: BorderRadius.circular(AppRadius.sm)),
      ),
    );
    return Semantics(
      label: label,
      liveRegion: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(UiRadius.card),
        child: ColoredBox(
          color: c.fill,
          child: Column(
            children: [
              for (var i = 0; i < rows; i++) ...[
                if (i > 0) Divider(height: 1, thickness: 0.5, color: c.separator),
                Padding(
                  padding: _listRowPadding,
                  child: Row(
                    children: [
                      Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(color: c.cardHover, borderRadius: BorderRadius.circular(AppRadius.md)),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [bar(0.4, 14), const SizedBox(height: 8), bar(0.6, 12)],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
