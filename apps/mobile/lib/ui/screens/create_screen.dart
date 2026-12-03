import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/core.dart';
import '../../state/app_store.dart';
import '../../state/create_song_form.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/create_flow_widgets.dart';
import '../widgets/style_picker.dart';
import 'generating_screen.dart';
import 'voice_test_screen.dart';

const _examples = [
  'Missing my best friend who moved to another city',
  'Late-night drives with you and old songs on the radio',
  'Monsoon evening, chai, and the first time we met',
  'Finally believing in myself after a hard year',
];

/// The Create flow's steps, in order.
enum CreateStep { idea, pick, edit, style }

/// Create tab, one step at a time: the thought → the AI's lyric suggestions
/// to pick from → edit them (or write your own) → style, instruments and
/// "in my voice" → "Create song" (draft with those lyrics, then the
/// generating screen).
class CreateScreen extends StatefulWidget {
  const CreateScreen({super.key});

  /// How many lyric suggestions to ask for.
  static const suggestionCount = 4;

  @override
  State<CreateScreen> createState() => _CreateScreenState();
}

class _CreateScreenState extends State<CreateScreen> {
  final _form = CreateSongForm();
  final _thoughts = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  CreateStep _step = CreateStep.idea;

  // Suggestions.
  List<SongLyrics>? _suggestions;
  Object? _suggestError;
  bool _suggesting = false;
  int _page = 0;
  late PageController _pages = PageController(viewportFraction: 0.9);

  /// Lyrics as last seen in the editor (kept apart from the picked
  /// suggestion until "Next").
  SongLyrics? _editing;

  /// Bumped to give the editor fresh state (another suggestion, "write my own").
  int _editorGen = 0;

  bool _creating = false;

  /// Idempotency-Key for `POST /api/songs/draft`: one per submitted input, so
  /// "Try again" can't create a second song. New inputs get a new key.
  ({String input, String key})? _draftKey;

  @override
  void initState() {
    super.initState();
    _thoughts.addListener(() {
      if (_form.thoughts != _thoughts.text) setState(() => _form.thoughts = _thoughts.text);
    });
  }

  @override
  void dispose() {
    _thoughts.dispose();
    _focus.dispose();
    _scroll.dispose();
    _pages.dispose();
    super.dispose();
  }

  void _go(CreateStep step) {
    _focus.unfocus();
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _step = step);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  // ---------------------------------------------------------------- steps

  Future<void> _suggest() async {
    if (!_form.canSuggest || _suggesting) return;
    _go(CreateStep.pick);
    setState(() {
      _suggesting = true;
      _suggestError = null;
      _suggestions = null;
    });
    try {
      final list = await AppScope.read(context).suggestLyrics(
        thoughts: _form.thoughts.trim(),
        mood: _form.mood,
        genre: _form.genre,
        language: _form.language,
        isDuet: _form.isDuet,
        count: CreateScreen.suggestionCount,
      );
      if (!mounted) return;
      _pages.dispose();
      _pages = PageController(viewportFraction: 0.9);
      setState(() {
        _suggestions = list;
        _page = 0;
        _suggesting = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _suggestError = e;
        _suggesting = false;
      });
    }
  }

  void _useSuggestion(SongLyrics s) {
    HapticFeedback.selectionClick();
    _form.lyrics = s;
    _go(CreateStep.style);
  }

  void _editSuggestion(SongLyrics s) {
    setState(() {
      _editing = s;
      _editorGen++;
    });
    _go(CreateStep.edit);
  }

  void _writeOwn() {
    setState(() {
      _editing = const SongLyrics(title: '', lines: []);
      _editorGen++;
    });
    _go(CreateStep.edit);
  }

  void _editPicked() {
    setState(() {
      _editing = _form.lyrics;
      _editorGen++;
    });
    _go(CreateStep.edit);
  }

  void _finishEditing() {
    final l = _editing;
    if (lyricsProblem(l) != null) return;
    _form.lyrics = l;
    _go(CreateStep.style);
  }

  void _back() => _go(switch (_step) {
    CreateStep.idea || CreateStep.pick => CreateStep.idea,
    // Back from the editor: to the suggestions when there are some.
    CreateStep.edit => _suggestions == null ? CreateStep.idea : CreateStep.pick,
    CreateStep.style => _suggestions == null ? CreateStep.edit : CreateStep.pick,
  });

  Future<void> _create() async {
    final store = AppScope.read(context);
    if (!store.canCreateSong) {
      _showOutOfCredits();
      return;
    }
    if (lyricsProblem(_form.lyrics) != null) return;
    final input = _form.toInput(ownVoiceAllowed: store.hasVoiceRecording);
    final sig = jsonEncode({...input.toJson(), 'voiceProfile': store.profile?.toJson()});
    if (_draftKey?.input != sig) _draftKey = (input: sig, key: newIdempotencyKey());
    setState(() => _creating = true);
    Song draft;
    try {
      draft = await store.createDraft(input, idempotencyKey: _draftKey!.key); // POST /api/songs/draft
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _creating = false);
      if (e.isOutOfCredits) {
        _showOutOfCredits(e.userMessage);
      } else if (e.code == 'no_voice_recording') {
        _showNeedsVoiceTest();
      } else {
        _showDraftError(e);
      }
      return;
    }
    if (!mounted) return;
    HapticFeedback.heavyImpact();
    setState(() {
      _creating = false;
      _draftKey = null;
      _form.reset();
      _thoughts.clear();
      _suggestions = null;
      _editing = null;
      _step = CreateStep.idea;
    });
    pushPage(context, GeneratingScreen(songId: draft.id));
  }

  // ---------------------------------------------------------------- dialogs

  void _showDraftError(ApiException e) {
    HapticFeedback.heavyImpact();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e.code == 'ai_refused' ? "Let's try a different idea" : "Couldn't create your song"),
        content: Text(e.userMessage),
        actions: [
          if (e.code != 'ai_refused' && e.code != 'validation_error')
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                _create();
              },
              child: const Text('Try again'),
            ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
        ],
      ),
    );
  }

  void _showNeedsVoiceTest() {
    HapticFeedback.heavyImpact();
    setState(() => _form.ownVoice = false);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Your voice is needed first'),
        content: const Text('Take the voice test so the song can be sung in your voice. Or create it without.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Not now')),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _openVoiceTest();
            },
            child: const Text('Take the voice test'),
          ),
        ],
      ),
    );
  }

  void _openVoiceTest() => pushPage(context, const VoiceTestScreen());

  /// Only reachable while billing is on.
  void _showOutOfCredits([String? message]) {
    HapticFeedback.heavyImpact();
    final store = AppScope.read(context);
    final reset = store.billing?.creditsResetAt;
    showModalBottomSheet<void>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconBadge(Icons.hourglass_bottom_rounded, color: sheet.colors.accent3, size: 44),
              const SizedBox(height: AppSpacing.lg),
              Text("You've used today's free songs", style: sheet.text.headlineSmall),
              const SizedBox(height: 8),
              Text(
                reset != null
                    ? 'New ones arrive ${formatResetTime(reset)}. Your songs and practice are all still here.'
                    : message ?? 'New ones arrive tomorrow. Your songs and practice are all still here.',
                style: sheet.text.bodyMedium?.copyWith(color: sheet.colors.textMuted),
              ),
              const SizedBox(height: AppSpacing.xl),
              GhostButton(label: 'OK', onPressed: () => Navigator.of(sheet).pop()),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final (content, action) = switch (_step) {
      CreateStep.idea => _ideaStep(context),
      CreateStep.pick => _pickStep(context),
      CreateStep.edit => _editStep(context),
      CreateStep.style => _styleStep(context),
    };
    return ColoredBox(
      color: c.bg,
      child: GestureDetector(
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        behavior: HitTestBehavior.translucent,
        child: Column(
          children: [
            Expanded(
              child: _step == CreateStep.pick
                  ? Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.xl),
                      child: content,
                    )
                  : ListView(
                      key: ValueKey(_step),
                      controller: _scroll,
                      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.xl, AppSpacing.lg, AppSpacing.lg),
                      children: [content],
                    ),
            ),
            if (action != null)
              Padding(
                // Clear of the shell's bottom bar (the shell extends its body under it).
                padding: EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, 76 + bottom),
                child: action,
              ),
          ],
        ),
      ),
    );
  }

  (Widget, Widget?) _ideaStep(BuildContext context) {
    final c = context.colors;
    final store = AppScope.of(context);
    final billing = store.billingEnabled ? store.billing : null;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          eyebrow: 'Step 1 of 3',
          title: "What's on your mind?",
          subtitle: "A feeling, a memory, a story. Tell it like you'd tell a friend.",
          action: billing == null
              ? null
              : AppBadge(
                  billing.unlimited
                      ? 'Pro · unlimited'
                      : '${billing.songCredits} free ${billing.songCredits == 1 ? 'song' : 'songs'} left',
                  color: c.accent2,
                ),
        ),
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _thoughts,
                focusNode: _focus,
                minLines: 3,
                maxLines: 10,
                maxLength: LyricLimits.thoughtsMax,
                // Only near the limit, so a long story is never cut without the person seeing why.
                buildCounter: (_, {required currentLength, required isFocused, maxLength}) =>
                    currentLength > LyricLimits.thoughtsMax - 100 ? Text('$currentLength/$maxLength') : null,
                textCapitalization: TextCapitalization.sentences,
                style: displayStyle(fontSize: 19, fontWeight: FontWeight.w500, color: c.text, height: 1.4),
                decoration: InputDecoration(
                  hintText: "e.g. We met on a rainy evening in Mumbai and I can't stop thinking about it…",
                  hintStyle: displayStyle(fontSize: 19, fontWeight: FontWeight.w500, color: c.textFaint, height: 1.4),
                  filled: false,
                  contentPadding: const EdgeInsets.all(AppSpacing.lg),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
              ),
              SizedBox(
                height: 30,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                  itemCount: _examples.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, i) => _ExampleChip(
                    text: _examples[i],
                    onTap: () {
                      _thoughts.text = _examples[i];
                      _thoughts.selection = TextSelection.collapsed(offset: _examples[i].length);
                    },
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        const FieldLabel('Song type'),
        SegmentedControl<bool>(
          segments: const [
            Segment(true, 'Duet', icon: Icons.people_outline_rounded, caption: 'male + female'),
            Segment(false, 'Solo', icon: Icons.person_outline_rounded, caption: 'one voice'),
          ],
          selected: _form.isDuet,
          onChanged: (v) => setState(() => _form.isDuet = v),
        ),
        const SizedBox(height: AppSpacing.xl),
        const FieldLabel('Language'),
        PillRow<Language>(
          values: languages,
          label: (l) => languageLabel[l]!,
          selected: _form.language,
          onChanged: (l) => setState(() => _form.language = l),
        ),
        const SizedBox(height: AppSpacing.xl),
        const FieldLabel('Mood'),
        PillRow<Mood>(
          values: moods,
          label: (m) => capitalize(m.name),
          selected: _form.mood,
          onChanged: (m) => setState(() => _form.mood = m),
        ),
        const SizedBox(height: AppSpacing.xl),
        StylePicker(
          selected: _form.genre,
          mood: _form.mood,
          onChanged: (g) => setState(() => _form.genre = g),
        ),
        const SizedBox(height: AppSpacing.lg),
        Center(
          child: TextButton(onPressed: _writeOwn, child: const Text("I'll write my own lyrics")),
        ),
      ],
    );
    final action = PrimaryButton(
      label: 'Write lyrics for me',
      icon: Icons.auto_awesome_rounded,
      onPressed: _form.canSuggest ? _suggest : null,
    );
    return (content, action);
  }

  (Widget, Widget?) _pickStep(BuildContext context) {
    final list = _suggestions;
    final header = Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: StepHeader(
        step: 2,
        total: 3,
        title: 'Pick your lyrics',
        subtitle: list == null ? null : 'Swipe through ${list.length} takes on your idea.',
        onBack: _back,
      ),
    );
    if (_suggestError != null) {
      return (
        Column(
          children: [
            header,
            Expanded(
              child: ErrorView(error: _suggestError!, onRetry: _suggest, title: "Couldn't write lyrics"),
            ),
          ],
        ),
        GhostButton(label: 'Write my own instead', icon: Icons.edit_rounded, onPressed: _writeOwn),
      );
    }
    if (list == null || _suggesting) {
      return (
        Column(
          children: [
            header,
            const Expanded(child: LoadingView(label: 'Writing a few ideas for you…')),
          ],
        ),
        null,
      );
    }
    if (list.isEmpty) {
      return (
        Column(
          children: [
            header,
            Expanded(
              child: EmptyState(
                icon: Icons.lyrics_outlined,
                title: 'No lyrics this time',
                message: 'Try again, or write your own.',
                action: GhostButton(label: 'Try again', expand: false, onPressed: _suggest),
              ),
            ),
          ],
        ),
        GhostButton(label: 'Write my own', icon: Icons.edit_rounded, onPressed: _writeOwn),
      );
    }
    final page = _page.clamp(0, list.length - 1);
    final content = Column(
      children: [
        header,
        Expanded(
          child: PageView.builder(
            controller: _pages,
            itemCount: list.length,
            onPageChanged: (i) {
              HapticFeedback.selectionClick();
              setState(() => _page = i);
            },
            itemBuilder: (_, i) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: SuggestionCard(lyrics: list[i], isDuet: _form.isDuet, selected: i == page),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        PageDots(count: list.length, index: page),
        const SizedBox(height: AppSpacing.sm),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            TextButton.icon(
              onPressed: () => _editSuggestion(list[page]),
              icon: const Icon(Icons.edit_rounded, size: 18),
              label: const Text('Edit'),
            ),
            const SizedBox(width: AppSpacing.sm),
            TextButton.icon(
              onPressed: _suggest,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('New ideas'),
            ),
            const SizedBox(width: AppSpacing.sm),
            TextButton.icon(
              onPressed: _writeOwn,
              icon: const Icon(Icons.short_text_rounded, size: 18),
              label: const Text('Write my own'),
            ),
          ],
        ),
      ],
    );
    return (content, PrimaryButton(label: 'Use these lyrics', onPressed: () => _useSuggestion(list[page])));
  }

  (Widget, Widget?) _editStep(BuildContext context) {
    final c = context.colors;
    final problem = lyricsProblem(_editing);
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StepHeader(
          step: 2,
          total: 3,
          title: 'Your lyrics',
          subtitle: _form.isDuet
              ? 'Change any line. Tap Male / Female / Both to choose who sings it.'
              : 'Change any line, add more, or start from scratch.',
          onBack: _back,
        ),
        LyricLinesEditor(
          key: ValueKey(_editorGen),
          initial: _editing ?? const SongLyrics(title: '', lines: []),
          isDuet: _form.isDuet,
          onChanged: (l) => setState(() => _editing = l),
        ),
        if (problem != null) ...[
          const SizedBox(height: AppSpacing.md),
          Text(problem, style: context.text.bodySmall?.copyWith(color: c.textFaint)),
        ],
      ],
    );
    return (content, PrimaryButton(label: 'Next', onPressed: problem == null ? _finishEditing : null));
  }

  (Widget, Widget?) _styleStep(BuildContext context) {
    final c = context.colors;
    final store = AppScope.of(context);
    final lyrics = _form.lyrics;
    final canVoice = store.hasVoiceRecording;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StepHeader(step: 3, total: 3, title: 'How should it sound?', onBack: _back),
        if (lyrics != null) ...[
          AppCard(
            padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.sm, AppSpacing.sm),
            child: Row(
              children: [
                Icon(Icons.lyrics_outlined, color: c.textMuted, size: 20),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(lyrics.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleMedium),
                      Text(
                        '${lyrics.lines.where((l) => l.text.trim().isNotEmpty).length} lines · '
                        '${_form.isDuet ? 'Duet' : 'Solo'} · ${languageLabel[_form.language]}',
                        style: context.text.bodySmall?.copyWith(color: c.textMuted),
                      ),
                    ],
                  ),
                ),
                TextButton(onPressed: _editPicked, child: const Text('Edit')),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
        ],
        StylePicker(
          selected: _form.genre,
          mood: _form.mood,
          onChanged: (g) => setState(() => _form.genre = g),
        ),
        const SizedBox(height: AppSpacing.xl),
        FieldLabel(
          'Rhythm',
          hint: _form.rhythm == Rhythm.auto
              ? (_form.genre.isGhazal ? 'Auto: a dadra or keherwa taal' : 'Auto: fits the style')
              : rhythmLabel[_form.rhythm]!.$2,
        ),
        PillRow<Rhythm>(
          values: Rhythm.values,
          label: (r) => rhythmLabel[r]!.$1,
          selected: _form.rhythm,
          onChanged: (r) => setState(() => _form.rhythm = r),
        ),
        const SizedBox(height: AppSpacing.xl),
        const FieldLabel('Feel'),
        SegmentedControl<bool>(
          segments: const [
            Segment(false, 'Full', caption: 'the whole band'),
            Segment(true, 'Light & soft', caption: 'gentle, few instruments'),
          ],
          selected: _form.light,
          onChanged: (v) => setState(() => _form.light = v),
        ),
        const SizedBox(height: AppSpacing.xl),
        const FieldLabel('Tempo'),
        SegmentedControl<Tempo>(
          segments: [for (final t in Tempo.values) Segment(t, capitalize(t.name), caption: '~${tempoBpm[t]} bpm')],
          selected: _form.tempo,
          onChanged: (t) => setState(() => _form.tempo = t),
        ),
        const SizedBox(height: AppSpacing.xl),
        FieldLabel(
          'Instruments',
          hint: _form.instruments.isEmpty ? 'Optional: the style decides' : '${_form.instruments.length} picked',
        ),
        InstrumentChips(
          selected: _form.instruments,
          onToggle: (i) {
            if (!_form.toggleInstrument(i)) {
              ScaffoldMessenger.maybeOf(context)
                ?..hideCurrentSnackBar()
                ..showSnackBar(const SnackBar(content: Text('Up to ${LyricLimits.instrumentsMax} instruments')));
            }
            setState(() {});
          },
        ),
        const SizedBox(height: AppSpacing.xl),
        OwnVoiceTile(
          value: _form.ownVoice,
          available: canVoice,
          onChanged: (v) => setState(() => _form.ownVoice = v),
          onTakeVoiceTest: _openVoiceTest,
        ),
      ],
    );
    return (
      content,
      PrimaryButton(
        label: 'Create song',
        icon: Icons.music_note_rounded,
        busy: _creating,
        onPressed: lyricsProblem(lyrics) == null ? _create : null,
      ),
    );
  }
}

/// One-tap example prompt under the text box.
class _ExampleChip extends StatelessWidget {
  const _ExampleChip({required this.text, required this.onTap});

  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          border: Border.all(color: c.border),
        ),
        child: Text(
          text.length > 34 ? '${text.substring(0, 34)}…' : text,
          style: context.text.bodySmall?.copyWith(color: c.textMuted),
        ),
      ),
    );
  }
}
