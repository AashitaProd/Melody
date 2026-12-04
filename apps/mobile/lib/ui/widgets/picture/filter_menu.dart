import 'package:flutter/material.dart';

import '../../theme.dart';
import 'font_sheet.dart' show ColorSwatches;
import 'picture_design.dart';

/// The picture's filters: the photo's blur, the light/dark shade, and a solid panel behind the words.
enum PictureFilter {
  blur('Blur', Icons.blur_on_rounded),
  light('Light', Icons.brightness_6_rounded),
  opaque('Opaque', Icons.rectangle_rounded);

  const PictureFilter(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// "Filters ▾": a menu of the filters, so they take no room until one is wanted.
class FilterMenuButton extends StatelessWidget {
  const FilterMenuButton({super.key, required this.hasPhoto, required this.opaque, required this.onSelected});

  final bool hasPhoto;

  /// Whether the panel is on (ticked in the menu).
  final bool opaque;
  final ValueChanged<PictureFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return PopupMenuButton<PictureFilter>(
      tooltip: 'Filters',
      onSelected: onSelected,
      position: PopupMenuPosition.under,
      color: c.card,
      itemBuilder: (_) => [
        for (final f in PictureFilter.values)
          PopupMenuItem(
            value: f,
            enabled: f != PictureFilter.blur || hasPhoto,
            child: Row(
              children: [
                Icon(f.icon, size: 20, color: c.textMuted),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    f == PictureFilter.blur && !hasPhoto
                        ? 'Blur (choose a photo first)'
                        : f == PictureFilter.opaque
                        ? 'Opaque panel'
                        : f.label,
                  ),
                ),
                if (f == PictureFilter.opaque && opaque) Icon(Icons.check_rounded, size: 18, color: c.accent),
              ],
            ),
          ),
      ],
      child: const ToolChip(icon: Icons.tune_rounded, label: 'Filters', dropdown: true),
    );
  }
}

/// A small pill-shaped button in the picture's toolbar.
class ToolChip extends StatelessWidget {
  const ToolChip({super.key, required this.icon, required this.label, this.onTap, this.selected = false, this.dropdown = false});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool selected;
  final bool dropdown;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final body = Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: selected ? c.accent.withValues(alpha: 0.14) : c.fill,
        borderRadius: BorderRadius.circular(19),
        border: Border.all(color: selected ? c.accent : Colors.transparent),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: selected ? c.accent : c.text),
          const SizedBox(width: 6),
          Text(label, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600, color: selected ? c.accent : c.text)),
          if (dropdown) Icon(Icons.arrow_drop_down_rounded, size: 20, color: c.textMuted),
        ],
      ),
    );
    if (onTap == null) return body;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(19), child: body),
    );
  }
}

/// The controls of the open filter, under the toolbar.
class FilterPanel extends StatelessWidget {
  const FilterPanel({super.key, required this.filter, required this.design, required this.onChanged, required this.onClose});

  final PictureFilter filter;
  final PictureDesign design;
  final ValueChanged<PictureDesign> onChanged;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final muted = context.text.bodySmall?.copyWith(color: c.textMuted);
    Widget slider(String label, double value, String low, String high, ValueChanged<double> set) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SliderTheme(
              data: SliderTheme.of(context).copyWith(overlayShape: SliderComponentShape.noOverlay),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: Slider(
                  value: value.clamp(0, 100),
                  max: 100,
                  onChanged: set,
                  semanticFormatterCallback: (v) => '$label ${v.round()}',
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [Text(low, style: muted), Text(high, style: muted)],
            ),
          ],
        );

    final opaque = design.backdrop == BackdropType.opaque;
    return Container(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.sm, AppSpacing.lg),
      decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(filter.icon, size: 18, color: c.textMuted),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  filter == PictureFilter.opaque ? 'Opaque panel' : filter.label,
                  style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              if (filter == PictureFilter.opaque)
                Switch.adaptive(
                  value: opaque,
                  activeTrackColor: c.accent,
                  onChanged: (on) => onChanged(design.copyWith(backdrop: on ? BackdropType.opaque : BackdropType.none)),
                ),
              IconButton(tooltip: 'Close', onPressed: onClose, icon: const Icon(Icons.close_rounded, size: 20)),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.sm),
            child: switch (filter) {
              PictureFilter.blur => slider('Blur', design.blur, 'Sharp', 'Blurred', (v) => onChanged(design.copyWith(blur: v))),
              PictureFilter.light => slider('Light', design.light, 'Dark', 'Light', (v) => onChanged(design.copyWith(light: v))),
              PictureFilter.opaque => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('A solid panel behind the words.', style: muted),
                  const SizedBox(height: AppSpacing.md),
                  ColorSwatches(
                    value: design.backdropColor,
                    size: 30,
                    onChanged: (col) => onChanged(design.copyWith(backdrop: BackdropType.opaque, backdropColor: col)),
                  ),
                ],
              ),
            },
          ),
        ],
      ),
    );
  }
}
