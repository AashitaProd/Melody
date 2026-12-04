import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme.dart';
import 'font_sheet.dart' show ColorSwatches;
import 'picture_design.dart';

/// One lyric line on the picture.
typedef StyleLine = ({String id, String text});

/// The words of one line, with where each sits in the line.
List<({int start, int end, String word})> lineWords(String text) => [
  for (final m in RegExp(r'\S+').allMatches(text)) (start: m.start, end: m.end, word: m.group(0)!),
];

/// "Style words": tap a word, then another in the same line to take the words
/// between, and colour them or make them bold or slanted. Selections are
/// always whole words, so Devanagari and Urdu letters are never split.
class WordStyler extends StatefulWidget {
  const WordStyler({super.key, required this.lines, required this.marks, required this.onChanged, this.onClose});

  final List<StyleLine> lines;
  final List<PictureMark> marks;
  final ValueChanged<List<PictureMark>> onChanged;
  final VoidCallback? onClose;

  @override
  State<WordStyler> createState() => _WordStylerState();
}

class _WordStylerState extends State<WordStyler> {
  /// The selected line (index into [WordStyler.lines]) and its first and last word.
  ({int line, int anchor, int focus})? _sel;

  StyleLine? get _line => _sel == null || _sel!.line >= widget.lines.length ? null : widget.lines[_sel!.line];

  /// The selected characters, whole words.
  (int, int)? get _range {
    final sel = _sel, line = _line;
    if (sel == null || line == null) return null;
    final words = lineWords(line.text);
    if (words.isEmpty) return null;
    final a = sel.anchor.clamp(0, words.length - 1), b = sel.focus.clamp(0, words.length - 1);
    final first = words[a < b ? a : b], last = words[a < b ? b : a];
    return snapToWords(line.text, first.start, last.end);
  }

  void _tap(int line, int word) {
    HapticFeedback.selectionClick();
    setState(() {
      final sel = _sel;
      if (sel == null || sel.line != line) {
        _sel = (line: line, anchor: word, focus: word);
      } else if (sel.anchor == word && sel.focus == word) {
        _sel = null;
      } else if (sel.anchor == sel.focus) {
        _sel = (line: line, anchor: sel.anchor, focus: word);
      } else {
        _sel = (line: line, anchor: word, focus: word);
      }
    });
  }

  void _apply(MarkEdit edit) {
    final line = _line, range = _range;
    if (line == null || range == null) return;
    widget.onChanged(editMarks(widget.marks, line.id, line.text, range.$1, range.$2, edit));
  }

  bool _all(bool Function(PictureMark m) test) {
    final line = _line, range = _range;
    if (line == null || range == null) return false;
    return marksAll(widget.marks, line.id, range.$1, range.$2, test);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final range = _range;
    final has = range != null;
    final bold = _all((m) => m.bold);
    final italic = _all((m) => m.italic);
    return Container(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.sm, AppSpacing.lg),
      decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.format_color_text_rounded, size: 18, color: c.textMuted),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: Text('Style words', style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w600))),
              if (widget.onClose != null)
                IconButton(tooltip: 'Close', onPressed: widget.onClose, icon: const Icon(Icons.close_rounded, size: 20)),
            ],
          ),
          Text(
            has ? 'Now choose a colour, B or I.' : 'Tap a word, then another in the same line to take the words between.',
            style: context.text.bodySmall?.copyWith(color: c.textMuted),
          ),
          const SizedBox(height: AppSpacing.md),
          for (final (i, line) in widget.lines.indexed) ...[
            if (i > 0) const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final (j, w) in lineWords(line.text).indexed)
                  _Word(
                    word: w.word,
                    mark: _markAt(line.id, w.start),
                    selected: _sel?.line == i && range != null && w.start >= range.$1 && w.end <= range.$2,
                    onTap: () => _tap(i, j),
                  ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          AnimatedOpacity(
            duration: const Duration(milliseconds: 150),
            opacity: has ? 1 : 0.4,
            child: IgnorePointer(
              ignoring: !has,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ColorSwatches(value: null, size: 28, withAuto: true, onChanged: (col) => _apply(SetColor(col))),
                  const SizedBox(height: AppSpacing.sm),
                  Row(
                    children: [
                      _Toggle(label: 'B', tooltip: 'Bold', on: bold, onTap: () => _apply(SetBold(!bold))),
                      const SizedBox(width: AppSpacing.sm),
                      _Toggle(label: 'I', tooltip: 'Italic', italic: true, on: italic, onTap: () => _apply(SetItalic(!italic))),
                      const Spacer(),
                      TextButton(onPressed: () => _apply(const ClearStyle()), child: const Text('Clear style')),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The style of the word starting at [start], merged from its marks.
  PictureMark? _markAt(String line, int start) {
    Color? color;
    var bold = false, italic = false;
    for (final m in widget.marks) {
      if (m.line != line || start < m.start || start >= m.end) continue;
      color = m.color ?? color;
      bold |= m.bold;
      italic |= m.italic;
    }
    final m = PictureMark(line: line, start: start, end: start + 1, color: color, bold: bold, italic: italic);
    return m.plain ? null : m;
  }
}

class _Word extends StatelessWidget {
  const _Word({required this.word, required this.mark, required this.selected, required this.onTap});

  final String word;
  final PictureMark? mark;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final m = mark;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(
            color: selected ? c.accent.withValues(alpha: 0.2) : c.card,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: selected ? c.accent : c.border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                word,
                style: context.text.bodyMedium?.copyWith(
                  fontWeight: m?.bold ?? false ? FontWeight.w800 : FontWeight.w500,
                  fontStyle: m?.italic ?? false ? FontStyle.italic : FontStyle.normal,
                ),
              ),
              if (m?.color != null)
                Container(
                  height: 3,
                  width: 18,
                  margin: const EdgeInsets.only(top: 1),
                  decoration: BoxDecoration(color: m!.color, borderRadius: BorderRadius.circular(2)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Toggle extends StatelessWidget {
  const _Toggle({required this.label, required this.tooltip, required this.on, required this.onTap, this.italic = false});

  final String label;
  final String tooltip;
  final bool on;
  final bool italic;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        toggled: on,
        label: tooltip,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            width: 44,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? c.accent : c.card,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: on ? c.accent : c.border),
            ),
            child: ExcludeSemantics(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  fontStyle: italic ? FontStyle.italic : FontStyle.normal,
                  color: on ? Colors.white : c.text,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
