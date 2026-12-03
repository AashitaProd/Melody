import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/core.dart';
import '../../state/app_store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/create_song_tiles.dart';
import '../widgets/song_rows.dart';
import '../widgets/version_picker.dart';
import 'generating_screen.dart';
import 'lyrics_editor_screen.dart';
import 'sing_studio_screen.dart';
import 'take_review_screen.dart';

const _languageLabel = {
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

/// Song page: cover, metadata, coloured lyrics, part picker, takes, start singing.
class SongDetailScreen extends StatefulWidget {
  const SongDetailScreen({super.key, required this.songId});
  final String songId;

  @override
  State<SongDetailScreen> createState() => _SongDetailScreenState();
}

class _SongDetailScreenState extends State<SongDetailScreen> {
  SingVersion? _version;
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

  /// The picked version, else the one for the user's voice (same rules as a
  /// found song: duet parts, or a solo in its own key or moved for the other voice).
  SingVersion _effectiveVersion(Song song, VoiceProfile? profile) => _version ?? defaultVersionFor(song, profile);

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
                child: EmptyState(
                  icon: Icons.music_off_rounded,
                  title: 'Song not found',
                  message: 'It may have been deleted.',
                ),
              ),
      );
    }
    final version = _effectiveVersion(song, store.profile);
    final choice = version.choice;
    final takes = [...store.takesFor(song.id)]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final ready = song.status == SongStatus.ready;
    final catalog = song.source == SongSource.catalog;
    final canEdit = !catalog;
    final width = MediaQuery.sizeOf(context).width;
    final coverSize = (width - 2 * AppSpacing.xxxl).clamp(160.0, 260.0);
    final meta = [
      if (!catalog) capitalize(song.mood.name),
      if (!catalog) _languageLabel[song.language]!,
      song.key,
      '${song.bpm} bpm',
      formatMs(song.durationMs),
    ].join(' · ');

    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        backgroundColor: c.bg,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_horiz_rounded),
            tooltip: 'More',
            onSelected: (v) {
              if (v == 'edit') pushPage(context, LyricsEditorScreen(songId: song.id));
              if (v == 'delete') _confirmDelete(song);
            },
            itemBuilder: (_) => [
              if (canEdit)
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
          const SizedBox(width: AppSpacing.xs),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.sm, AppSpacing.xl, AppSpacing.xxl),
        children: [
          // Hero: big centred cover, title, artist or style, a few labels.
          Center(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(UiRadius.card),
                boxShadow: [
                  BoxShadow(
                    color: c.shadowColor.withValues(alpha: c.isDark ? 0.5 : 0.14),
                    blurRadius: 30,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: SongCover(song: song, size: coverSize),
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          Text(song.title, textAlign: TextAlign.center, style: context.text.headlineMedium),
          const SizedBox(height: 4),
          Text(
            songSubtitle(song),
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.text.bodyLarge?.copyWith(color: c.accent, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            meta,
            textAlign: TextAlign.center,
            style: context.text.bodySmall?.copyWith(color: c.textMuted),
          ),
          if (song.isDuet || song.ownVoice || !ready) ...[
            const SizedBox(height: AppSpacing.md),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 6,
              runSpacing: 6,
              children: [
                if (song.isDuet) AppBadge('Duet', color: c.both, icon: Icons.people_outline_rounded),
                if (song.ownVoice) const OwnVoiceLabel(),
                if (!ready) StatusBadge(song.status),
              ],
            ),
          ],
          if (!catalog && song.thoughts.trim().isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              '“${song.thoughts.trim()}”',
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.text.bodyMedium?.copyWith(color: c.textMuted, height: 1.45),
            ),
          ],
          const SizedBox(height: AppSpacing.xl),

          if (!ready) ...[
            Notice(
              tone: NoticeTone.warn,
              child: Text(
                song.status == SongStatus.draft
                    ? catalog
                          ? 'This song is not ready yet.'
                          : 'This song is still a draft. Finish the lyrics and create the music to sing it.'
                    : catalog
                    ? 'The song is still being prepared.'
                    : 'Music is still being generated.',
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
          ],

          if (ready) ...[
            Text('Choose your version', style: context.text.headlineSmall),
            const SizedBox(height: AppSpacing.md),
            VersionPicker(
              versions: singVersionsFor(song),
              selected: version,
              onChanged: (v) {
                HapticFeedback.selectionClick();
                setState(() => _version = v);
              },
            ),
            const SizedBox(height: AppSpacing.xxl),
          ],

          _Lyrics(
            song: song,
            choice: ready ? choice : null,
            onEdit: canEdit ? () => pushPage(context, LyricsEditorScreen(songId: song.id)) : null,
          ),

          if (takes.isNotEmpty) ...[const SizedBox(height: AppSpacing.xxl), _Takes(takes: takes)],
        ],
      ),
      bottomNavigationBar: ColoredBox(
        color: c.bg,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.sm, AppSpacing.xl, AppSpacing.md),
            child: switch (song.status) {
              SongStatus.ready => PrimaryButton(
                label: 'Start singing',
                icon: Icons.mic_none_rounded,
                onPressed: () => pushPage(
                  context,
                  SingStudioScreen(songId: song.id, choice: choice, transpose: version.transpose),
                  fullscreen: true,
                ),
              ),
              SongStatus.draft when catalog => const SizedBox.shrink(),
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
          ),
        ),
      ),
    );
  }
}

/// Lyrics, without a card: section labels, part dots, your lines in full
/// text colour and the AI's muted with a small bot icon.
class _Lyrics extends StatelessWidget {
  const _Lyrics({required this.song, required this.choice, this.onEdit});

  final Song song;

  /// When set, the user's lines are emphasised and the AI's are muted.
  final SingChoice? choice;

  /// Null hides the Edit action (e.g. found songs keep their lyrics).
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final children = <Widget>[];
    SectionKind? last;
    for (final l in song.lines) {
      if (l.section != last) {
        last = l.section;
        children.add(
          Padding(
            padding: EdgeInsets.only(top: children.isEmpty ? 0 : AppSpacing.xl, bottom: AppSpacing.sm),
            child: Text(
              sectionLabel[l.section]!.toUpperCase(),
              style: context.text.labelSmall?.copyWith(
                color: c.textFaint,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.8,
              ),
            ),
          ),
        );
      }
      final mine = choice == null || isUserLine(l.part, choice!);
      children.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (song.isDuet)
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(right: 12, top: 9),
                  decoration: BoxDecoration(color: c.part(l.part), shape: BoxShape.circle),
                ),
              Expanded(
                child: Text(
                  l.text,
                  style: context.text.bodyLarge?.copyWith(
                    fontSize: 18,
                    height: 1.4,
                    color: mine ? c.text : c.textFaint,
                    fontWeight: mine ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
              if (choice != null && song.isDuet && !mine)
                Padding(
                  padding: const EdgeInsets.only(left: 8, top: 5),
                  child: Semantics(
                    label: 'AI sings this line',
                    child: Icon(Icons.smart_toy_outlined, size: 16, color: c.textFaint),
                  ),
                ),
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text('Lyrics', style: context.text.headlineSmall)),
            if (onEdit != null)
              TextButton(
                onPressed: onEdit,
                style: TextButton.styleFrom(foregroundColor: c.accent, visualDensity: VisualDensity.compact),
                child: const Text('Edit'),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (children.isEmpty)
          Text('No lyrics yet.', style: context.text.bodyMedium?.copyWith(color: c.textMuted))
        else
          ...children,
      ],
    );
  }
}

/// "Your takes": flat rows with the score in its colour, hairlines between.
class _Takes extends StatelessWidget {
  const _Takes({required this.takes});

  final List<Take> takes;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Your takes', style: context.text.headlineSmall),
        const SizedBox(height: AppSpacing.sm),
        for (var i = 0; i < takes.length; i++) ...[
          if (i > 0) Divider(height: 1, thickness: 0.5, indent: 48 + AppSpacing.md + 2, color: c.separator),
          TakeRow(
            take: takes[i],
            songTitle: choiceLabel[takes[i].choice]!,
            subtitle: relativeDate(takes[i].createdAt),
            onTap: () => pushPage(context, TakeReviewScreen(takeId: takes[i].id)),
          ),
        ],
      ],
    );
  }
}
