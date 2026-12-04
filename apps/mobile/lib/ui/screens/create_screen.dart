import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/core.dart';
import '../../state/app_store.dart';
import '../../state/create_song_form.dart';
import '../../state/ideas_store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/create_flow_widgets.dart';
import '../widgets/ideas/earlier_lyrics.dart';
import '../widgets/ideas/idea_bar.dart';
import '../widgets/ideas/idea_input.dart';
import '../widgets/style_picker.dart';
import 'generating_screen.dart';
import 'idea_history_screen.dart';
import 'voice_test_screen.dart';

export '../../state/create_song_form.dart' show CreateStep;

const _examples = [
  'Missing my best friend who moved to another city',
  'Late-night drives with you and old songs on the radio',
  'Monsoon evening, chai, and the first time we met',
  'Finally believing in myself after a hard year',
];

/// Create tab, one step at a time: the thought → the AI's lyric suggestions
/// to pick from → edit them (or write your own) → style, instruments and
/// "in my voice" → "Create song" (draft with those lyrics, then the
/// generating screen).
///
/// The form lives in [AppStore.createIdea]: it is saved as an idea on every
/// change (on this device, and in the account when signed in), so leaving the
/// tab or the app keeps it, and earlier ideas open again from History.
class CreateScreen extends StatefulWidget {
  const CreateScreen({super.key});

  /// How many lyric suggestions to ask for.
  static const suggestionCount = 4;

  @override
  State<CreateScreen> createState() => _CreateScreenState();
}

class _CreateScreenState extends State<CreateScreen> with WidgetsBindingObserver {
  CreateIdea? _ideaOrNull;
  final _thoughts = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();

  /// The form wholesale replaced (another idea, a new one) since the screen last looked.
  int _generation = -1;

  // Suggestions.
  bool _asking = false;
  Object? _askError;

  /// Grows with every ask and every stop: an answer for an older ask is dropped.
  int _ask = 0;

  PageController? _pages;
  String _pagesFor = '';

  /// Bumped to give the editor fresh state (other lyrics, another idea).
  int _editorGen = 0;

  bool _dictating = false;
  bool _creating = false;

  CreateIdea get _idea => _ideaOrNull!;
  CreateSongForm get _form => _idea.form;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _thoughts.addListener(() {
      final idea = _ideaOrNull;
      if (idea != null && idea.form.thoughts != _thoughts.text) idea.setThoughts(_thoughts.text);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ideaOrNull != null) return;
    _ideaOrNull = AppScope.read(context).createIdea..addListener(_onIdea);
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back in the app: send what was written offline, fetch what changed elsewhere.
    if (state == AppLifecycleState.resumed) unawaited(AppScope.read(context).ideas.syncNow());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ideaOrNull?.removeListener(_onIdea);
    _thoughts.dispose();
    _focus.dispose();
    _scroll.dispose();
    _pages?.dispose();
    super.dispose();
  }

  void _onIdea() {
    if (!mounted) return;
    setState(_sync);
  }

  /// Brings the text box and the view in line with the form.
  void _sync() {
    if (_thoughts.text != _form.thoughts) {
      _thoughts.value = TextEditingValue(
        text: _form.thoughts,
        selection: TextSelection.collapsed(offset: _form.thoughts.length),
      );
    }
    if (_generation != _idea.generation) {
      _generation = _idea.generation;
      // Another idea: what was asked for the last one doesn't belong here.
      _ask++;
      _asking = false;
      _askError = null;
      _editorGen++;
      if (_scroll.hasClients) _scroll.jumpTo(0);
    }
  }

  void _patch(void Function(CreateSongForm f) change) => _idea.update(change);

  void _go(CreateStep step, [void Function(CreateSongForm f)? also]) {
    FocusManager.instance.primaryFocus?.unfocus();
    _patch((f) {
      f.step = step;
      also?.call(f);
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  // ---------------------------------------------------------------- steps

  void _stopAsking() {
    _ask++;
    if (_asking) setState(() => _asking = false);
  }

  Future<void> _suggest() async {
    if (!_form.canSuggest) return;
    _stopAsking();
    final ask = ++_ask;
    final generation = _idea.generation;
    final askedFor = _form.suggestKey;
    final f = _form;
    setState(() {
      _asking = true;
      _askError = null;
    });
    _go(CreateStep.pick);
    try {
      final list = await AppScope.read(context).suggestLyrics(
        thoughts: f.thoughts.trim(),
        mood: f.mood,
        genre: f.genre,
        language: f.language,
        isDuet: f.isDuet,
        count: CreateScreen.suggestionCount,
      );
      if (!mounted || ask != _ask || generation != _idea.generation) return;
      final fresh = [for (final l in list) Suggestion(id: newIdeaId(), lyrics: l)];
      _patch((f) {
        final old = f.suggestions ?? const <Suggestion>[];
        final suggestions = [...fresh, ...old.where((s) => s.edited)];
        final picked = f.picked;
        final gone = picked != null && picked != ownLyrics && !suggestions.any((s) => s.id == picked);
        f
          ..suggestions = suggestions
          ..older = [...old.where((s) => !s.edited), ...f.older]
          ..askedFor = askedFor
          ..shown = suggestions.isEmpty ? null : suggestions.first.id
          ..picked = gone ? null : picked;
      });
      setState(() => _asking = false);
    } catch (e) {
      if (!mounted || ask != _ask) return;
      setState(() {
        _askError = e;
        _asking = false;
      });
    }
  }

  /// From the idea: the same question goes back to its answers, a new one asks again.
  void _writeForMe() {
    if ((_form.suggestions?.isNotEmpty ?? false) && _form.askedFor == _form.suggestKey) {
      _go(CreateStep.pick);
    } else {
      _suggest();
    }
  }

  void _edit(String source) {
    _stopAsking();
    setState(() => _editorGen++);
    _go(CreateStep.edit, (f) => f.editing = source);
  }

  void _use(String source) {
    HapticFeedback.selectionClick();
    _go(CreateStep.style, (f) => f.picked = source);
  }

  void _back() {
    _stopAsking();
    setState(() => _askError = null);
    final f = _form;
    final hasSuggestions = f.suggestions?.isNotEmpty ?? false;
    if (f.step == CreateStep.style && f.picked == ownLyrics) {
      setState(() => _editorGen++);
      _go(CreateStep.edit, (f) => f.editing = ownLyrics);
    } else if (f.step == CreateStep.style || (f.step == CreateStep.edit && hasSuggestions)) {
      _go(CreateStep.pick);
    } else {
      _go(CreateStep.idea);
    }
  }

  void _startNew() {
    _stopAsking();
    setState(() => _askError = null);
    FocusManager.instance.primaryFocus?.unfocus();
    _idea.newIdea();
  }

  void _openHistory() {
    FocusManager.instance.primaryFocus?.unfocus();
    pushPage(context, const IdeaHistoryScreen());
  }

  /// Earlier lyrics go back among the suggestions.
  void _bringBack(Suggestion s) {
    _patch((f) {
      f
        ..suggestions = [s, ...?f.suggestions]
        ..older = f.older.where((o) => o.id != s.id).toList()
        ..shown = s.id;
    });
  }

  Future<void> _create() async {
    final store = AppScope.read(context);
    if (!store.canCreateSong) {
      _showOutOfCredits();
      return;
    }
    if (_creating || lyricsProblem(_form.lyrics) != null) return;
    final input = _form.toInput(ownVoiceAllowed: store.hasVoiceRecording);
    final sig = jsonEncode({...input.toJson(), 'voiceProfile': store.profile?.toJson()});
    final key = _idea.keyFor(sig);
    setState(() => _creating = true);
    Song draft;
    try {
      draft = await store.createDraft(input, idempotencyKey: key); // POST /api/songs/draft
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
    // The song was made from this idea: it stays in the history, and the next one starts empty.
    _idea
      ..markSong(draft.id)
      ..newIdea();
    if (!mounted) return;
    HapticFeedback.heavyImpact();
    setState(() => _creating = false);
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
    _patch((f) => f.ownVoice = false);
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
    // A step whose lyrics are gone (a suggestion replaced elsewhere) falls back to the idea.
    final step = switch (_form.step) {
      CreateStep.edit when _form.lyricsOf(_form.editing) == null => CreateStep.idea,
      CreateStep.style when _form.lyrics == null => CreateStep.idea,
      final s => s,
    };
    final (content, action) = switch (step) {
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
              child: step == CreateStep.pick
                  ? Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.xl),
                      child: content,
                    )
                  : ListView(
                      key: ValueKey(step),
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
    final thin = _form.thoughts.trim().isNotEmpty && !_form.canSuggest;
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
        IdeaBar(id: _idea.id, canStartNew: !_dictating, onNew: _startNew, onHistory: _openHistory),
        IdeaInput(
          controller: _thoughts,
          focusNode: _focus,
          onDictating: (on) {
            if (mounted && on != _dictating) setState(() => _dictating = on);
          },
        ),
        if (_form.thoughts.trim().isEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          SizedBox(
            height: 32,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              itemCount: _examples.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) => _ExampleChip(
                text: _examples[i],
                onTap: () {
                  _thoughts.value = TextEditingValue(
                    text: _examples[i],
                    selection: TextSelection.collapsed(offset: _examples[i].length),
                  );
                },
              ),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.xl),
        const FieldLabel('Song type'),
        SegmentedControl<bool>(
          segments: const [
            Segment(true, 'Duet', icon: Icons.people_outline_rounded, caption: 'male + female'),
            Segment(false, 'Solo', icon: Icons.person_outline_rounded, caption: 'one voice'),
          ],
          selected: _form.isDuet,
          onChanged: (v) => _patch((f) => f.isDuet = v),
        ),
        const SizedBox(height: AppSpacing.xl),
        FieldLabel('Language', hint: _form.languagePicked ? null : 'Picked from your idea'),
        PillRow<Language>(
          values: createLanguages,
          label: (l) => languageLabel[l]!,
          selected: _form.language,
          onChanged: (l) => _patch(
            (f) => f
              ..language = l
              ..languagePicked = true,
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        const FieldLabel('Mood'),
        PillRow<Mood>(
          values: moods,
          label: (m) => capitalize(m.name),
          selected: _form.mood,
          onChanged: (m) => _patch((f) => f.mood = m),
        ),
        const SizedBox(height: AppSpacing.xl),
        StylePicker(
          selected: _form.genre,
          mood: _form.mood,
          onChanged: (g) => _patch((f) => f.genre = g),
        ),
        const SizedBox(height: AppSpacing.lg),
        Center(
          child: TextButton(
            onPressed: _dictating ? null : () => _edit(ownLyrics),
            child: const Text("I'll write my own lyrics"),
          ),
        ),
      ],
    );
    final action = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (thin)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Text(
              'Tell us a little more (3+ characters).',
              textAlign: TextAlign.center,
              style: context.text.bodySmall?.copyWith(color: c.textMuted),
            ),
          ),
        PrimaryButton(
          label: 'Write lyrics for me',
          icon: Icons.auto_awesome_rounded,
          onPressed: _form.canSuggest && !_dictating ? _writeForMe : null,
        ),
      ],
    );
    return (content, action);
  }

  PageController _pagesFrom(List<Suggestion> list, int index) {
    final ids = list.map((s) => s.id).join(',');
    final pages = _pages;
    if (pages != null && ids == _pagesFor) return pages;
    _pagesFor = ids;
    _pages = PageController(viewportFraction: 0.9, initialPage: index);
    // The old one may still be attached during this frame.
    if (pages != null) WidgetsBinding.instance.addPostFrameCallback((_) => pages.dispose());
    return _pages!;
  }

  (Widget, Widget?) _pickStep(BuildContext context) {
    final list = _form.suggestions ?? const <Suggestion>[];
    final index = list.indexWhere((s) => s.id == _form.shown).clamp(0, list.isEmpty ? 0 : list.length - 1);
    final ready = !_asking && list.isNotEmpty;
    final header = Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: StepHeader(
        step: 2,
        total: 3,
        title: 'Pick your lyrics',
        subtitle: ready && list.length > 1 ? 'Swipe through ${list.length} takes on your idea.' : null,
        onBack: _back,
      ),
    );
    final err = _askError;
    final refused = err is ApiException && err.code == 'ai_refused';
    if (_asking) {
      return (
        Column(
          children: [
            header,
            const Expanded(
              child: LoadingView(label: 'Writing a few ideas for you…\nThis can take about a minute.'),
            ),
          ],
        ),
        null,
      );
    }
    if (!ready && err != null) {
      return (
        Column(
          children: [
            header,
            Expanded(
              child: ErrorView(
                error: err,
                onRetry: refused ? null : _suggest,
                title: refused ? "Let's try a different idea" : "Couldn't write lyrics",
              ),
            ),
            if (refused) TextButton(onPressed: _back, child: const Text('Change my idea')),
          ],
        ),
        GhostButton(label: 'Write my own instead', icon: Icons.edit_rounded, onPressed: () => _edit(ownLyrics)),
      );
    }
    if (!ready) {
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
        GhostButton(label: 'Write my own', icon: Icons.edit_rounded, onPressed: () => _edit(ownLyrics)),
      );
    }
    final shown = list[index];
    final pages = _pagesFrom(list, index);
    final content = Column(
      children: [
        header,
        // What these lyrics were written from, next to them.
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.md),
          child: PromptSummary(
            thoughts: _form.thoughts,
            options: [
              languageLabel[_form.language] ?? capitalize(_form.language.name),
              capitalize(_form.mood.name),
              genreLabel[_form.genre] ?? '',
              _form.isDuet ? 'Duet' : 'Solo',
            ],
          ),
        ),
        if (err != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.md),
            child: Notice(
              tone: NoticeTone.error,
              child: Row(
                children: [
                  Expanded(child: Text(errorText(err))),
                  if (!refused) TextButton(onPressed: _suggest, child: const Text('Try again')),
                ],
              ),
            ),
          ),
        Expanded(
          child: PageView.builder(
            key: ValueKey(_pagesFor),
            controller: pages,
            itemCount: list.length,
            onPageChanged: (i) {
              HapticFeedback.selectionClick();
              _patch((f) => f.shown = list[i].id);
            },
            itemBuilder: (_, i) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: SuggestionCard(lyrics: list[i].lyrics, isDuet: _form.isDuet, selected: i == index),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        PageDots(count: list.length, index: index),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: AppSpacing.sm,
          children: [
            TextButton.icon(
              onPressed: () => _edit(shown.id),
              icon: const Icon(Icons.edit_rounded, size: 18),
              label: const Text('Edit'),
            ),
            TextButton.icon(
              onPressed: _suggest,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('New ideas'),
            ),
            TextButton.icon(
              onPressed: () => _edit(ownLyrics),
              icon: const Icon(Icons.short_text_rounded, size: 18),
              label: const Text('Write my own'),
            ),
          ],
        ),
        EarlierLyricsButton(list: _form.older, isDuet: _form.isDuet, onPick: _bringBack),
      ],
    );
    return (content, PrimaryButton(label: 'Use these lyrics', onPressed: () => _use(shown.id)));
  }

  (Widget, Widget?) _editStep(BuildContext context) {
    final c = context.colors;
    final source = _form.editing!;
    final lyrics = _form.lyricsOf(source)!;
    final problem = lyricsProblem(lyrics);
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
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.lg),
          child: SaveNote(id: _idea.id),
        ),
        LyricLinesEditor(
          key: ValueKey('$source:$_editorGen'),
          initial: lyrics,
          isDuet: _form.isDuet,
          onChanged: (l) => _patch((f) => f.setLyrics(source, l)),
        ),
        if (problem != null) ...[
          const SizedBox(height: AppSpacing.md),
          Text(problem, style: context.text.bodySmall?.copyWith(color: c.textFaint)),
        ],
      ],
    );
    return (
      content,
      PrimaryButton(label: 'Next', onPressed: problem == null ? () => _go(CreateStep.style, (f) => f.picked = source) : null),
    );
  }

  (Widget, Widget?) _styleStep(BuildContext context) {
    final c = context.colors;
    final store = AppScope.of(context);
    final lyrics = _form.lyrics!;
    final canVoice = store.hasVoiceRecording;
    final title = lyrics.title.trim();
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StepHeader(step: 3, total: 3, title: 'How should it sound?', onBack: _creating ? null : _back),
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
                    Text(
                      title.isEmpty ? 'Untitled' : title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleMedium,
                    ),
                    Text(
                      '${lyrics.lines.where((l) => l.text.trim().isNotEmpty).length} lines · '
                      '${_form.isDuet ? 'Duet' : 'Solo'} · ${languageLabel[_form.language]}',
                      style: context.text.bodySmall?.copyWith(color: c.textMuted),
                    ),
                  ],
                ),
              ),
              TextButton(onPressed: _creating ? null : () => _edit(_form.picked!), child: const Text('Edit')),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        StylePicker(
          selected: _form.genre,
          mood: _form.mood,
          onChanged: (g) => _patch((f) => f.genre = g),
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
          onChanged: (r) => _patch((f) => f.rhythm = r),
        ),
        const SizedBox(height: AppSpacing.xl),
        const FieldLabel('Feel'),
        SegmentedControl<bool>(
          segments: const [
            Segment(false, 'Full', caption: 'the whole band'),
            Segment(true, 'Light & soft', caption: 'gentle, few instruments'),
          ],
          selected: _form.light,
          onChanged: (v) => _patch((f) => f.light = v),
        ),
        const SizedBox(height: AppSpacing.xl),
        const FieldLabel('Tempo'),
        SegmentedControl<Tempo>(
          segments: [for (final t in Tempo.values) Segment(t, capitalize(t.name), caption: '~${tempoBpm[t]} bpm')],
          selected: _form.tempo,
          onChanged: (t) => _patch((f) => f.tempo = t),
        ),
        const SizedBox(height: AppSpacing.xl),
        FieldLabel(
          'Instruments',
          hint: _form.instruments.length >= LyricLimits.instrumentsMax
              ? 'Up to ${LyricLimits.instrumentsMax} instruments'
              : _form.instruments.isEmpty
              ? 'Optional: the style decides'
              : '${_form.instruments.length} picked',
        ),
        InstrumentChips(
          selected: _form.instruments,
          onToggle: (i) {
            var added = true;
            _patch((f) => added = f.toggleInstrument(i));
            if (!added) {
              ScaffoldMessenger.maybeOf(context)
                ?..hideCurrentSnackBar()
                ..showSnackBar(const SnackBar(content: Text('Up to ${LyricLimits.instrumentsMax} instruments')));
            }
          },
        ),
        const SizedBox(height: AppSpacing.xl),
        OwnVoiceTile(
          value: _form.ownVoice,
          available: canVoice,
          onChanged: (v) => _patch((f) => f.ownVoice = v),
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
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.full),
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
