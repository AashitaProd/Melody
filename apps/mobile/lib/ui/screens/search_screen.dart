import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/core.dart';
import '../../state/app_store.dart';
import '../theme.dart';
import '../widgets/catalog_widgets.dart';
import '../widgets/common.dart';
import 'catalog_song_screen.dart';

/// Search tab: find an existing song (Bollywood first), get it ready, pick a
/// version and sing it in the studio.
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

  void _onChanged(String text) {
    _debounce?.cancel();
    if (text.trim().length < 2) {
      _seq++;
      setState(() {
        _query = '';
        _hits = null;
        _loading = false;
        _error = null;
      });
      return;
    }
    setState(() {}); // the clear button
    _debounce = Timer(SearchScreen.debounce, () => _search(text));
  }

  Future<void> _search(String text) async {
    _debounce?.cancel();
    var q = text.trim();
    if (q.length > SearchScreen.maxQueryLength) q = q.substring(0, SearchScreen.maxQueryLength);
    if (q.length < 2) return;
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

  void _clear() {
    _controller.clear();
    _onChanged('');
    _focus.requestFocus();
  }

  void _open(CatalogHit hit) {
    _focus.unfocus();
    pushPage(context, CatalogSongScreen(hit: hit));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = AppScope.of(context);
    return ColoredBox(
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
            const PageHeader(title: 'Search', subtitle: 'Find a song you love and sing it.'),
            _SearchField(
              controller: _controller,
              focusNode: _focus,
              onChanged: _onChanged,
              onSubmitted: _search,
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
            ..._results(context, store),
            const SizedBox(height: AppSpacing.xl),
            Text(
              'Private test: songs come from YouTube.',
              textAlign: TextAlign.center,
              style: context.text.bodySmall?.copyWith(color: c.textFaint),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _results(BuildContext context, AppStore store) {
    final error = _error;
    if (error != null) {
      final unavailable = error is ApiException && error.code == 'catalog_unavailable';
      // 503: the server has no song search. Any other failure may pass.
      if (unavailable && error.status == 503) {
        return const [
          EmptyState(
            icon: Icons.cloud_off_rounded,
            title: "Song search isn't available",
            message: "This server doesn't have song search turned on yet.",
          ),
        ];
      }
      return [
        ErrorView(
          error: error,
          compact: true,
          title: unavailable ? "Search isn't working right now" : null,
          onRetry: () => _search(_controller.text),
        ),
      ];
    }
    final hits = _hits;
    if (hits == null) {
      if (_loading) return const [CatalogListSkeleton(label: 'Searching…')];
      if (store.songs.isEmpty && store.songsRes.isLoading) return const [CatalogListSkeleton()];
      return _idle(context, store);
    }
    if (hits.isEmpty) {
      return [
        EmptyState(
          icon: Icons.search_off_rounded,
          title: 'No songs found',
          message: 'Nothing for “$_query”. Try another spelling or the singer’s name.',
        ),
      ];
    }
    return [
      CatalogList(
        hits: hits,
        imported: (h) => store.catalogSongFor(h.videoId)?.status == SongStatus.ready,
        onOpen: _open,
      ),
    ];
  }

  /// Before a search: the songs found earlier, or a hint.
  List<Widget> _idle(BuildContext context, AppStore store) {
    // Up to 10 videos found earlier, each once (older servers made a library
    // copy per import try): the most usable copy of each.
    final videos = <String>{
      for (final s in store.songs)
        if (s.source == SongSource.catalog && s.catalog != null) s.catalog!.videoId,
    };
    final found = [for (final v in videos.take(10)) store.catalogSongFor(v)!];
    if (found.isEmpty) {
      return const [
        EmptyState(
          icon: Icons.music_note_rounded,
          title: 'Find a song to sing',
          message: 'Search by song or singer, like “Tum Hi Ho” or “Arijit Singh”.',
        ),
      ];
    }
    return [
      Text('Your songs', style: context.text.titleLarge),
      const SizedBox(height: AppSpacing.sm),
      CatalogList(
        hits: [
          for (final s in found)
            CatalogHit(
              videoId: s.catalog!.videoId,
              title: s.title,
              artist: s.catalog!.artist,
              originalTitle: s.catalog!.originalTitle,
              durationMs: s.durationMs,
              thumbnailUrl: s.catalog!.thumbnailUrl,
            ),
        ],
        onOpen: (h) {
          _focus.unfocus();
          pushPage(context, CatalogSongScreen(songId: store.catalogSongFor(h.videoId)!.id));
        },
      ),
    ];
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
        hintText: 'Songs or singers',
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
