import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/core.dart';
import '../../state/app_store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'lyrics_editor_screen.dart';

const _examples = [
  'Missing my best friend who moved to another city',
  'Late-night drives with you and old songs on the radio',
  'Monsoon evening, chai, and the first time we met',
  'Finally believing in myself after a hard year',
];

const _aiSteps = [
  'Reading your thoughts…',
  'Writing lyrics…',
  'Assigning Male / Female parts…',
  'Fitting it to your voice…',
];

const _languageLabel = {
  Language.english: 'English',
  Language.hindi: 'Hindi',
  Language.hinglish: 'Hinglish',
  Language.punjabi: 'Punjabi',
};

/// Create tab: thoughts + mood/genre/rhythm/feel/language/tempo/duet → AI draft → lyrics editor.
class CreateScreen extends StatefulWidget {
  const CreateScreen({super.key});

  @override
  State<CreateScreen> createState() => _CreateScreenState();
}

class _CreateScreenState extends State<CreateScreen> {
  final _thoughts = TextEditingController();
  final _focus = FocusNode();
  Mood _mood = Mood.romantic;
  Genre _genre = Genre.pop;
  Language _language = Language.english;
  Tempo _tempo = Tempo.medium;
  Rhythm _rhythm = Rhythm.auto;
  bool _light = false;
  bool _duet = true;
  bool _busy = false;
  int _step = 0;

  /// Idempotency-Key for `POST /api/songs/draft`: one per submitted input, so
  /// "Try again" can't create a second song. New inputs get a new key.
  ({String input, String key})? _draftKey;

  @override
  void initState() {
    super.initState();
    _thoughts.addListener(() => setState(() {}));
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _thoughts.dispose();
    _focus.dispose();
    super.dispose();
  }

  bool get _canGenerate => _thoughts.text.trim().length >= 8 && !_busy;

  void _reset() {
    _thoughts.clear();
    _mood = Mood.romantic;
    _genre = Genre.pop;
    _language = Language.english;
    _tempo = Tempo.medium;
    _rhythm = Rhythm.auto;
    _light = false;
    _duet = true;
  }

  Future<void> _generate() async {
    final store = AppScope.read(context);
    _focus.unfocus();
    if (!store.canCreateSong) {
      _showOutOfCredits();
      return;
    }
    final input = CreateSongInput(
      thoughts: _thoughts.text.trim(),
      mood: _mood,
      genre: _genre,
      language: _language,
      isDuet: _duet,
      tempo: _tempo,
      rhythm: _rhythm,
      light: _light,
    );
    final sig = jsonEncode({...input.toJson(), 'voiceProfile': store.profile?.toJson()});
    if (_draftKey?.input != sig) _draftKey = (input: sig, key: newIdempotencyKey());
    setState(() {
      _busy = true;
      _step = 0;
    });
    // Cycle the overlay steps while the AI writes the draft.
    final ticker = Timer.periodic(const Duration(milliseconds: 1100), (_) {
      if (!mounted || _step >= _aiSteps.length - 1) return;
      HapticFeedback.selectionClick();
      setState(() => _step++);
    });
    Song draft;
    try {
      draft = await store.createDraft(input, idempotencyKey: _draftKey!.key); // POST /api/songs/draft
    } on ApiException catch (e) {
      ticker.cancel();
      if (!mounted) return;
      setState(() => _busy = false);
      if (e.isOutOfCredits) {
        _showOutOfCredits(e.userMessage);
      } else {
        _showDraftError(e);
      }
      return;
    }
    ticker.cancel();
    if (!mounted) return;
    HapticFeedback.heavyImpact();
    setState(() {
      _busy = false;
      _draftKey = null;
      _reset();
    });
    pushPage(context, LyricsEditorScreen(songId: draft.id));
  }

  /// `ai_refused` messages are shown as the server wrote them.
  void _showDraftError(ApiException e) {
    HapticFeedback.heavyImpact();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e.code == 'ai_refused' ? "Let's try a different idea" : "Couldn't write your song"),
        content: Text(e.userMessage),
        actions: [
          if (e.code != 'ai_refused' && e.code != 'validation_error')
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                _generate();
              },
              child: const Text('Try again'),
            ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
        ],
      ),
    );
  }

  /// Only reachable while billing is on: the server refused (402) or the
  /// account says today's free songs are used up. No upgrade offer: payments
  /// aren't live yet.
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

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = AppScope.of(context);
    // Credits and plan only show while billing is on (otherwise SongMate is free).
    final billing = store.billingEnabled ? store.billing : null;
    final tooShort = _thoughts.text.trim().length < 8;
    return Stack(
      children: [
        ColoredBox(
          color: c.bg,
          child: GestureDetector(
            onTap: () => _focus.unfocus(),
            behavior: HitTestBehavior.translucent,
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.xl,
                AppSpacing.lg,
                96 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                PageHeader(
                  title: "What's on your mind?",
                  subtitle:
                      "A feeling, a memory, a story. Write it the way you'd tell a friend, and we'll turn it into a song.",
                  action: billing == null
                      ? null
                      : AppBadge(
                          billing.unlimited
                              ? 'Pro · unlimited'
                              : '${billing.songCredits} free ${billing.songCredits == 1 ? 'song' : 'songs'} left',
                          color: c.accent2,
                        ),
                ),

                // Thoughts.
                AppCard(
                  padding: EdgeInsets.zero,
                  borderColor: _focus.hasFocus ? c.borderStrong : null,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: _thoughts,
                        focusNode: _focus,
                        minLines: 4,
                        maxLines: 7,
                        maxLength: 400,
                        buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
                        textCapitalization: TextCapitalization.sentences,
                        style: displayStyle(fontSize: 19, fontWeight: FontWeight.w500, color: c.text, height: 1.4),
                        onTap: () => setState(() {}),
                        decoration: InputDecoration(
                          hintText: "e.g. We met on a rainy evening in Mumbai and I can't stop thinking about it…",
                          hintStyle: displayStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w500,
                            color: c.textFaint,
                            height: 1.4,
                          ),
                          filled: false,
                          contentPadding: const EdgeInsets.fromLTRB(
                            AppSpacing.lg,
                            AppSpacing.lg,
                            AppSpacing.lg,
                            AppSpacing.md,
                          ),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                        decoration: BoxDecoration(
                          border: Border(top: BorderSide(color: c.border)),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: SizedBox(
                                height: 30,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  padding: const EdgeInsets.only(left: AppSpacing.lg),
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
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                              child: Text(
                                '${_thoughts.text.length}/400',
                                style: monoStyle(fontSize: 11.5, color: c.textFaint),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),

                // Mood.
                _Field(
                  label: 'Mood',
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final m in moods)
                        ChoicePill(
                          label: capitalize(m.name),
                          selected: _mood == m,
                          onTap: () => setState(() => _mood = m),
                        ),
                    ],
                  ),
                ),

                // Genre.
                _Field(
                  label: 'Genre',
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final g in genres)
                        ChoicePill(
                          label: genreLabel[g]!,
                          selected: _genre == g,
                          onTap: () => setState(() => _genre = g),
                        ),
                    ],
                  ),
                ),

                // Rhythm.
                _Field(
                  label: 'Rhythm',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final r in Rhythm.values)
                            ChoicePill(
                              label: rhythmLabel[r]!.$1,
                              selected: _rhythm == r,
                              onTap: () => setState(() => _rhythm = r),
                            ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        _rhythm == Rhythm.auto
                            ? (_genre.isGhazal ? 'Auto: a dadra or keherwa taal for ghazals' : 'Auto: fits the genre')
                            : '${rhythmLabel[_rhythm]!.$1}: ${rhythmLabel[_rhythm]!.$2}',
                        style: context.text.bodySmall?.copyWith(color: c.textFaint),
                      ),
                    ],
                  ),
                ),

                // Feel.
                _Field(
                  label: 'Feel',
                  child: SegmentedControl<bool>(
                    segments: const [
                      Segment(false, 'Full', caption: 'the whole band'),
                      Segment(true, 'Light & soft', caption: 'gentle, few instruments'),
                    ],
                    selected: _light,
                    onChanged: (v) => setState(() => _light = v),
                  ),
                ),

                // Language.
                _Field(
                  label: 'Language',
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final l in languages)
                        ChoicePill(
                          label: _languageLabel[l]!,
                          selected: _language == l,
                          onTap: () => setState(() => _language = l),
                        ),
                    ],
                  ),
                ),

                // Tempo.
                _Field(
                  label: 'Tempo',
                  child: SegmentedControl<Tempo>(
                    segments: [
                      for (final t in Tempo.values) Segment(t, capitalize(t.name), caption: '~${tempoBpm[t]} bpm'),
                    ],
                    selected: _tempo,
                    onChanged: (t) => setState(() => _tempo = t),
                  ),
                ),

                // Song type + generate (web: right-hand card).
                AppCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Song type', style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                            const SizedBox(height: AppSpacing.md),
                            Row(
                              children: [
                                Expanded(
                                  child: _TypeOption(
                                    selected: _duet,
                                    icon: Icons.people_outline_rounded,
                                    title: 'Duet',
                                    subtitle: 'Male + Female parts',
                                    onTap: () => setState(() => _duet = true),
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: _TypeOption(
                                    selected: !_duet,
                                    icon: Icons.person_outline_rounded,
                                    title: 'Solo',
                                    subtitle: 'One voice, all yours',
                                    onTap: () => setState(() => _duet = false),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: AppSpacing.md),
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 150),
                              child: _duet
                                  ? Row(
                                      key: const ValueKey('duet'),
                                      children: [
                                        for (final p in Part.values) ...[
                                          Container(
                                            width: 8,
                                            height: 8,
                                            decoration: BoxDecoration(color: c.part(p), shape: BoxShape.circle),
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            partLabel[p]!,
                                            style: context.text.bodySmall?.copyWith(color: c.textMuted),
                                          ),
                                          const SizedBox(width: AppSpacing.md),
                                        ],
                                        Expanded(
                                          child: Text(
                                            'You pick your part.',
                                            textAlign: TextAlign.right,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: context.text.bodySmall?.copyWith(color: c.textFaint),
                                          ),
                                        ),
                                      ],
                                    )
                                  : Text(
                                      'You sing every line; the AI plays the music under you.',
                                      key: const ValueKey('solo'),
                                      style: context.text.bodySmall?.copyWith(color: c.textMuted),
                                    ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        decoration: BoxDecoration(
                          border: Border(top: BorderSide(color: c.border)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              store.profile != null
                                  ? 'Your key will be fitted to your voice profile, so the melody sits in your comfortable range.'
                                  : 'Take the voice test from your profile so songs are written in your key.',
                              style: context.text.bodySmall?.copyWith(color: c.textMuted, height: 1.45),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            PrimaryButton(label: 'Write my song', onPressed: _canGenerate ? _generate : null),
                            if (tooShort || billing != null) ...[
                              const SizedBox(height: AppSpacing.sm),
                              Text(
                                tooShort
                                    ? 'Write at least a few words to start'
                                    : billing!.unlimited
                                    ? 'Unlimited songs on Pro'
                                    : billing.canCreateSong
                                    ? 'Uses ${billing.songCost} of your ${billing.songCredits} free songs'
                                    : "You've used today's free songs"
                                          '${billing.creditsResetAt != null ? ' · new ones ${formatResetTime(billing.creditsResetAt!)}' : ''}',
                                textAlign: TextAlign.center,
                                style: context.text.bodySmall?.copyWith(color: c.textFaint),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_busy)
          Positioned.fill(
            child: _WritingView(step: _step, thoughts: _thoughts.text.trim()),
          ),
      ],
    );
  }
}

/// Labelled form group (web `Field`): small semibold label, then the control.
class _Field extends StatelessWidget {
  const _Field({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.xl),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: AppSpacing.md),
        child,
      ],
    ),
  );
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

/// Duet / Solo option (web: accent border on card when selected, elevated
/// fill otherwise).
class _TypeOption extends StatelessWidget {
  const _TypeOption({
    required this.selected,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final bool selected;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Pressable(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: selected ? c.card : c.bgElevated,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: selected ? c.accent : c.border, width: selected ? 1.5 : 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 17, color: selected ? c.accent : c.textFaint),
                const SizedBox(width: 6),
                Text(title, style: context.text.titleMedium),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.text.bodySmall?.copyWith(color: c.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shown while the draft is written (web CreateScreen busy state): title,
/// the quoted thoughts, then a hairline step list.
class _WritingView extends StatelessWidget {
  const _WritingView({required this.step, required this.thoughts});

  final int step;
  final String thoughts;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final current = step.clamp(0, _aiSteps.length - 1);
    return ColoredBox(
      color: c.bg,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Writing your song', style: context.text.headlineSmall),
              const SizedBox(height: 4),
              Text(
                '“$thoughts”',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.bodyMedium?.copyWith(color: c.textMuted),
              ),
              const SizedBox(height: AppSpacing.xl),
              for (var i = 0; i < _aiSteps.length; i++)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(color: c.border),
                      bottom: i == _aiSteps.length - 1 ? BorderSide(color: c.border) : BorderSide.none,
                    ),
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 20,
                        height: 20,
                        child: i < current
                            ? Icon(Icons.check_rounded, size: 20, color: c.success)
                            : i == current
                            ? Padding(
                                padding: const EdgeInsets.all(2),
                                child: CircularProgressIndicator(strokeWidth: 2, color: c.accent),
                              )
                            : Container(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(color: c.borderStrong, width: 2),
                                ),
                              ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Text(
                          _aiSteps[i],
                          style: context.text.bodyMedium?.copyWith(color: i <= current ? c.text : c.textFaint),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
