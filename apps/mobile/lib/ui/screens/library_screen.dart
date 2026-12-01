import 'package:flutter/material.dart';

import '../../core/core.dart';
import '../../state/app_store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/create_song_tiles.dart';
import 'take_review_screen.dart';

enum _Filter { all, duets, drafts }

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
        onRefresh: () => Future.wait([store.loadSongs(silent: true), store.loadTakes(silent: true)]),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.xl, AppSpacing.lg, 0),
              sliver: SliverList.list(
                children: [
                  PageHeader(
                    title: 'Your music',
                    subtitle: "Every song you've written and every take you've sung.",
                    action: PrimaryButton(
                      label: 'New song',
                      icon: Icons.add_rounded,
                      height: 38,
                      expand: false,
                      onPressed: () => store.setTab(1),
                    ),
                  ),
                  Row(
                    children: [
                      SegmentedControl<bool>(
                        expand: false,
                        segments: [
                          Segment(false, 'Songs', count: '${all.length}'),
                          Segment(true, 'Takes', count: '${takes.length}'),
                        ],
                        selected: _takesTab,
                        onChanged: (v) => setState(() => _takesTab = v),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (!_takesTab) ...[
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
                    const SizedBox(height: AppSpacing.lg),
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
                    title: _filter == _Filter.drafts
                        ? 'No drafts'
                        : _filter == _Filter.duets
                        ? 'No duets yet'
                        : 'No songs yet',
                    message: _filter == _Filter.drafts
                        ? 'Every song is ready to sing.'
                        : 'Turn a thought into a song in under a minute.',
                    action: PrimaryButton(
                      label: 'Create a song',
                      icon: Icons.add_rounded,
                      expand: false,
                      height: 44,
                      onPressed: () => store.setTab(1),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                  sliver: SliverList.separated(
                    itemCount: songs.length,
                    separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
                    itemBuilder: (_, i) => SongListTile(key: ValueKey(songs[i].id), song: songs[i]),
                  ),
                ),
            ] else ...[
              if (takes.isEmpty && store.takesRes.isPending)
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
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                  sliver: SliverList.separated(
                    itemCount: takes.length,
                    separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
                    itemBuilder: (context, i) {
                      final t = takes[i];
                      return TakeTile(
                        take: t,
                        songTitle: store.songById(t.songId)?.title ?? 'Deleted song',
                        onTap: () => pushPage(context, TakeReviewScreen(takeId: t.id)),
                      );
                    },
                  ),
                ),
            ],
            SliverToBoxAdapter(child: SizedBox(height: 96 + MediaQuery.paddingOf(context).bottom)),
          ],
        ),
      ),
    );
  }
}

/// Song filter (web: outlined chip, accent border + text when selected,
/// mono count).
class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.count, required this.selected, required this.onTap});

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Pressable(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          border: Border.all(color: selected ? c.accent : c.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: context.text.bodyMedium?.copyWith(
                fontWeight: FontWeight.w500,
                color: selected ? c.accent : c.textMuted,
              ),
            ),
            const SizedBox(width: 6),
            Text('$count', style: monoStyle(fontSize: 12.5, color: c.textFaint)),
          ],
        ),
      ),
    );
  }
}
