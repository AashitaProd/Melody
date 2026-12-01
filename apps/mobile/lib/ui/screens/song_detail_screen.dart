import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/core.dart';
import '../../state/app_store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/create_song_tiles.dart';
import 'generating_screen.dart';
import 'lyrics_editor_screen.dart';
import 'sing_studio_screen.dart';
import 'take_review_screen.dart';

const _languageLabel = {
  Language.english: 'English',
  Language.hindi: 'Hindi',
  Language.hinglish: 'Hinglish',
  Language.punjabi: 'Punjabi',
};

/// Song page: cover, metadata, coloured lyrics, part picker, takes, start singing.
class SongDetailScreen extends StatefulWidget {
  const SongDetailScreen({super.key, required this.songId});
  final String songId;

  @override
  State<SongDetailScreen> createState() => _SongDetailScreenState();
}

class _SongDetailScreenState extends State<SongDetailScreen> {
  SingChoice? _choice;
  bool _loading = false;
  ApiException? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  /// `GET /api/songs/:id` for fresh status and audio URLs.
  Future<void> _refresh() async {
    if (!mounted) return;
    final store = AppScope.read(context);
    final cached = store.songById(widget.songId) != null;
    setState(() {
      _loading = !cached;
      _error = null;
    });
    try {
      await store.refreshSong(widget.songId);
    } on ApiException catch (e) {
      // With a cached copy on screen, a failed refresh is not worth a banner.
      if (mounted && !cached) setState(() => _error = e);
    }
    if (mounted) setState(() => _loading = false);
  }

  SingChoice _effectiveChoice(Song song, VoiceProfile? profile) {
    if (!song.isDuet) return SingChoice.solo;
    return _choice ?? suggestedChoice(profile);
  }

  Future<void> _confirmDelete(Song song) async {
    final danger = context.colors.danger;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Delete song?'),
        content: Text('“${song.title}” and all its takes will be deleted. This can\'t be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.of(d).pop(true),
            style: TextButton.styleFrom(foregroundColor: danger),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final store = AppScope.read(context);
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    try {
      await store.deleteSong(song.id); // DELETE /api/songs/:id
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.userMessage)));
      return;
    }
    HapticFeedback.mediumImpact();
    if (mounted) nav.pop();
    messenger.showSnackBar(SnackBar(content: Text('Deleted “${song.title}”')));
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final song = store.songById(widget.songId);
    final c = context.colors;
    if (song == null) {
      return Scaffold(
        backgroundColor: c.bg,
        appBar: AppBar(backgroundColor: c.bg, surfaceTintColor: Colors.transparent),
        body: _loading
            ? const LoadingView(label: 'Loading song…')
            : _error != null && !_error!.isNotFound
            ? ErrorView(error: _error!, onRetry: _refresh)
            : const Center(
                child: EmptyState(icon: Icons.music_off_rounded, title: 'Song not found', message: 'It may have been deleted.'),
              ),
      );
    }
    final choice = _effectiveChoice(song, store.profile);
    final takes = [...store.takesFor(song.id)]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final ready = song.status == SongStatus.ready;
    final meta = context.text.bodySmall?.copyWith(color: c.textMuted);
    final mono = monoStyle(fontSize: 12.5, color: c.textMuted);

    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        backgroundColor: c.bg,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        title: Text('Library', style: context.text.bodyMedium?.copyWith(color: c.textMuted)),
        titleSpacing: 0,
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_horiz_rounded),
            color: c.card,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
              side: BorderSide(color: c.border),
            ),
            onSelected: (v) {
              if (v == 'edit') pushPage(context, LyricsEditorScreen(songId: song.id));
              if (v == 'delete') _confirmDelete(song);
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'edit',
                child: ListTile(
                  leading: Icon(Icons.edit_outlined),
                  title: Text('Edit lyrics'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              PopupMenuItem(
                value: 'delete',
                child: ListTile(
                  leading: Icon(Icons.delete_outline_rounded, color: c.danger),
                  title: Text('Delete song', style: TextStyle(color: c.danger)),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.xl),
        children: [
          // Hero: cover, badges, title, thoughts, metadata.
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              SongCover(song: song, size: 104, radius: AppRadius.lg),
              const SizedBox(width: AppSpacing.lg),
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    song.isDuet
                        ? AppBadge('Duet', color: c.both, icon: Icons.people_outline_rounded)
                        : const AppBadge('Solo'),
                    StatusBadge(song.status),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(song.title, style: context.text.headlineMedium),
          if (song.thoughts.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '“${song.thoughts.trim()}”',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.text.bodyMedium?.copyWith(color: c.textMuted, height: 1.45),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: 16,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(capitalize(song.mood.name), style: meta),
              Text(genreLabel[song.genre]!, style: meta),
              Text(_languageLabel[song.language]!, style: meta),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.key_outlined, size: 14, color: c.textMuted),
                  const SizedBox(width: 4),
                  Text(song.key, style: mono),
                ],
              ),
              Text.rich(TextSpan(children: [TextSpan(text: '${song.bpm}', style: mono), const TextSpan(text: ' bpm')]), style: meta),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.schedule_rounded, size: 14, color: c.textMuted),
                  const SizedBox(width: 4),
                  Text(formatMs(song.durationMs), style: mono),
                ],
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xl),
          Divider(height: 1, color: c.border),
          const SizedBox(height: AppSpacing.xl),

          if (!ready) ...[
            Notice(
              tone: NoticeTone.warn,
              child: Text(
                song.status == SongStatus.draft
                    ? 'This song is still a draft. Finish the lyrics and create the music to sing it.'
                    : 'Music is still being generated.',
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
          ],

          if (ready) ...[
            _PartPicker(
              song: song,
              choice: choice,
              onChanged: (v) => setState(() => _choice = v),
            ),
            const SizedBox(height: AppSpacing.lg),
          ],

          _Lyrics(
            song: song,
            choice: ready ? choice : null,
            onEdit: () => pushPage(context, LyricsEditorScreen(songId: song.id)),
          ),

          if (takes.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.lg),
            _Takes(takes: takes),
          ],
        ],
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: c.bg,
          border: Border(top: BorderSide(color: c.border)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.md),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                switch (song.status) {
                  SongStatus.ready => PrimaryButton(
                    label: 'Start singing',
                    icon: Icons.mic_none_rounded,
                    onPressed: () => pushPage(context, SingStudioScreen(songId: song.id, choice: choice), fullscreen: true),
                  ),
                  SongStatus.draft => PrimaryButton(
                    label: 'Finish lyrics',
                    icon: Icons.edit_outlined,
                    onPressed: () => replacePage(context, LyricsEditorScreen(songId: song.id)),
                  ),
                  SongStatus.generating => PrimaryButton(
                    label: 'View progress',
                    icon: Icons.graphic_eq_rounded,
                    onPressed: () => replacePage(context, GeneratingScreen(songId: song.id)),
                  ),
                },
                if (ready) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.headphones_outlined, size: 14, color: c.textFaint),
                      const SizedBox(width: 6),
                      Text('Headphones recommended', style: context.text.bodySmall?.copyWith(color: c.textFaint)),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "I'll sing…" card: 2-column part options, then a one-line explainer.
class _PartPicker extends StatelessWidget {
  const _PartPicker({required this.song, required this.choice, required this.onChanged});

  final Song song;
  final SingChoice choice;
  final ValueChanged<SingChoice> onChanged;

  static const _titles = {
    SingChoice.male: 'Male',
    SingChoice.female: 'Female',
    SingChoice.both: 'Both',
    SingChoice.solo: 'Solo',
  };

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final options = song.isDuet ? SingChoice.values : const [SingChoice.solo];
    final mine = linesForChoice(song.lines, choice).length;
    final rows = <List<SingChoice>>[
      for (var i = 0; i < options.length; i += 2) options.sublist(i, (i + 2).clamp(0, options.length)),
    ];
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.lg + 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text("I'll sing…", style: context.text.titleLarge)),
              Text('$mine of ${song.lines.length} lines', style: monoStyle(fontSize: 12, color: c.textMuted)),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Semantics(
            label: 'Part to sing',
            child: Column(
              children: [
                for (var r = 0; r < rows.length; r++) ...[
                  if (r > 0) const SizedBox(height: AppSpacing.sm),
                  Row(
                    children: [
                      for (var i = 0; i < rows[r].length; i++) ...[
                        if (i > 0) const SizedBox(width: AppSpacing.sm),
                        Expanded(child: _option(context, rows[r][i])),
                      ],
                      if (rows[r].length == 1 && options.length > 1) ...[
                        const SizedBox(width: AppSpacing.sm),
                        const Expanded(child: SizedBox.shrink()),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text.rich(
            _explain(c, choice, song.isDuet),
            style: context.text.bodySmall?.copyWith(color: c.textMuted, height: 1.5),
          ),
        ],
      ),
    );
  }

  Widget _option(BuildContext context, SingChoice v) {
    final c = context.colors;
    final selected = v == choice;
    final count = linesForChoice(song.lines, v).length;
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      button: true,
      child: Pressable(
        onTap: () => onChanged(v),
        scale: 0.98,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.all(14),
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
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(color: choiceColor(v, c), shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 8),
                  Text(_titles[v]!, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                ],
              ),
              const SizedBox(height: 2),
              Text('$count lines', style: monoStyle(fontSize: 11.5, color: c.textMuted)),
            ],
          ),
        ),
      ),
    );
  }

  static TextSpan _explain(AppPalette p, SingChoice v, bool duet) {
    final w = FontWeight.w600;
    final blue = TextStyle(color: p.male, fontWeight: w);
    final pink = TextStyle(color: p.female, fontWeight: w);
    final purple = TextStyle(color: p.both, fontWeight: w);
    if (!duet) {
      return const TextSpan(text: 'Solo song. You sing every line while the AI plays the music under you.');
    }
    return switch (v) {
      SingChoice.male => TextSpan(children: [
        const TextSpan(text: 'The AI sings the '),
        TextSpan(text: 'female lines', style: pink),
        const TextSpan(text: '. You sing the '),
        TextSpan(text: 'male lines', style: blue),
        const TextSpan(text: ', and the '),
        TextSpan(text: 'both lines', style: purple),
        const TextSpan(text: ' together.'),
      ]),
      SingChoice.female => TextSpan(children: [
        const TextSpan(text: 'The AI sings the '),
        TextSpan(text: 'male lines', style: blue),
        const TextSpan(text: '. You sing the '),
        TextSpan(text: 'female lines', style: pink),
        const TextSpan(text: ', and the '),
        TextSpan(text: 'both lines', style: purple),
        const TextSpan(text: ' together.'),
      ]),
      SingChoice.both => TextSpan(children: [
        const TextSpan(text: 'The AI sings the '),
        TextSpan(text: 'male', style: blue),
        const TextSpan(text: ' and '),
        TextSpan(text: 'female', style: pink),
        const TextSpan(text: ' solo lines. You join in on the '),
        TextSpan(text: 'both lines', style: purple),
        const TextSpan(text: '.'),
      ]),
      SingChoice.solo => TextSpan(children: [
        const TextSpan(text: 'You sing '),
        TextSpan(text: 'every line', style: TextStyle(color: p.accent3, fontWeight: w)),
        const TextSpan(text: '. The AI only plays the music.'),
      ]),
    };
  }
}

/// Lyrics card: section labels, part dots, your lines in full text colour,
/// the AI's muted with a small bot icon.
class _Lyrics extends StatelessWidget {
  const _Lyrics({required this.song, required this.choice, required this.onEdit});

  final Song song;

  /// When set, the user's lines are emphasised and the AI's are muted.
  final SingChoice? choice;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final children = <Widget>[];
    SectionKind? last;
    for (final l in song.lines) {
      if (l.section != last) {
        last = l.section;
        children.add(Padding(
          padding: EdgeInsets.only(top: children.isEmpty ? 0 : AppSpacing.lg, bottom: 6),
          child: Text(
            sectionLabel[l.section]!,
            style: context.text.bodySmall?.copyWith(color: c.textFaint, fontWeight: FontWeight.w500),
          ),
        ));
      }
      final mine = choice == null || isUserLine(l.part, choice!);
      children.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 8,
              height: 8,
              margin: const EdgeInsets.only(right: 12, top: 8),
              decoration: BoxDecoration(color: c.part(l.part), shape: BoxShape.circle),
            ),
            Expanded(
              child: Text(
                l.text,
                style: context.text.bodyLarge?.copyWith(
                  fontSize: 17,
                  height: 1.35,
                  color: mine ? c.text : c.textMuted,
                  fontWeight: mine ? FontWeight.w500 : FontWeight.w400,
                ),
              ),
            ),
            if (choice != null && song.isDuet && !mine)
              Padding(
                padding: const EdgeInsets.only(left: 8, top: 4),
                child: Semantics(
                  label: 'AI sings this line',
                  child: Icon(Icons.smart_toy_outlined, size: 16, color: c.textFaint),
                ),
              ),
          ],
        ),
      ));
    }
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.lg + 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Lyrics', style: context.text.titleLarge)),
              TextButton.icon(
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('Edit'),
                style: TextButton.styleFrom(foregroundColor: c.textMuted, visualDensity: VisualDensity.compact),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          ...children,
        ],
      ),
    );
  }
}

/// "Your takes": a divided list with the mono score in its score colour.
class _Takes extends StatelessWidget {
  const _Takes({required this.takes});

  final List<Take> takes;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Your takes', style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: AppSpacing.sm),
          for (var i = 0; i < takes.length; i++)
            InkWell(
              onTap: () => pushPage(context, TakeReviewScreen(takeId: takes[i].id)),
              borderRadius: BorderRadius.circular(AppRadius.sm),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  border: i == 0 ? null : Border(top: BorderSide(color: c.border)),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 36,
                      child: Text(
                        takes[i].score?.overall.toString() ?? '–',
                        style: monoStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: takes[i].score == null ? c.textFaint : c.score(takes[i].score!.overall),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(choiceLabel[takes[i].choice]!, style: context.text.bodyMedium),
                          Text(
                            relativeDate(takes[i].createdAt),
                            style: context.text.bodySmall?.copyWith(color: c.textMuted),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.play_arrow_outlined, size: 18, color: c.textFaint),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
