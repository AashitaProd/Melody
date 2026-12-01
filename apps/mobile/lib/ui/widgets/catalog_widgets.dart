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
  const CatalogHitTile({super.key, required this.hit, required this.onTap, this.imported = false});

  final CatalogHit hit;
  final VoidCallback onTap;

  /// Already in the user's library (opens straight to the version picker).
  final bool imported;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final meta = [if (hit.artist.isNotEmpty) hit.artist, if (hit.durationMs > 0) formatMs(hit.durationMs)].join(' · ');
    return Semantics(
      button: true,
      label: '${hit.title}${hit.artist.isEmpty ? '' : ', ${hit.artist}'}',
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        scale: 0.99,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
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
