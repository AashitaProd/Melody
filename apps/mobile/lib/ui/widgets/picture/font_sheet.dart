import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../theme.dart';
import '../common.dart';
import 'picture_design.dart';

/// The three things the Font button changes.
enum FontTab { style, size, colour }

/// What the font sheet shows and changes: the font's id, the size (60 to 100,
/// a share of the biggest that fits) and the colour (null: automatic).
typedef FontChoice = ({String family, double size, Color? color});

/// The Font sheet: Style, Size and Colour, one at a time. Every change is
/// applied at once through [onChanged], so the picture follows.
Future<void> showFontSheet(
  BuildContext context, {
  required FontChoice value,
  required ValueChanged<FontChoice> onChanged,
  required List<PictureFont> fonts,
  FontTab tab = FontTab.style,
}) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  // The picture stays in view above the sheet.
  barrierColor: Colors.black12,
  backgroundColor: context.colors.card,
  builder: (_) => FontSheet(value: value, onChanged: onChanged, fonts: fonts, tab: tab),
);

class FontSheet extends StatefulWidget {
  const FontSheet({super.key, required this.value, required this.onChanged, required this.fonts, this.tab = FontTab.style});

  final FontChoice value;

  /// The fonts that suit the lyrics' script.
  final List<PictureFont> fonts;
  final ValueChanged<FontChoice> onChanged;
  final FontTab tab;

  @override
  State<FontSheet> createState() => _FontSheetState();
}

class _FontSheetState extends State<FontSheet> {
  late FontChoice _v = widget.value;
  late FontTab _tab = widget.tab;

  void _set(FontChoice v) {
    setState(() => _v = v);
    widget.onChanged(v);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.xl + bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Font', style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: AppSpacing.md),
          SegmentedControl<FontTab>(
            segments: const [
              Segment(FontTab.style, 'Style'),
              Segment(FontTab.size, 'Size'),
              Segment(FontTab.colour, 'Colour'),
            ],
            selected: _tab,
            onChanged: (t) => setState(() => _tab = t),
          ),
          const SizedBox(height: AppSpacing.lg),
          switch (_tab) {
            FontTab.style => Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final f in widget.fonts)
                  _FontTile(font: f, selected: f.id == _v.family, onTap: () => _set((family: f.id, size: _v.size, color: _v.color))),
              ],
            ),
            FontTab.size => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Slider(
                  value: _v.size.clamp(pictureMinSize, pictureMaxSize),
                  min: pictureMinSize,
                  max: pictureMaxSize,
                  divisions: 8,
                  onChanged: (s) => _set((family: _v.family, size: s.roundToDouble(), color: _v.color)),
                  semanticFormatterCallback: (s) => 'Size ${s.round()}%',
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Smaller', style: context.text.bodySmall?.copyWith(color: c.textMuted)),
                    Text('As big as fits', style: context.text.bodySmall?.copyWith(color: c.textMuted)),
                  ],
                ),
              ],
            ),
            FontTab.colour => ColorSwatches(
              value: _v.color,
              withAuto: true,
              onChanged: (col) => _set((family: _v.family, size: _v.size, color: col)),
            ),
          },
        ],
      ),
    );
  }
}

class _FontTile extends StatelessWidget {
  const _FontTile({required this.font, required this.selected, required this.onTap});

  final PictureFont font;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    var sample = TextStyle(fontSize: 20, fontWeight: font.weight, color: c.text, height: 1.2);
    if (useGoogleFonts && font.google != null) {
      try {
        sample = GoogleFonts.getFont(font.google!, textStyle: sample);
      } catch (_) {}
    }
    return Semantics(
      button: true,
      selected: selected,
      label: '${font.label} font',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 104,
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm, horizontal: AppSpacing.sm),
          decoration: BoxDecoration(
            color: selected ? c.accent.withValues(alpha: 0.12) : c.fill,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: selected ? c.accent : Colors.transparent, width: 1.5),
          ),
          child: ExcludeSemantics(
            child: Column(
              children: [
                Text(font.sample, style: sample, maxLines: 1),
                const SizedBox(height: 4),
                Text(font.label, style: context.text.bodySmall?.copyWith(color: c.textMuted)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A row of colour dots; with [withAuto], first an "Auto" dot (null).
class ColorSwatches extends StatelessWidget {
  const ColorSwatches({super.key, required this.value, required this.onChanged, this.withAuto = false, this.size = 34});

  final Color? value;
  final ValueChanged<Color?> onChanged;
  final bool withAuto;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget dot(Color? col, String label) {
      final on = col == null ? value == null : value?.toARGB32() == col.toARGB32();
      return Semantics(
        button: true,
        selected: on,
        label: label,
        child: GestureDetector(
          onTap: () => onChanged(col),
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: col ?? c.fill,
              border: Border.all(color: on ? c.accent : c.border, width: on ? 3 : 1),
            ),
            child: col == null ? Icon(Icons.auto_awesome_rounded, size: size * 0.5, color: c.textMuted) : null,
          ),
        ),
      );
    }

    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        if (withAuto) dot(null, 'Automatic colour'),
        for (final col in pictureColors) dot(col, 'Colour ${colorHex(col)}'),
      ],
    );
  }
}
