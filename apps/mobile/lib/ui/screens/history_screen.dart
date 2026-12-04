import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../api/api_client.dart';
import '../../core/core.dart';
import '../../state/app_store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/create_flow_widgets.dart' show languageLabel;
import '../widgets/create_song_tiles.dart' show openSong;
import 'auth_screen.dart';
import 'song_detail_screen.dart';

/// Which generations the history shows.
enum HistoryKind {
  all('All', null),
  songs('Songs', 'lyrics'),
  shayari('Shayari', 'shayari');

  const HistoryKind(this.label, this.wire);
  final String label;

  /// `kind` for `GET /api/history`; null: every kind.
  final String? wire;
}

/// Everything the AI wrote for you, newest first: what you asked for next to
/// what came back. Archived generations and songs have their own view, where
/// they can be brought back.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key, this.archived = false});

  /// Opens on the Archived view.
  final bool archived;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  late bool _archived = widget.archived;
  HistoryKind _kind = HistoryKind.all;

  List<Generation> _items = const [];
  List<Song> _songs = const [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  Object? _error;
  final Set<String> _open = {};

  /// Bumped on every new load, so a late answer for an old filter is dropped.
  int _run = 0;

  ApiClient get _api => AppScope.read(context).api;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_load());
    });
  }

  Future<void> _load() async {
    final run = ++_run;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final filter = _archived ? SongArchiveFilter.only : SongArchiveFilter.exclude;
      final results = await Future.wait([
        _api.history(kind: _kind.wire, archived: filter),
        if (_archived && _kind != HistoryKind.shayari) _api.archivedSongs() else Future.value(const <Song>[]),
      ]);
      if (!mounted || run != _run) return;
      final page = results[0] as List<Generation>;
      setState(() {
        _items = page;
        _songs = results[1] as List<Song>;
        _hasMore = page.length >= ApiClient.historyPageSize;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || run != _run) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _items.isEmpty) return;
    final run = _run;
    setState(() => _loadingMore = true);
    try {
      final page = await _api.history(
        kind: _kind.wire,
        archived: _archived ? SongArchiveFilter.only : SongArchiveFilter.exclude,
        before: _items.last.createdAt,
      );
      if (!mounted || run != _run) return;
      final seen = _items.map((g) => g.id).toSet();
      setState(() {
        _items = [..._items, ...page.where((g) => !seen.contains(g.id))];
        _hasMore = page.length >= ApiClient.historyPageSize;
      });
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _setView({bool? archived, HistoryKind? kind}) {
    setState(() {
      _archived = archived ?? _archived;
      _kind = kind ?? _kind;
      _items = const [];
      _songs = const [];
      _open.clear();
    });
    unawaited(_load());
  }

  /// Archives (or brings back) a generation; it leaves this view either way.
  Future<void> _archiveGeneration(Generation g, bool archived) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final at = _items.indexOf(g);
    setState(() => _items = _items.where((x) => x.id != g.id).toList());
    HapticFeedback.selectionClick();
    try {
      await _api.archiveGeneration(g.id, archived: archived);
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(archived ? 'Archived. Find it under Archived.' : 'Back in your history.'),
            action: SnackBarAction(
              label: 'Undo',
              onPressed: () async {
                try {
                  await _api.archiveGeneration(g.id, archived: !archived);
                  if (!mounted) return;
                  setState(() => _items = [..._items]..insert(at.clamp(0, _items.length), g));
                } catch (e) {
                  if (mounted) showError(context, e);
                }
              },
            ),
          ),
        );
    } catch (e) {
      if (!mounted) return;
      setState(() => _items = [..._items]..insert(at.clamp(0, _items.length), g));
      showError(context, e);
    }
  }

  Future<void> _unarchiveSong(Song s) async {
    final store = AppScope.read(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _songs = _songs.where((x) => x.id != s.id).toList());
    try {
      await _api.archiveSong(s.id, archived: false);
      unawaited(store.loadSongs(silent: true));
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('“${s.title}” is back in your library.')));
    } catch (e) {
      if (!mounted) return;
      setState(() => _songs = [s, ..._songs]);
      showError(context, e);
    }
  }

  void _openSong(String id) {
    final song = AppScope.read(context).songById(id);
    if (song != null) {
      openSong(context, song);
    } else {
      pushPage(context, SongDetailScreen(songId: id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final bottomPad = AppSpacing.xxl + MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(backgroundColor: c.bg, surfaceTintColor: Colors.transparent, scrolledUnderElevation: 0),
      body: RefreshIndicator(
        color: c.accent,
        backgroundColor: c.card,
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(AppSpacing.xl, 0, AppSpacing.xl, bottomPad),
          children: [
            PageHeader(
              title: _archived ? 'Archived' : 'History',
              subtitle: _archived
                  ? 'Songs and writing you put away. Bring any of them back.'
                  : 'Everything the AI wrote for you, next to what you asked for.',
            ),
            SegmentedControl<bool>(
              segments: const [
                Segment(false, 'History', icon: Icons.history_rounded),
                Segment(true, 'Archived', icon: Icons.archive_outlined),
              ],
              selected: _archived,
              onChanged: (v) => _setView(archived: v),
            ),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              children: [
                for (final k in HistoryKind.values)
                  ChoicePill(label: k.label, selected: _kind == k, onTap: () => _setView(kind: k)),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            ..._body(context),
          ],
        ),
      ),
    );
  }

  List<Widget> _body(BuildContext context) {
    final c = context.colors;
    if (_loading) return [const LoadingView(label: 'Loading your history…', compact: true)];
    final err = _error;
    if (err != null) {
      if (err is ApiException && err.code == 'sign_in_required') {
        return [
          EmptyState(
            icon: Icons.lock_outline_rounded,
            title: 'Sign in to see your history',
            message: 'Your history is kept in your account.',
            action: PrimaryButton(
              label: 'Sign in',
              expand: false,
              height: 44,
              onPressed: () => pushPage(context, const AuthScreen()),
            ),
          ),
        ];
      }
      if (err is ApiException && err.status == 404) {
        return [
          const EmptyState(
            icon: Icons.history_rounded,
            title: 'No history here yet',
            message: "This server doesn't keep a history yet.",
          ),
        ];
      }
      return [ErrorView(error: err, compact: true, title: "Couldn't load your history", onRetry: _load)];
    }
    if (_items.isEmpty && _songs.isEmpty) {
      return [
        EmptyState(
          icon: _archived ? Icons.archive_outlined : Icons.history_rounded,
          title: _archived ? 'Nothing archived' : 'Nothing here yet',
          message: _archived
              ? 'Archive a song from its picture page, or anything in your history, and it waits here.'
              : 'Lyrics the AI writes for you show up here, with what you asked for.',
        ),
      ];
    }
    return [
      if (_songs.isNotEmpty) ...[
        _Heading('Archived songs', count: _songs.length),
        for (final s in _songs)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: _ArchivedSongRow(song: s, onOpen: () => _openSong(s.id), onUnarchive: () => _unarchiveSong(s)),
          ),
        const SizedBox(height: AppSpacing.lg),
        if (_items.isNotEmpty) _Heading(_archived ? 'Archived writing' : 'Writing', count: _items.length),
      ],
      for (final g in _items)
        Padding(
          key: ValueKey(g.id),
          padding: const EdgeInsets.only(bottom: AppSpacing.md),
          child: GenerationCard(
            generation: g,
            open: _open.contains(g.id),
            onToggle: () => setState(() => _open.contains(g.id) ? _open.remove(g.id) : _open.add(g.id)),
            onArchive: () => _archiveGeneration(g, !_archived),
            archivedView: _archived,
            onSong: g.songId == null ? null : () => _openSong(g.songId!),
          ),
        ),
      if (_hasMore)
        Center(
          child: _loadingMore
              ? Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: c.accent)),
                )
              : GhostButton(label: 'Load more', expand: false, height: 44, onPressed: _loadMore),
        ),
    ];
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text, {required this.count});

  final String text;
  final int count;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: Text(
      '$text · $count',
      style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w600, color: context.colors.textMuted),
    ),
  );
}

class _ArchivedSongRow extends StatelessWidget {
  const _ArchivedSongRow({required this.song, required this.onOpen, required this.onUnarchive});

  final Song song;
  final VoidCallback onOpen;
  final VoidCallback onUnarchive;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: c.card,
      borderRadius: BorderRadius.circular(UiRadius.card),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.sm, AppSpacing.sm),
          child: Row(
            children: [
              SongCover(song: song, size: 44),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleMedium),
                    Text(relativeDate(song.createdAt), style: context.text.bodySmall?.copyWith(color: c.textMuted)),
                  ],
                ),
              ),
              TextButton(onPressed: onUnarchive, child: const Text('Unarchive')),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Hindi · Romantic · Bollywood · Duet" from a lyrics request, or the
/// theme, style and length of a shayari request.
String promptOptions(Generation g) {
  final p = g.prompt;
  String word(Object? v) => v is String && v.trim().isNotEmpty ? capitalize(v.trim().replaceAll(RegExp(r'[_-]+'), ' ')) : '';
  if (g.isShayari) {
    final lines = p['lines'];
    final pen = p['penName'];
    return [
      word(p['language']),
      word(p['theme']),
      word(p['style']),
      if (lines is num) '${lines.toInt()} lines',
      if (p['ghazal'] == true) 'Ghazal',
      if (pen is String && pen.trim().isNotEmpty) 'as ${pen.trim()}',
    ].where((s) => s.isNotEmpty).join(' · ');
  }
  final lang = Language.values.where((l) => l.toJson() == p['language']).firstOrNull;
  final genre = Genre.values.where((x) => x.toJson() == p['genre']).firstOrNull;
  final duet = p['isDuet'];
  return [
    lang != null ? (languageLabel[lang] ?? word(p['language'])) : word(p['language']),
    word(p['mood']),
    genre != null ? (genreLabel[genre] ?? word(p['genre'])) : word(p['genre']),
    if (duet is bool) duet ? 'Duet' : 'Solo',
  ].where((s) => s.isNotEmpty).join(' · ');
}

/// One generation: what was asked (always), and what came back (when open).
class GenerationCard extends StatelessWidget {
  const GenerationCard({
    super.key,
    required this.generation,
    required this.open,
    required this.onToggle,
    required this.onArchive,
    this.archivedView = false,
    this.onSong,
  });

  final Generation generation;
  final bool open;
  final VoidCallback onToggle;

  /// Archives it, or (in the Archived view) brings it back.
  final VoidCallback onArchive;
  final bool archivedView;
  final VoidCallback? onSong;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final g = generation;
    final texts = g.texts;
    final options = promptOptions(g);
    final muted = context.text.bodySmall?.copyWith(color: c.textMuted);
    final kind = g.isShayari ? 'Shayari' : 'Song lyrics';
    final what = g.isShayari ? 'take' : 'lyric';
    return Material(
      color: c.card,
      borderRadius: BorderRadius.circular(UiRadius.card),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.sm, AppSpacing.md),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            AppBadge(kind, color: g.isShayari ? c.accent2 : c.accent),
                            const SizedBox(width: AppSpacing.sm),
                            Flexible(
                              child: Text(
                                [
                                  relativeDate(g.createdAt),
                                  if (texts.isNotEmpty) '${texts.length} $what${texts.length == 1 ? '' : 's'}',
                                ].where((s) => s.isNotEmpty).join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: muted,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text('You asked', style: muted?.copyWith(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text(
                          g.thoughts.isEmpty ? '(no words)' : g.thoughts,
                          maxLines: open ? null : 2,
                          overflow: open ? null : TextOverflow.ellipsis,
                          style: context.text.bodyMedium?.copyWith(fontStyle: FontStyle.italic),
                        ),
                        if (options.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(options, style: muted),
                        ],
                        if (!open && texts.isNotEmpty) ...[
                          const SizedBox(height: AppSpacing.sm),
                          Text('You got', style: muted?.copyWith(fontWeight: FontWeight.w600)),
                          const SizedBox(height: 2),
                          Text(
                            texts.map((t) => t.title.isEmpty ? (t.lines.firstOrNull?.text ?? '') : t.title).join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.bodyMedium,
                          ),
                        ],
                      ],
                    ),
                  ),
                  Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: c.textMuted),
                ],
              ),
            ),
          ),
          if (open) ...[
            Divider(height: 1, color: c.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('You got', style: muted?.copyWith(fontWeight: FontWeight.w600)),
                  if (texts.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.xs),
                      child: Text('Nothing came back this time.', style: muted),
                    ),
                  for (final (i, t) in texts.indexed) ...[
                    SizedBox(height: i == 0 ? AppSpacing.sm : AppSpacing.lg),
                    Text(
                      t.title.isEmpty ? '${g.isShayari ? 'Take' : 'Lyrics'} ${i + 1}' : t.title,
                      style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    ..._lines(context, t),
                  ],
                ],
              ),
            ),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.sm, 0, AppSpacing.sm, AppSpacing.xs),
            child: Row(
              children: [
                if (onSong != null)
                  TextButton.icon(
                    onPressed: onSong,
                    icon: const Icon(Icons.music_note_rounded, size: 18),
                    label: const Text('Open song'),
                  ),
                const Spacer(),
                TextButton.icon(
                  onPressed: onArchive,
                  icon: Icon(archivedView ? Icons.unarchive_outlined : Icons.archive_outlined, size: 18),
                  label: Text(archivedView ? 'Unarchive' : 'Archive'),
                  style: TextButton.styleFrom(foregroundColor: c.textMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _lines(BuildContext context, GeneratedText t) {
    final c = context.colors;
    final out = <Widget>[];
    String? section;
    for (final l in t.lines) {
      if (l.section != null && l.section != section) {
        section = l.section;
        out.add(
          Padding(
            padding: EdgeInsets.only(top: out.isEmpty ? 0 : AppSpacing.sm, bottom: 2),
            child: Text(
              capitalize(section!.replaceAll(RegExp(r'[_-]+'), ' ')),
              style: context.text.labelMedium?.copyWith(color: c.accent, fontWeight: FontWeight.w600),
            ),
          ),
        );
      }
      out.add(Text(l.text, style: context.text.bodyMedium));
    }
    return out;
  }
}
