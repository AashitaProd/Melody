import 'package:flutter/material.dart';

import '../../core/core.dart';
import '../../state/app_store.dart';
import '../tabs.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/song_rows.dart';
import 'take_review_screen.dart';

enum _Filter { all, duets, drafts }

/// Empty-state title and message per filter (web LibraryScreen `EMPTY`).
const _empty = {
  _Filter.all: ('No songs yet', 'Songs you make or find will show up here.'),
  _Filter.duets: ('No duets yet', 'Find a duet to sing, or make one.'),
  _Filter.drafts: ('No drafts', "Songs you haven't finished show up here."),
};

/// Library tab: songs with filters, plus the takes history.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  _Filter _filter = _Filter.all;

  /// Songs / Takes switch (web LibraryScreen tabs).
  bool _takesTab = false;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final all = store.songs;
    final songs = switch (_filter) {
      _Filter.all => all,
      _Filter.duets => all.where((s) => s.isDuet).toList(),
      _Filter.drafts => all.where((s) => s.status != SongStatus.ready).toList(),
    };
    final takes = [...store.takes]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final counts = {
      _Filter.all: all.length,
      _Filter.duets: all.where((s) => s.isDuet).length,
      _Filter.drafts: all.where((s) => s.status != SongStatus.ready).length,
    };
    const labels = {_Filter.all: 'All', _Filter.duets: 'Duets', _Filter.drafts: 'Drafts'};
    final c = context.colors;

    return ColoredBox(
      color: c.bg,
      child: RefreshIndicator(
        color: c.accent,
        onRefresh: () => Future.wait([store.loadSongs(silent: true), store.loadTakes(silent: true)]),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.xl, AppSpacing.xl, 0),
              sliver: SliverList.list(
                children: [
                  const PageHeader(title: 'Library'),
                  SegmentedControl<bool>(
                    segments: [
                      // Counts only once the list is known (an empty list while loading isn't 0).
                      Segment(false, 'Songs', count: store.songsRes.isReady || all.isNotEmpty ? '${all.length}' : null),
                      Segment(true, 'Takes', count: store.takesRes.isReady || takes.isNotEmpty ? '${takes.length}' : null),
                    ],
                    selected: _takesTab,
                    onChanged: (v) => setState(() => _takesTab = v),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  if (!_takesTab && all.isNotEmpty) ...[
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      clipBehavior: Clip.none,
                      child: Row(
                        children: [
                          for (final f in _Filter.values) ...[
                            _FilterChip(
                              label: labels[f]!,
                              count: counts[f]!,
                              selected: _filter == f,
                              onTap: () => setState(() => _filter = f),
                            ),
                            const SizedBox(width: 8),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ] else
                    const SizedBox(height: AppSpacing.sm),
                ],
              ),
            ),
            if (!_takesTab) ...[
              if (all.isEmpty && store.songsRes.isPending)
                const SliverToBoxAdapter(child: LoadingView(label: 'Loading your songs…', compact: true))
              else if (all.isEmpty && store.songsRes.hasError)
                SliverToBoxAdapter(
                  child: ErrorView(
                    error: store.songsRes.error!,
                    compact: true,
                    title: "Couldn't load your songs",
                    onRetry: store.loadSongs,
                  ),
                )
              else if (songs.isEmpty)
                SliverToBoxAdapter(
                  child: EmptyState(
                    icon: _filter == _Filter.drafts ? Icons.edit_note_rounded : Icons.music_note_outlined,
                    title: _empty[_filter]!.$1,
                    message: _empty[_filter]!.$2,
                    action: Wrap(
                      alignment: WrapAlignment.center,
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: [
                        PrimaryButton(
                          label: 'Find a song',
                          icon: Icons.search_rounded,
                          expand: false,
                          height: 44,
                          onPressed: () => store.setTab(AppTab.search),
                        ),
                        GhostButton(
                          label: 'Create a song',
                          icon: Icons.add_rounded,
                          expand: false,
                          height: 44,
                          onPressed: () => store.setTab(AppTab.create),
                        ),
                      ],
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
                  sliver: SliverList.separated(
                    itemCount: songs.length,
                    separatorBuilder: (_, _) => const _Hairline(indent: 56 + AppSpacing.md + 2),
                    itemBuilder: (_, i) => SongRow(key: ValueKey(songs[i].id), song: songs[i]),
                  ),
                ),
            ] else ...[
              if (takes.isEmpty && (store.takesRes.isPending || (all.isEmpty && store.songsRes.isPending)))
                const SliverToBoxAdapter(child: LoadingView(compact: true))
              else if (takes.isEmpty && store.takesRes.hasError)
                SliverToBoxAdapter(
                  child: ErrorView(
                    error: store.takesRes.error!,
                    compact: true,
                    title: "Couldn't load your takes",
                    onRetry: store.loadTakes,
                  ),
                )
              else if (takes.isEmpty)
                const SliverToBoxAdapter(
                  child: EmptyState(
                    icon: Icons.mic_none_rounded,
                    title: 'No takes yet',
                    message: 'Open a song and press Start singing to record your first take.',
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
                  sliver: SliverList.separated(
                    itemCount: takes.length,
                    separatorBuilder: (_, _) => const _Hairline(indent: 48 + AppSpacing.md + 2),
                    itemBuilder: (context, i) {
                      final t = takes[i];
                      return TakeRow(
                        take: t,
                        // Without the song list we can't tell a deleted song from an unknown one.
                        songTitle:
                            store.songById(t.songId)?.title ?? (store.songsRes.hasError ? 'Song' : 'Deleted song'),
                        onTap: () => pushPage(context, TakeReviewScreen(takeId: t.id)),
                      );
                    },
                  ),
                ),
            ],
            SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xxl + MediaQuery.paddingOf(context).bottom)),
          ],
        ),
      ),
    );
  }
}

/// Hairline between list rows, inset past the cover.
class _Hairline extends StatelessWidget {
  const _Hairline({required this.indent});
  final double indent;

  @override
  Widget build(BuildContext context) =>
      Divider(height: 1, thickness: 0.5, indent: indent, color: context.colors.separator);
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
          height: 36,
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
