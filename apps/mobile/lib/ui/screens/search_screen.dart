import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/core.dart';
import '../../state/app_store.dart';
import '../theme.dart';
import '../widgets/catalog_widgets.dart';
import '../widgets/common.dart';
import '../widgets/create_song_tiles.dart' show openSong;
import '../widgets/song_rows.dart';
import 'catalog_song_screen.dart';
import 'take_review_screen.dart';

/// The Sing tab: one search over your own songs and all songs in any
/// language (where the server has song search on). Before typing: recent
/// searches, your songs and what you sang. Opening a song leads to picking a
/// part, then the studio.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  /// Wait after the last keystroke before searching.
  static const debounce = Duration(milliseconds: 400);

  /// Longest query sent to the server (web `MAX`).
  static const maxQueryLength = 120;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  Timer? _debounce;

  /// Bumped per search so a slow, older answer can't replace a newer one.
  int _seq = 0;
  String _query = '';
  List<CatalogHit>? _hits;
  bool _loading = false;
  Object? _error;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// What [text] asks the server for: '' when it's too short to search.
  static String _toQuery(String text) {
    var q = text.trim();
    if (q.length > SearchScreen.maxQueryLength) q = q.substring(0, SearchScreen.maxQueryLength);
    return q.length < 2 ? '' : q;
  }

  void _onChanged(String text) {
    _debounce?.cancel();
    if (_toQuery(text).isEmpty) {
      _seq++;
      setState(() {
        _query = '';
        _hits = null;
        _loading = false;
        _error = null;
      });
      return;
    }
    setState(() {}); // the clear button and your matching songs
    _debounce = Timer(SearchScreen.debounce, () => _search(text));
  }

  Future<void> _search(String text) async {
    _debounce?.cancel();
    final q = _toQuery(text);
    if (q.isEmpty) return;
    final seq = ++_seq;
    setState(() {
      _query = q;
      _loading = true;
      _error = null;
    });
    try {
      final hits = await AppScope.read(context).searchCatalog(q);
      if (!mounted || seq != _seq) return;
      setState(() {
        _hits = hits;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _error = e;
        _hits = null;
        _loading = false;
      });
    }
  }

  void _submit(String text) {
    final q = _toQuery(text);
    if (q.isNotEmpty) AppScope.read(context).addRecentSearch(q);
    unawaited(_search(text));
  }

  void _clear() {
    _controller.clear();
    _onChanged('');
    _focus.requestFocus();
  }

  void _pickRecent(String q) {
    _controller.value = TextEditingValue(
      text: q,
      selection: TextSelection.collapsed(offset: q.length),
    );
    AppScope.read(context).addRecentSearch(q);
    unawaited(_search(q));
  }

  /// Opening a song found while typing keeps that search in Recent searches.
  void _rememberTyped() {
    final q = _toQuery(_controller.text);
    if (q.isNotEmpty) AppScope.read(context).addRecentSearch(q);
  }

  void _openHit(CatalogHit hit) {
    _focus.unfocus();
    _rememberTyped();
    pushPage(context, CatalogSongScreen(hit: hit));
  }

  void _openSong(Song song) {
    _focus.unfocus();
    _rememberTyped();
    openSong(context, song);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = AppScope.of(context);
    final typed = _controller.text.trim();
    return ColoredBox(
      color: c.bg,
      child: GestureDetector(
        onTap: () => _focus.unfocus(),
        behavior: HitTestBehavior.translucent,
        child: RefreshIndicator(
          color: c.accent,
          backgroundColor: c.card,
          onRefresh: () => Future.wait([store.loadSongs(silent: true), store.loadTakes(silent: true)]),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.xl,
              AppSpacing.lg,
              96 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              const PageHeader(title: 'Sing a song', subtitle: 'Any song, in any language. Pick your part and sing.'),
              _SearchField(
                controller: _controller,
                focusNode: _focus,
                onChanged: _onChanged,
                onSubmitted: _submit,
                onClear: _clear,
              ),
              SizedBox(
                height: AppSpacing.xl,
                child: _loading && _hits != null
                    ? Align(
                        alignment: Alignment.topCenter,
                        child: Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.sm),
                          child: LinearProgressIndicator(minHeight: 2, color: c.accent, backgroundColor: c.border),
                        ),
                      )
                    : null,
              ),
              if (typed.isNotEmpty) ...[
                _YourSongs(text: typed, onOpen: _openSong),
                if (_query.isNotEmpty) _Section(title: 'All songs', child: _allSongs(context, store)),
              ] else ...[
                _RecentSearches(onPick: _pickRecent),
                _YourSongs(text: '', onOpen: _openSong),
                const _RecentlySung(),
              ],
              const SizedBox(height: AppSpacing.md),
              Text(
                'Private test: songs found come from YouTube.',
                textAlign: TextAlign.center,
                style: context.text.bodySmall?.copyWith(color: c.textFaint),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Search results from all songs, under your own matching songs.
  Widget _allSongs(BuildContext context, AppStore store) {
    final error = _error;
    if (error != null) {
      final unavailable = error is ApiException && error.code == 'catalog_unavailable';
      // 503: the server has no song search. Any other failure may pass.
      if (unavailable && error.status == 503) {
        return _Hint('Searching all songs isn’t on yet, so only your songs were searched for “$_query”.');
      }
      return ErrorView(
        error: error,
        compact: true,
        title: unavailable ? "Search isn't working right now" : null,
        onRetry: () => _search(_controller.text),
      );
    }
    final hits = _hits;
    if (hits == null) return const CatalogListSkeleton(label: 'Searching…');
    if (hits.isEmpty) return _Hint('Nothing found for “$_query”. Try another spelling or the singer’s name.');
    return CatalogList(
      hits: hits,
      imported: (h) => store.catalogSongFor(h.videoId)?.status == SongStatus.ready,
      onOpen: _openHit,
    );
  }
}

/// Your own songs: made with AI here, and the ones picked from search. A song
/// picked from search shows once (older servers made a copy per import try).
List<Song> _ownSongs(AppStore store) {
  final seen = <String>{};
  return [
    for (final s in store.songs)
      if (s.source != SongSource.catalog || s.catalog == null)
        s
      else if (seen.add(s.catalog!.videoId))
        store.catalogSongFor(s.catalog!.videoId)!,
  ];
}

/// Whether a song matches the words typed: title, artist or style, the
/// thought it came from, or its lyrics.
bool _matches(Song song, String text) {
  final words = text.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  if (words.isEmpty) return true;
  final hay = [song.title, songSubtitle(song), song.thoughts, ...song.lines.map((l) => l.text)].join(' ').toLowerCase();
  return words.every(hay.contains);
}

/// A titled block on Sing, with an optional count and action on the right.
class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child, this.count, this.action, this.onAction});

  final String title;
  final int? count;
  final String? action;
  final VoidCallback? onAction;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xxl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Semantics(header: true, child: Text(title, style: context.text.titleLarge)),
                      ),
                      if (count != null) ...[
                        const SizedBox(width: AppSpacing.sm),
                        Text('$count', style: monoStyle(fontSize: 15, color: c.textFaint)),
                      ],
                    ],
                  ),
                ),
                if (action != null)
                  TextButton(
                    onPressed: onAction,
                    style: TextButton.styleFrom(foregroundColor: c.accent, visualDensity: VisualDensity.compact),
                    child: Text(action!),
                  ),
              ],
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// A soft grey box with a line of muted text.
class _Hint extends StatelessWidget {
  const _Hint(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md + 2),
    decoration: BoxDecoration(color: context.colors.fill, borderRadius: BorderRadius.circular(UiRadius.card)),
    child: Text(text, style: context.text.bodyMedium?.copyWith(color: context.colors.textMuted)),
  );
}

/// The searches made here before, newest first (kept on this device).
class _RecentSearches extends StatelessWidget {
  const _RecentSearches({required this.onPick});
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final recent = store.recentSearches;
    if (recent.isEmpty) return const SizedBox.shrink();
    final c = context.colors;
    return _Section(
      title: 'Recent searches',
      action: 'Clear',
      onAction: store.clearRecentSearches,
      child: Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.sm,
        children: [
          for (final q in recent)
            Container(
              height: 44,
              decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(AppRadius.full)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    button: true,
                    label: 'Search for $q',
                    excludeSemantics: true,
                    child: InkWell(
                      onTap: () => onPick(q),
                      borderRadius: BorderRadius.circular(AppRadius.full),
                      child: Padding(
                        padding: const EdgeInsets.only(left: 14, right: 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.history_rounded, size: 17, color: c.textFaint),
                            const SizedBox(width: 6),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 200),
                              child: Text(
                                q,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Remove “$q”',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.close_rounded, size: 17, color: c.textFaint),
                    onPressed: () => store.removeRecentSearch(q),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

enum _Filter {
  all('All'),
  ai('Made with AI'),
  duets('Duets'),
  drafts('Drafts');

  const _Filter(this.label);
  final String label;

  bool match(Song s) => switch (this) {
    _Filter.all => true,
    _Filter.ai => s.source != SongSource.catalog,
    _Filter.duets => s.isDuet,
    _Filter.drafts => s.status != SongStatus.ready,
  };
}

/// Your songs: all of them with filters, or the ones matching what's typed.
class _YourSongs extends StatefulWidget {
  const _YourSongs({required this.text, required this.onOpen});

  /// What's typed; '' shows every song with the filters.
  final String text;
  final ValueChanged<Song> onOpen;

  @override
  State<_YourSongs> createState() => _YourSongsState();
}

class _YourSongsState extends State<_YourSongs> {
  static const _firstRows = 8;

  _Filter _filter = _Filter.all;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final mine = _ownSongs(store);
    final searching = widget.text.isNotEmpty;
    final shown = searching ? mine.where((s) => _matches(s, widget.text)).toList() : mine.where(_filter.match).toList();
    final rows = _all || searching ? shown : shown.take(_firstRows).toList();
    final known = store.songsRes.isReady || mine.isNotEmpty;

    if (searching && (shown.isEmpty || !known)) return const SizedBox.shrink();

    final Widget body;
    if (mine.isEmpty && store.songsRes.hasError) {
      body = ErrorView(
        error: store.songsRes.error!,
        compact: true,
        title: "Couldn't load your songs",
        onRetry: store.loadSongs,
      );
    } else if (mine.isEmpty && store.songsRes.isPending) {
      body = const LoadingView(label: 'Loading your songs…', compact: true);
    } else if (mine.isEmpty) {
      body = const _Hint('Search for a song above. The songs you pick show up here.');
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!searching) ...[
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              child: Row(
                children: [
                  for (final f in _Filter.values) ...[
                    _FilterChip(
                      label: f.label,
                      count: mine.where(f.match).length,
                      selected: _filter == f,
                      onTap: () => setState(() {
                        _filter = f;
                        _all = false;
                      }),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          if (shown.isEmpty)
            _Hint(switch (_filter) {
              _Filter.duets => 'No duets yet.',
              _Filter.drafts => 'No drafts.',
              _ => 'No songs made with AI yet.',
            })
          else
            ListGroup(
              dividerIndent: AppSpacing.md + 56 + AppSpacing.md + 2,
              children: [
                for (final s in rows)
                  Padding(
                    key: ValueKey(s.id),
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                    child: SongRow(song: s, onTap: () => widget.onOpen(s)),
                  ),
              ],
            ),
          if (rows.length < shown.length) ...[
            const SizedBox(height: AppSpacing.md),
            GhostButton(label: 'Show all ${shown.length}', height: 44, onPressed: () => setState(() => _all = true)),
          ],
        ],
      );
    }
    return _Section(title: 'Your songs', count: known && mine.isNotEmpty ? shown.length : null, child: body);
  }
}

/// What you sang: every take, newest first.
class _RecentlySung extends StatefulWidget {
  const _RecentlySung();

  @override
  State<_RecentlySung> createState() => _RecentlySungState();
}

class _RecentlySungState extends State<_RecentlySung> {
  static const _firstRows = 3;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final takes = [...store.takes]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final rows = _all ? takes : takes.take(_firstRows).toList();
    final known = store.takesRes.isReady || takes.isNotEmpty;

    final Widget body;
    if (takes.isEmpty && store.takesRes.hasError) {
      body = ErrorView(
        error: store.takesRes.error!,
        compact: true,
        title: "Couldn't load your takes",
        onRetry: store.loadTakes,
      );
    } else if (takes.isEmpty && (store.takesRes.isPending || (store.songs.isEmpty && store.songsRes.isPending))) {
      body = const LoadingView(compact: true);
    } else if (takes.isEmpty) {
      body = const _Hint('Every time you sing, your take and its score are kept here.');
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListGroup(
            dividerIndent: AppSpacing.md + 48 + AppSpacing.md + 2,
            children: [
              for (final t in rows)
                Padding(
                  key: ValueKey(t.id),
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                  child: TakeRow(
                    take: t,
                    // Without the song list we can't tell a deleted song from an unknown one.
                    songTitle: store.songById(t.songId)?.title ?? (store.songsRes.hasError ? 'Song' : 'Deleted song'),
                    onTap: () => pushPage(context, TakeReviewScreen(takeId: t.id)),
                  ),
                ),
            ],
          ),
          if (rows.length < takes.length) ...[
            const SizedBox(height: AppSpacing.md),
            GhostButton(label: 'Show all ${takes.length}', height: 44, onPressed: () => setState(() => _all = true)),
          ],
        ],
      );
    }
    return _Section(title: 'Recently sung', count: known && takes.isNotEmpty ? takes.length : null, child: body);
  }
}

/// Song filter: a soft pill; the selected one is filled with the text colour.
class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.count, required this.selected, required this.onTap});

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final fg = selected ? c.bg : c.text;
    return Semantics(
      button: true,
      selected: selected,
      child: Pressable(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: selected ? c.text : c.fill,
            borderRadius: BorderRadius.circular(AppRadius.full),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600, color: fg),
              ),
              const SizedBox(width: 6),
              Text('$count', style: monoStyle(fontSize: 13, color: fg.withValues(alpha: 0.6))),
            ],
          ),
        ),
      ),
    );
  }
}

/// The big rounded search box.
class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.lg),
      borderSide: BorderSide(color: c.border),
    );
    return TextField(
      controller: controller,
      focusNode: focusNode,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      textInputAction: TextInputAction.search,
      inputFormatters: [LengthLimitingTextInputFormatter(SearchScreen.maxQueryLength)],
      textCapitalization: TextCapitalization.words,
      autocorrect: false,
      style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w500),
      decoration: InputDecoration(
        hintText: 'Search any song or singer',
        hintStyle: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w500, color: c.textFaint),
        prefixIcon: Padding(
          padding: const EdgeInsets.only(left: AppSpacing.md, right: AppSpacing.sm),
          child: Icon(Icons.search_rounded, color: c.textMuted, size: 26),
        ),
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear',
                icon: Icon(Icons.cancel_rounded, color: c.textFaint),
                onPressed: onClear,
              ),
        filled: true,
        fillColor: c.card,
        contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.lg),
        border: border,
        enabledBorder: border,
        focusedBorder: border.copyWith(borderSide: BorderSide(color: c.accent, width: 1.5)),
      ),
    );
  }
}
