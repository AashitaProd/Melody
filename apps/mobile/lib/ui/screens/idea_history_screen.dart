import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../api/api_client.dart' show Idea;
import '../../state/app_store.dart';
import '../../state/create_song_form.dart';
import '../tabs.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/create_flow_widgets.dart' show languageLabel;
import '../widgets/create_song_tiles.dart' show openSong;
import '../widgets/song_rows.dart' show ListGroup;
import 'history_screen.dart';
import 'song_detail_screen.dart';

/// One idea as the history shows it.
class _Entry {
  _Entry(this.idea) : form = CreateSongForm.parse(idea.form) {
    final lyrics = [
      ?form.own,
      ...?form.suggestions?.map((s) => s.lyrics),
      ...form.older.map((s) => s.lyrics),
    ];
    search = [
      form.thoughts,
      for (final l in lyrics) ...[l.title, ...l.lines.map((x) => x.text)],
    ].join('\n').toLowerCase();
  }

  final Idea idea;
  final CreateSongForm form;

  /// Lower case, with the lyrics.
  late final String search;

  String get title => ideaTitle(form);

  int get takes => (form.suggestions?.length ?? 0) + form.older.length + (form.own != null ? 1 : 0);
}

/// Everything written on the Create screen: search it, open it again, delete it.
class IdeaHistoryScreen extends StatefulWidget {
  const IdeaHistoryScreen({super.key});

  @override
  State<IdeaHistoryScreen> createState() => _IdeaHistoryScreenState();
}

class _IdeaHistoryScreenState extends State<IdeaHistoryScreen> {
  final _query = TextEditingController();
  List<Idea>? _builtFrom;
  List<_Entry> _entries = const [];

  @override
  void initState() {
    super.initState();
    // Not during the first build: refreshing notifies the Create screen too.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(AppScope.read(context).ideas.refresh());
    });
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  List<_Entry> _entriesOf(List<Idea> ideas) {
    if (!identical(ideas, _builtFrom)) {
      _builtFrom = ideas;
      _entries = [for (final i in ideas) _Entry(i)];
    }
    return _entries;
  }

  void _open(_Entry e) {
    final store = AppScope.read(context);
    if (!store.createIdea.openIdea(e.idea.id)) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text("This idea isn't here any more.")));
      return;
    }
    HapticFeedback.selectionClick();
    store.setTab(AppTab.create);
    Navigator.of(context).pop();
  }

  void _openSong(String songId) {
    final store = AppScope.read(context);
    final song = store.songById(songId);
    if (song != null) {
      openSong(context, song);
    } else {
      pushPage(context, SongDetailScreen(songId: songId));
    }
  }

  Future<void> _delete(_Entry e) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this idea?'),
        content: Text(
          "Its text and lyrics go too. This can't be undone.${e.idea.songId != null ? ' The song stays.' : ''}",
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: ctx.colors.danger),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    HapticFeedback.mediumImpact();
    AppScope.read(context).createIdea.removeIdea(e.idea.id);
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final c = context.colors;
    final bottomPad = AppSpacing.xxl + MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        backgroundColor: c.bg,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        actions: [
          // Every generation (prompt next to what came back), and what was archived.
          TextButton.icon(
            onPressed: () => pushPage(context, const HistoryScreen()),
            icon: const Icon(Icons.history_rounded, size: 20),
            label: const Text('History'),
          ),
          IconButton(
            tooltip: 'Archived',
            onPressed: () => pushPage(context, const HistoryScreen(archived: true)),
            icon: const Icon(Icons.archive_outlined),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([store.ideas, _query]),
        builder: (context, _) {
          final ideas = store.ideas;
          final entries = _entriesOf(ideas.ideas);
          final q = _query.text.trim().toLowerCase();
          final found = q.isEmpty ? entries : entries.where((e) => e.search.contains(q)).toList();
          return RefreshIndicator(
            color: c.accent,
            backgroundColor: c.card,
            onRefresh: ideas.refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(AppSpacing.xl, 0, AppSpacing.xl, bottomPad),
              children: [
                const PageHeader(
                  title: 'Your ideas',
                  subtitle: 'Everything you wrote, with its lyrics. Open one to go on.',
                ),
                if (!store.signedIn && entries.isNotEmpty) ...[
                  const Notice(child: Text('These ideas are only on this device. Sign in to keep them in your account.')),
                  const SizedBox(height: AppSpacing.lg),
                ],
                if (entries.isNotEmpty) ...[
                  _SearchField(controller: _query),
                  const SizedBox(height: AppSpacing.lg),
                ],
                ..._list(context, entries, found),
              ],
            ),
          );
        },
      ),
    );
  }

  List<Widget> _list(BuildContext context, List<_Entry> entries, List<_Entry> found) {
    final ideas = AppScope.of(context).ideas;
    if (entries.isEmpty) {
      if (!ideas.ready || ideas.loading) return [const LoadingView(label: 'Loading your ideas…', compact: true)];
      final error = ideas.error;
      if (error != null) {
        return [ErrorView(error: error, compact: true, title: "Couldn't load your ideas", onRetry: ideas.refresh)];
      }
      return [
        EmptyState(
          icon: Icons.history_rounded,
          title: 'No ideas yet',
          message: 'What you write on the Create screen is saved here.',
          action: PrimaryButton(
            label: 'Write an idea',
            icon: Icons.edit_rounded,
            expand: false,
            height: 44,
            onPressed: () {
              AppScope.read(context).setTab(AppTab.create);
              Navigator.of(context).pop();
            },
          ),
        ),
      ];
    }
    final error = ideas.error;
    return [
      if (error != null) ...[
        Notice(
          tone: NoticeTone.warn,
          child: Row(
            children: [
              Expanded(child: Text(errorText(error))),
              TextButton(onPressed: ideas.refresh, child: const Text('Try again')),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
      ],
      if (ideas.loading) ...[
        Text('Loading the ideas in your account…', style: context.text.bodySmall?.copyWith(color: context.colors.textMuted)),
        const SizedBox(height: AppSpacing.md),
      ],
      if (found.isEmpty)
        EmptyState(
          icon: Icons.search_off_rounded,
          title: 'Nothing found',
          message: 'No idea or lyrics with “${_query.text.trim()}”.',
        )
      else
        ListGroup(
          children: [
            for (final e in found)
              _IdeaRow(
                key: ValueKey(e.idea.id),
                entry: e,
                onOpen: () => _open(e),
                onSong: e.idea.songId == null ? null : () => _openSong(e.idea.songId!),
                onDelete: () => _delete(e),
              ),
          ],
        ),
    ];
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return TextField(
      controller: controller,
      textInputAction: TextInputAction.search,
      autocorrect: false,
      decoration: InputDecoration(
        hintText: 'Search ideas and lyrics',
        hintStyle: TextStyle(color: c.textFaint),
        prefixIcon: Icon(Icons.search_rounded, color: c.textMuted),
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear',
                icon: Icon(Icons.close_rounded, color: c.textMuted, size: 20),
                onPressed: controller.clear,
              ),
        filled: true,
        fillColor: c.fill,
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(UiRadius.card), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(UiRadius.card), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(UiRadius.card),
          borderSide: BorderSide(color: c.accent, width: 1.5),
        ),
      ),
    );
  }
}

class _IdeaRow extends StatelessWidget {
  const _IdeaRow({super.key, required this.entry, required this.onOpen, required this.onDelete, this.onSong});

  final _Entry entry;
  final VoidCallback onOpen;
  final VoidCallback onDelete;

  /// Opens the song made from it; null when none was.
  final VoidCallback? onSong;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final f = entry.form;
    final takes = entry.takes;
    final meta = [
      relativeDate(entry.idea.updatedAt),
      languageLabel[f.language] ?? capitalize(f.language.name),
      capitalize(f.mood.name),
      if (takes > 0) '$takes lyric${takes == 1 ? '' : 's'}',
    ].where((s) => s.isNotEmpty).join(' · ');
    return InkWell(
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.xs, AppSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(entry.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.titleMedium),
                    const SizedBox(height: 3),
                    Text(meta, style: context.text.bodySmall?.copyWith(color: c.textMuted)),
                    if (onSong != null) ...[
                      const SizedBox(height: 6),
                      AppBadge('Made a song', color: c.accent, icon: Icons.music_note_rounded),
                    ],
                  ],
                ),
              ),
            ),
            if (onSong != null)
              IconButton(
                tooltip: 'Open the song made from this',
                onPressed: onSong,
                icon: Icon(Icons.play_circle_outline_rounded, color: c.accent),
              ),
            IconButton(
              tooltip: 'Delete',
              onPressed: onDelete,
              icon: Icon(Icons.delete_outline_rounded, color: c.textFaint),
            ),
          ],
        ),
      ),
    );
  }
}
