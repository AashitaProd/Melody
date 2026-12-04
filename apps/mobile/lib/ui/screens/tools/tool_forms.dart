import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../api/api_client.dart';
import '../../../core/core.dart';
import '../../../state/app_store.dart';
import '../../../state/tools_controller.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../../widgets/create_flow_widgets.dart';
import '../../widgets/style_picker.dart';
import '../../widgets/tools/tool_sound.dart';
import '../../widgets/tools/tool_widgets.dart';
import '../voice_test_screen.dart';

/// Reports the params to start with, or null while something is missing.
typedef ToolParamsCallback = void Function(Map<String, dynamic>? params);

/// What every form gets.
class ToolFormArgs {
  const ToolFormArgs({
    required this.picked,
    required this.choices,
    required this.info,
    required this.onParams,
    this.choicesLoading = false,
    this.choicesError,
    this.onRetryChoices,
  });

  final PickedSource picked;
  final SourceChoices choices;
  final ToolsInfo? info;
  final ToolParamsCallback onParams;
  final bool choicesLoading;
  final ApiException? choicesError;
  final VoidCallback? onRetryChoices;
}

/// The choices a tool offers (web `TOOL_FORMS`).
class ToolForm extends StatelessWidget {
  const ToolForm({super.key, required this.tool, required this.args});

  final ToolId tool;
  final ToolFormArgs args;

  @override
  Widget build(BuildContext context) => switch (tool) {
    ToolId.singer => _SingerForm(args),
    ToolId.stems => _StemsForm(args),
    ToolId.extend => _ExtendForm(args),
    ToolId.remix => _RemixForm(args),
    ToolId.replace => _ReplaceForm(args),
    ToolId.master => _MasterForm(args),
    ToolId.midi => _MidiForm(args),
    ToolId.song => _SongForm(args),
  };
}

/// Languages the server takes for a recording (LANGUAGES in packages/shared).
const toolLanguages = [
  'hindi',
  'hinglish',
  'english',
  'punjabi',
  'urdu',
  'bengali',
  'tamil',
  'telugu',
  'nepali',
  'spanish',
  'french',
];

String? _clean(String s) => s.trim().isEmpty ? null : s.trim();

abstract class _FormBase extends StatefulWidget {
  const _FormBase(this.args);
  final ToolFormArgs args;
}

abstract class _FormState<T extends _FormBase> extends State<T> {
  ToolFormArgs get args => widget.args;
  PickedSource get picked => widget.args.picked;

  /// The params now, or null while something is missing.
  Map<String, dynamic>? get params;

  String? _last;

  /// Style and language, for a recording we know nothing about. A song brings its own.
  Genre unknownGenre = Genre.pop;
  String unknownLanguage = 'hindi';
  bool get known => picked.song != null;
  Map<String, dynamic> get unknownParams =>
      known ? const {} : {'genre': unknownGenre.name, 'language': unknownLanguage};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) report();
    });
  }

  void report() {
    final p = params;
    final now = jsonEncode(p);
    if (now == _last) return;
    _last = now;
    args.onParams(p);
  }

  /// setState, then tells the page the new params.
  void change(VoidCallback fn) {
    setState(fn);
    report();
  }

  List<Widget> unknownFields() => known
      ? const []
      : [
          StylePicker(
            selected: unknownGenre,
            mood: Mood.happy,
            tab: null,
            onChanged: (g) => change(() => unknownGenre = g),
          ),
          const SizedBox(height: AppSpacing.xl),
          _LanguageField(value: unknownLanguage, onChanged: (l) => change(() => unknownLanguage = l)),
          const SizedBox(height: AppSpacing.xl),
        ];
}

// ---------------------------------------------------------------- fields

class _LanguageField extends StatelessWidget {
  const _LanguageField({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const FieldLabel('Language'),
      PillRow<String>(values: toolLanguages, label: capitalize, selected: value, onChanged: onChanged),
    ],
  );
}

/// A text field with a label, owning its controller.
class _Words extends StatefulWidget {
  const _Words({
    required this.label,
    required this.onChanged,
    this.hint,
    this.placeholder,
    this.lines = 5,
    this.maxLength = 4000,
  });

  final String label;
  final String? hint;
  final String? placeholder;
  final int lines;
  final int maxLength;
  final ValueChanged<String> onChanged;

  @override
  State<_Words> createState() => _WordsState();
}

class _WordsState extends State<_Words> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FieldLabel(widget.label, hint: widget.hint),
      TextField(
        controller: _controller,
        minLines: widget.lines,
        maxLines: math.max(widget.lines, 12),
        maxLength: widget.maxLength,
        buildCounter: (_, {required currentLength, required isFocused, maxLength}) =>
            currentLength > widget.maxLength - 100 ? Text('$currentLength/$maxLength') : null,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: widget.placeholder, hintMaxLines: 3),
        onChanged: widget.onChanged,
      ),
    ],
  );
}

/// One line of text (title, "how should it sound").
class _Line extends StatefulWidget {
  const _Line({
    required this.label,
    required this.onChanged,
    this.hint,
    this.placeholder,
    this.maxLength = 300,
    this.initial = '',
  });

  final String label;
  final String? hint;
  final String? placeholder;
  final int maxLength;
  final String initial;
  final ValueChanged<String> onChanged;

  @override
  State<_Line> createState() => _LineState();
}

class _LineState extends State<_Line> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FieldLabel(widget.label, hint: widget.hint),
      TextField(
        controller: _controller,
        maxLength: widget.maxLength,
        buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: widget.placeholder),
        onChanged: widget.onChanged,
      ),
    ],
  );
}

Widget _wish(ValueChanged<String> onChanged) => _Line(
  label: 'How should it sound?',
  hint: 'Optional',
  placeholder: 'e.g. soft piano, rainy night',
  onChanged: onChanged,
);

/// A label and a switch on one row.
class _Toggle extends StatelessWidget {
  const _Toggle({required this.label, required this.value, required this.onChanged});

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Row(
      children: [
        Expanded(child: Text(label, style: context.text.titleMedium)),
        Switch.adaptive(value: value, onChanged: onChanged),
      ],
    ),
  );
}

const _gap = SizedBox(height: AppSpacing.xl);

// ---------------------------------------------------------------- change singer

class _SingerForm extends _FormBase {
  const _SingerForm(super.args);
  @override
  State<_SingerForm> createState() => _SingerFormState();
}

class _SingerFormState extends _FormState<_SingerForm> {
  String _voice = '';
  int _semitones = 0;

  @override
  Map<String, dynamic>? get params => _voice.isEmpty ? null : {'voice': _voice, 'semitones': _semitones};

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final own = AppScope.of(context).hasVoiceRecording;
    final voices = args.info?.voices ?? const <AiVoiceChoice>[];
    final steps = _semitones.abs();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const FieldLabel('New singer', hint: 'AI voices, or your own'),
        if (own)
          ToolChoiceRow(
            on: _voice == 'mine',
            title: 'My voice',
            subtitle: 'From your voice test',
            onTap: () => change(() => _voice = 'mine'),
          ),
        for (final v in voices)
          ToolChoiceRow(
            on: _voice == v.id,
            title: v.name,
            subtitle: v.description.isEmpty ? null : v.description,
            onTap: () => change(() => _voice = v.id),
            trailing: v.url.isEmpty
                ? null
                : Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: ToolSampleButton(url: v.url, label: v.name),
                  ),
          ),
        if (!own && voices.isEmpty)
          Text('No voices to choose from right now.', style: context.text.bodyMedium?.copyWith(color: c.textMuted)),
        if (!own) ...[
          const SizedBox(height: AppSpacing.sm),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Want to hear it in your own voice? Take the voice test first.',
                    style: context.text.bodySmall?.copyWith(color: c.textMuted),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                GhostButton(
                  label: 'Voice test',
                  height: 36,
                  expand: false,
                  color: c.accent,
                  onPressed: () => pushPage(context, const VoiceTestScreen()),
                ),
              ],
            ),
          ),
        ],
        _gap,
        ToolSlider(
          label: 'Higher or lower',
          value: _semitones,
          min: -12,
          max: 12,
          text: _semitones == 0
              ? 'Fits the voice by itself'
              : '${_semitones > 0 ? '+' : '−'}$steps ${steps == 1 ? 'step' : 'steps'}',
          low: 'Lower',
          high: 'Higher',
          onChanged: (v) => change(() => _semitones = v),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- split

class _StemsForm extends _FormBase {
  const _StemsForm(super.args);
  @override
  State<_StemsForm> createState() => _StemsFormState();
}

class _StemsFormState extends _FormState<_StemsForm> {
  int _parts = 2;

  @override
  Map<String, dynamic>? get params => {'parts': _parts};

  @override
  Widget build(BuildContext context) {
    final four = args.info?.fourStems ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const FieldLabel('Parts'),
        ToolChoiceRow(
          on: _parts == 2,
          title: '2 parts',
          subtitle: 'Vocals and music',
          onTap: () => change(() => _parts = 2),
        ),
        ToolChoiceRow(
          on: _parts == 4,
          title: '4 parts',
          subtitle: four
              ? 'Vocals, drums, bass and the other instruments'
              : 'Vocals, drums, bass and the rest. Not available on this server yet.',
          enabled: four,
          onTap: () => change(() => _parts = 4),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- extend

class _ExtendForm extends _FormBase {
  const _ExtendForm(super.args);
  @override
  State<_ExtendForm> createState() => _ExtendFormState();
}

class _ExtendFormState extends _FormState<_ExtendForm> {
  int _seconds = 30;
  bool _early = false;
  late int _from = math.max(1, _total - 10);
  String _lyrics = '';
  String _prompt = '';

  int get _total => picked.durationMs ~/ 1000;

  @override
  Map<String, dynamic>? get params => {
    'seconds': _seconds,
    if (_early) 'fromMs': _from * 1000,
    'lyrics': ?_clean(_lyrics),
    'prompt': ?_clean(_prompt),
    ...unknownParams,
  };

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ToolSlider(
          label: 'How much longer',
          value: _seconds,
          min: 10,
          max: 120,
          step: 5,
          text: '$_seconds seconds',
          onChanged: (v) => change(() => _seconds = v),
        ),
        const SizedBox(height: AppSpacing.lg),
        _Toggle(label: 'Start before the end', value: _early, onChanged: (v) => change(() => _early = v)),
        if (_early) ...[
          const SizedBox(height: AppSpacing.md),
          ToolSlider(
            label: 'New music starts at',
            value: _from,
            min: 1,
            max: math.max(1, _total),
            text: formatMs(_from * 1000),
            onChanged: (v) => change(() => _from = v),
          ),
          Text('Everything after this point is replaced.', style: context.text.bodySmall?.copyWith(color: c.textMuted)),
        ],
        _gap,
        _Words(
          label: 'New words',
          hint: 'Optional',
          placeholder: 'One line per row. Leave empty for an ending without words.',
          onChanged: (v) => change(() => _lyrics = v),
        ),
        _gap,
        _wish((v) => change(() => _prompt = v)),
        _gap,
        ...unknownFields(),
      ],
    );
  }
}

// ---------------------------------------------------------------- remix

class _RemixForm extends _FormBase {
  const _RemixForm(super.args);
  @override
  State<_RemixForm> createState() => _RemixFormState();
}

class _RemixFormState extends _FormState<_RemixForm> {
  late Genre _genre = picked.song?.genre ?? Genre.pop;
  String _language = 'hindi';
  int _closeness = 60;
  String _lyrics = '';
  String _prompt = '';

  @override
  Map<String, dynamic>? get params => {
    'genre': _genre.name,
    'strength': _closeness / 100,
    'lyrics': ?_clean(_lyrics),
    'prompt': ?_clean(_prompt),
    if (!known) 'language': _language,
  };

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      StylePicker(
        selected: _genre,
        mood: picked.song?.mood ?? Mood.happy,
        tab: null,
        onChanged: (g) => change(() => _genre = g),
      ),
      _gap,
      ToolSlider(
        label: 'How close to the original',
        value: _closeness,
        min: 10,
        max: 100,
        step: 5,
        text: '$_closeness%',
        low: 'Freer',
        high: 'Closer',
        onChanged: (v) => change(() => _closeness = v),
      ),
      _gap,
      _wish((v) => change(() => _prompt = v)),
      _gap,
      if (!known) ...[_LanguageField(value: _language, onChanged: (l) => change(() => _language = l)), _gap],
      _Words(
        label: 'Words',
        hint: 'Optional',
        placeholder: known
            ? "Leave empty to keep the song's words."
            : 'The words that are sung, one line per row. Leave empty for music without singing.',
        onChanged: (v) => change(() => _lyrics = v),
      ),
    ],
  );
}

// ---------------------------------------------------------------- replace

const _minReplace = 3;
const _maxReplace = 120;

class _ReplaceForm extends _FormBase {
  const _ReplaceForm(super.args);
  @override
  State<_ReplaceForm> createState() => _ReplaceFormState();
}

class _ReplaceFormState extends _FormState<_ReplaceForm> {
  int get _total => picked.durationMs ~/ 1000;
  late int _start = math.min(10, math.max(0, _total - 13));
  late int _end = math.min(_total, _start + 10);
  String _lyrics = '';
  String _prompt = '';

  String? get _problem {
    final length = _end - _start;
    if (length < _minReplace) return 'Pick at least $_minReplace seconds.';
    if (length > _maxReplace) return 'Pick at most 2 minutes.';
    return null;
  }

  @override
  Map<String, dynamic>? get params => _problem != null
      ? null
      : {
          'startMs': _start * 1000,
          'endMs': _end * 1000,
          'lyrics': ?_clean(_lyrics),
          'prompt': ?_clean(_prompt),
          ...unknownParams,
        };

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final problem = _problem;
    final song = picked.source is ToolSongSource ? picked.song : null;
    final sung = [
      for (final l in song?.lines ?? const <LyricLine>[])
        if (l.startMs < _end * 1000 && l.endMs > _start * 1000) l.text,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ToolSlider(
          label: 'From',
          value: _start,
          min: 0,
          max: math.max(0, _total - _minReplace),
          text: formatMs(_start * 1000),
          onChanged: (v) => change(() => _start = v),
        ),
        const SizedBox(height: AppSpacing.md),
        ToolSlider(
          label: 'To',
          value: _end,
          min: math.min(_minReplace, _total),
          max: _total,
          text: formatMs(_end * 1000),
          onChanged: (v) => change(() => _end = v),
        ),
        const SizedBox(height: AppSpacing.md),
        if (problem != null)
          Notice(tone: NoticeTone.warn, child: Text(problem))
        else if (picked.url != null)
          ToolPartButton(url: picked.url!, startMs: _start * 1000, endMs: _end * 1000),
        if (sung.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Sung here now: ${sung.join(' / ')}',
            style: context.text.bodySmall?.copyWith(color: c.textMuted, height: 1.4),
          ),
        ],
        _gap,
        _Words(
          label: 'New words for this part',
          hint: 'Optional',
          lines: 3,
          placeholder: known
              ? 'Leave empty to keep the words and only make the music again.'
              : 'Leave empty for music without singing.',
          onChanged: (v) => change(() => _lyrics = v),
        ),
        _gap,
        _wish((v) => change(() => _prompt = v)),
        _gap,
        ...unknownFields(),
      ],
    );
  }
}

// ---------------------------------------------------------------- final polish

const _presetText = {
  'balanced': ('Balanced', 'Good for most songs'),
  'warm': ('Warm', 'Fuller and softer'),
  'bright': ('Bright', 'Clearer and more open'),
  'punchy': ('Punchy', 'Stronger beat, for dance and rock'),
  'vocal': ('Voice first', 'Brings the singing forward'),
};

const _loudnessText = {
  'streaming': ('Streaming', 'Spotify, YouTube'),
  'loud': ('Loud', 'Social media'),
  'club': ('Very loud', 'Parties'),
};

class _MasterForm extends _FormBase {
  const _MasterForm(super.args);
  @override
  State<_MasterForm> createState() => _MasterFormState();
}

class _MasterFormState extends _FormState<_MasterForm> {
  String _preset = 'balanced';
  String _loudness = 'streaming';
  bool _matching = false;
  PickedSource? _reference;

  @override
  Map<String, dynamic>? get params => _matching
      ? (_reference == null ? null : {'reference': _reference!.source.toJson()})
      : {'preset': _preset, 'loudness': _loudness};

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _Toggle(
        label: 'Make it sound like another song',
        value: _matching,
        onChanged: (v) => change(() => _matching = v),
      ),
      const SizedBox(height: AppSpacing.lg),
      if (_matching) ...[
        const FieldLabel('Song to match', hint: 'Its tone and loudness are followed'),
        ToolSourcePicker(
          choices: args.choices,
          value: _reference,
          loading: args.choicesLoading,
          error: args.choicesError,
          onRetry: args.onRetryChoices,
          onChanged: (s) => change(() => _reference = s),
        ),
      ] else ...[
        const FieldLabel('Sound'),
        for (final p in masterPresets)
          ToolChoiceRow(
            on: _preset == p,
            title: _presetText[p]!.$1,
            subtitle: _presetText[p]!.$2,
            onTap: () => change(() => _preset = p),
          ),
        _gap,
        FieldLabel('Loudness', hint: '${masterLoudness[_loudness]} LUFS'.replaceFirst('-', '−')),
        SegmentedControl<String>(
          segments: [
            for (final l in masterLoudness.keys) Segment(l, _loudnessText[l]!.$1, caption: _loudnessText[l]!.$2),
          ],
          selected: _loudness,
          onChanged: (l) => change(() => _loudness = l),
        ),
      ],
    ],
  );
}

// ---------------------------------------------------------------- notes

class _MidiForm extends _FormBase {
  const _MidiForm(super.args);
  @override
  State<_MidiForm> createState() => _MidiFormState();
}

class _MidiFormState extends _FormState<_MidiForm> {
  String _what = 'melody';

  @override
  Map<String, dynamic>? get params => {'what': _what};

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const FieldLabel('What to write down'),
      ToolChoiceRow(
        on: _what == 'melody',
        title: 'The sung melody',
        subtitle: 'One note at a time. Best for songs with singing.',
        onTap: () => change(() => _what = 'melody'),
      ),
      ToolChoiceRow(
        on: _what == 'notes',
        title: 'All notes',
        subtitle: 'Everything that is played and sung. Best for a single instrument.',
        onTap: () => change(() => _what = 'notes'),
      ),
    ],
  );
}

// ---------------------------------------------------------------- save as a song

class _SongForm extends _FormBase {
  const _SongForm(super.args);
  @override
  State<_SongForm> createState() => _SongFormState();
}

class _SongFormState extends _FormState<_SongForm> {
  late String _title = picked.name.length > 120 ? picked.name.substring(0, 120) : picked.name;
  String _lyrics = '';

  bool get _knownWords => picked.song?.lines.isNotEmpty ?? false;

  @override
  Map<String, dynamic>? get params => _title.trim().isNotEmpty && (_knownWords || _lyrics.trim().isNotEmpty)
      ? {'title': _title.trim(), 'lyrics': ?_clean(_lyrics), ...unknownParams}
      : null;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Line(label: 'Title', maxLength: 120, initial: _title, onChanged: (v) => change(() => _title = v)),
        _gap,
        _Words(
          label: 'Words',
          hint: _knownWords ? 'Optional' : null,
          lines: 8,
          maxLength: 8000,
          placeholder: _knownWords
              ? "Leave empty to keep the song's words, with what you added or replaced."
              : 'The words that are sung, one line per row.',
          onChanged: (v) => change(() => _lyrics = v),
        ),
        _gap,
        ...unknownFields(),
        Text(
          'This can take several minutes: the words are matched to the singing.',
          style: context.text.bodySmall?.copyWith(color: c.textMuted),
        ),
      ],
    );
  }
}
