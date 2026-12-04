import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/core.dart';
import '../../state/create_song_form.dart';
import '../theme.dart';
import 'common.dart';

const instrumentLabel = {
  Instrument.drums: 'Drums',
  Instrument.tabla: 'Tabla',
  Instrument.dholak: 'Dholak',
  Instrument.harmonium: 'Harmonium',
  Instrument.sitar: 'Sitar',
  Instrument.santoor: 'Santoor',
  Instrument.sarangi: 'Sarangi',
  Instrument.shehnai: 'Shehnai',
  Instrument.flute: 'Flute',
  Instrument.guitar: 'Guitar',
  Instrument.piano: 'Piano',
  Instrument.strings: 'Strings',
  Instrument.bass: 'Bass',
  Instrument.synth: 'Synth',
};

const languageLabel = {
  Language.english: 'English',
  Language.hindi: 'Hindi',
  Language.hinglish: 'Hinglish',
  Language.punjabi: 'Punjabi',
  Language.urdu: 'Urdu',
  Language.bengali: 'Bengali',
  Language.tamil: 'Tamil',
  Language.telugu: 'Telugu',
  Language.nepali: 'Nepali',
  Language.spanish: 'Spanish',
  Language.french: 'French',
};

/// Title block of a Create step: a back arrow (from step 2 on), "Step n of
/// m", a large title and a muted line under it.
class StepHeader extends StatelessWidget {
  const StepHeader({
    super.key,
    required this.step,
    required this.total,
    required this.title,
    this.subtitle,
    this.onBack,
  });

  /// 1-based.
  final int step;
  final int total;
  final String title;
  final String? subtitle;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (onBack != null) ...[
                Pressable(
                  onTap: onBack,
                  child: Padding(
                    padding: const EdgeInsets.only(right: AppSpacing.sm, top: 4, bottom: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.chevron_left_rounded, color: c.accent, size: 24),
                        Text('Back', style: context.text.bodyLarge?.copyWith(color: c.accent)),
                      ],
                    ),
                  ),
                ),
                const Spacer(),
              ],
              Text('Step $step of $total', style: context.text.bodySmall?.copyWith(color: c.textMuted)),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(title, style: context.text.headlineMedium),
          if (subtitle != null) ...[
            const SizedBox(height: 6),
            Text(subtitle!, style: context.text.bodyLarge?.copyWith(color: c.textMuted)),
          ],
        ],
      ),
    );
  }
}

/// A small label above a group of controls.
class FieldLabel extends StatelessWidget {
  const FieldLabel(this.label, {super.key, this.hint});

  final String label;
  final String? hint;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.md),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(label, style: context.text.titleMedium),
        if (hint != null) ...[
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              hint!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.text.bodySmall?.copyWith(color: context.colors.textFaint),
            ),
          ),
        ],
      ],
    ),
  );
}

/// One row of single-choice pills that scrolls sideways.
class PillRow<T> extends StatelessWidget {
  const PillRow({
    super.key,
    required this.values,
    required this.label,
    required this.selected,
    required this.onChanged,
  });

  final List<T> values;
  final String Function(T) label;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 36,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      itemCount: values.length,
      separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
      itemBuilder: (_, i) =>
          ChoicePill(label: label(values[i]), selected: values[i] == selected, onTap: () => onChanged(values[i])),
    ),
  );
}

/// Lyrics to read: the title and every line, grouped by section (with the
/// singer's colour in a duet). Empty lines are left out.
class LyricsPreview extends StatelessWidget {
  const LyricsPreview({super.key, required this.lyrics, required this.isDuet});

  final SongLyrics lyrics;
  final bool isDuet;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final title = lyrics.title.trim();
    final children = <Widget>[
      Text(title.isEmpty ? 'Untitled' : title, style: context.text.titleLarge),
      const SizedBox(height: AppSpacing.md),
    ];
    SectionKind? section;
    for (final l in lyrics.lines) {
      if (l.text.trim().isEmpty) continue;
      if (l.section != section) {
        section = l.section;
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.md, bottom: 4),
            child: Text(
              sectionLabel[l.section]!.toUpperCase(),
              style: context.text.labelSmall?.copyWith(color: c.textFaint, letterSpacing: 0.8),
            ),
          ),
        );
      }
      children.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isDuet) ...[
                Container(
                  width: 7,
                  height: 7,
                  margin: const EdgeInsets.only(top: 8, right: AppSpacing.sm),
                  decoration: BoxDecoration(color: c.part(l.part), shape: BoxShape.circle),
                ),
              ],
              Expanded(child: Text(l.text, style: context.text.bodyLarge?.copyWith(height: 1.4))),
            ],
          ),
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: children);
  }
}

/// One AI suggestion as a card: [LyricsPreview], scrolling inside the card.
class SuggestionCard extends StatelessWidget {
  const SuggestionCard({super.key, required this.lyrics, required this.isDuet, this.selected = false});

  final SongLyrics lyrics;
  final bool isDuet;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        border: Border.all(color: selected ? c.accent : c.border, width: selected ? 1.5 : 1),
        boxShadow: c.cardShadow,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.xl),
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.xl),
          children: [LyricsPreview(lyrics: lyrics, isDuet: isDuet)],
        ),
      ),
    );
  }
}

/// Small page dots under the suggestion cards.
class PageDots extends StatelessWidget {
  const PageDots({super.key, required this.count, required this.index});

  final int count;
  final int index;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            margin: const EdgeInsets.symmetric(horizontal: 3),
            width: i == index ? 18 : 7,
            height: 7,
            decoration: BoxDecoration(
              color: i == index ? c.accent : c.borderStrong,
              borderRadius: BorderRadius.circular(AppRadius.full),
            ),
          ),
      ],
    );
  }
}

/// Editable lyrics: a title and a list of lines, each with its section and
/// (in a duet) who sings it. Reports every change through [onChanged].
class LyricLinesEditor extends StatefulWidget {
  const LyricLinesEditor({super.key, required this.initial, required this.isDuet, required this.onChanged});

  final SongLyrics initial;
  final bool isDuet;
  final ValueChanged<SongLyrics> onChanged;

  @override
  State<LyricLinesEditor> createState() => _LyricLinesEditorState();
}

class _EditLine {
  _EditLine(this.section, this.part, String text) : text = TextEditingController(text: text);

  SectionKind section;
  Part part;
  final TextEditingController text;
  final key = UniqueKey();
}

class _LyricLinesEditorState extends State<LyricLinesEditor> {
  late final _title = TextEditingController(text: widget.initial.title);
  late final List<_EditLine> _lines = [
    for (final l in widget.initial.lines) _EditLine(l.section, l.part, l.text),
    if (widget.initial.lines.isEmpty) _EditLine(SectionKind.verse, widget.isDuet ? Part.male : Part.both, ''),
  ];

  @override
  void dispose() {
    _title.dispose();
    for (final l in _lines) {
      l.text.dispose();
    }
    super.dispose();
  }

  SongLyrics get _value => SongLyrics(
    title: _title.text,
    lines: [for (final l in _lines) LyricDraftLine(section: l.section, text: l.text.text, part: l.part)],
  );

  void _changed() => widget.onChanged(_value);

  void _add() {
    if (_lines.length >= LyricLimits.linesMax) return;
    final last = _lines.isEmpty ? null : _lines.last;
    // A duet alternates voices by default; the section carries on.
    final part = !widget.isDuet
        ? Part.both
        : last == null
        ? Part.male
        : last.part == Part.male
        ? Part.female
        : Part.male;
    setState(() => _lines.add(_EditLine(last?.section ?? SectionKind.verse, part, '')));
    _changed();
  }

  void _remove(_EditLine l) {
    setState(() => _lines.remove(l));
    l.text.dispose();
    _changed();
  }

  void _cyclePart(_EditLine l) {
    HapticFeedback.selectionClick();
    setState(() => l.part = Part.values[(l.part.index + 1) % Part.values.length]);
    _changed();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _title,
          maxLength: LyricLimits.titleMax,
          buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
          textCapitalization: TextCapitalization.words,
          style: context.text.headlineSmall,
          onChanged: (_) => _changed(),
          decoration: InputDecoration(
            hintText: 'Song title',
            hintStyle: context.text.headlineSmall?.copyWith(color: c.textFaint),
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: EdgeInsets.zero,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        for (var i = 0; i < _lines.length; i++) _lineRow(context, i),
        const SizedBox(height: AppSpacing.sm),
        Align(
          alignment: Alignment.centerLeft,
          child: GhostButton(
            label: 'Add a line',
            icon: Icons.add_rounded,
            expand: false,
            onPressed: _lines.length < LyricLimits.linesMax ? _add : null,
          ),
        ),
      ],
    );
  }

  Widget _lineRow(BuildContext context, int i) {
    final c = context.colors;
    final l = _lines[i];
    final newSection = i == 0 || _lines[i - 1].section != l.section;
    return Padding(
      key: l.key,
      padding: EdgeInsets.only(top: newSection && i > 0 ? AppSpacing.md : 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              PopupMenuButton<SectionKind>(
                tooltip: 'Section',
                initialValue: l.section,
                onSelected: (s) {
                  setState(() => l.section = s);
                  _changed();
                },
                itemBuilder: (_) => [
                  for (final s in SectionKind.values) PopupMenuItem(value: s, child: Text(sectionLabel[s]!)),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        sectionLabel[l.section]!,
                        style: context.text.bodySmall?.copyWith(
                          color: newSection ? c.textMuted : c.textFaint,
                          fontWeight: newSection ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                      Icon(Icons.expand_more_rounded, size: 16, color: c.textFaint),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              if (widget.isDuet) PartTag(l.part, compact: true, onTap: () => _cyclePart(l)),
              IconButton(
                tooltip: 'Remove line',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.close_rounded, size: 18, color: c.textFaint),
                onPressed: _lines.length > 1 ? () => _remove(l) : null,
              ),
            ],
          ),
          TextField(
            controller: l.text,
            maxLength: LyricLimits.lineMax,
            buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
            textCapitalization: TextCapitalization.sentences,
            minLines: 1,
            maxLines: 3,
            style: context.text.bodyLarge,
            onChanged: (_) => _changed(),
            decoration: InputDecoration(
              hintText: 'Write a line…',
              hintStyle: context.text.bodyLarge?.copyWith(color: c.textFaint),
              isDense: true,
              filled: true,
              fillColor: c.card,
              contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.md),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.md),
                borderSide: BorderSide(color: c.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.md),
                borderSide: BorderSide(color: c.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.md),
                borderSide: BorderSide(color: c.accent, width: 1.5),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Multi-select instrument chips.
class InstrumentChips extends StatelessWidget {
  const InstrumentChips({super.key, required this.selected, required this.onToggle});

  final Set<Instrument> selected;
  final ValueChanged<Instrument> onToggle;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: AppSpacing.sm,
    runSpacing: AppSpacing.sm,
    children: [
      for (final i in Instrument.values)
        ChoicePill(
          label: instrumentLabel[i]!,
          icon: selected.contains(i) ? Icons.check_rounded : null,
          selected: selected.contains(i),
          onTap: () => onToggle(i),
        ),
    ],
  );
}

/// "In my voice" switch. Without a voice recording it is off and disabled,
/// with a hint and a way to the voice test.
class OwnVoiceTile extends StatelessWidget {
  const OwnVoiceTile({
    super.key,
    required this.value,
    required this.available,
    required this.onChanged,
    required this.onTakeVoiceTest,
  });

  final bool value;
  final bool available;
  final ValueChanged<bool> onChanged;
  final VoidCallback onTakeVoiceTest;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.md, AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.record_voice_over_rounded, color: available ? c.accent : c.textFaint, size: 22),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('In my voice', style: context.text.titleMedium),
                    const SizedBox(height: 2),
                    Text(
                      available
                          ? 'The song is sung in your own voice.'
                          : 'Take the voice test first so we can sing it in your voice.',
                      style: context.text.bodySmall?.copyWith(color: c.textMuted),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(value: available && value, onChanged: available ? onChanged : null),
            ],
          ),
          if (!available)
            Padding(
              padding: const EdgeInsets.only(left: 34),
              child: TextButton(onPressed: onTakeVoiceTest, child: const Text('Take the voice test')),
            ),
        ],
      ),
    );
  }
}

/// What the lyrics were written from, above them: the thoughts and the chosen
/// options in one compact line; tap to read the whole idea.
class PromptSummary extends StatefulWidget {
  const PromptSummary({super.key, required this.thoughts, required this.options, this.initiallyOpen = false});

  final String thoughts;

  /// "Hindi", "Romantic", "Bollywood", "Duet"…
  final List<String> options;
  final bool initiallyOpen;

  @override
  State<PromptSummary> createState() => _PromptSummaryState();
}

class _PromptSummaryState extends State<PromptSummary> {
  late bool _open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final thoughts = widget.thoughts.trim();
    final options = widget.options.where((o) => o.isNotEmpty).join(' · ');
    return Semantics(
      button: true,
      expanded: _open,
      label: 'Your idea',
      child: Material(
        color: c.fill,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => setState(() => _open = !_open),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.sm, AppSpacing.sm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(Icons.chat_bubble_outline_rounded, size: 16, color: c.textMuted),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        thoughts.isEmpty ? 'Your own words' : thoughts,
                        maxLines: _open ? null : 1,
                        overflow: _open ? null : TextOverflow.ellipsis,
                        style: context.text.bodyMedium?.copyWith(fontStyle: FontStyle.italic),
                      ),
                      if (options.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(options, style: context.text.bodySmall?.copyWith(color: c.textMuted)),
                      ],
                    ],
                  ),
                ),
                Icon(_open ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 20, color: c.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
