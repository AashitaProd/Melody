import 'package:flutter/material.dart';

import '../../core/core.dart';
import '../../state/app_store.dart';
import '../tabs.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/create_song_tiles.dart';
import '../widgets/screens/screen_widgets.dart';
import '../widgets/song_rows.dart';
import 'coach_screen.dart';
import 'sing_studio_screen.dart';

/// Home tab: a greeting, the two ways in (sing a song, create one), the song
/// to pick up again, your songs as a shelf, and a single daily-practice entry.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  String _greeting() {
    final h = DateTime.now().hour;
    if (h < 5) return 'Late night session';
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = AppScope.of(context);
    final songs = store.songs;
    final recent = songs.take(_recentCount).toList();
    final pick = _pickUp(store);
    final bottom = AppSpacing.xxl + MediaQuery.paddingOf(context).bottom;
    final songsLoading = songs.isEmpty && store.songsRes.isPending;
    final takesLoading = store.takes.isEmpty && store.takesRes.isPending;
    final songsError = songs.isEmpty && store.songsRes.hasError ? store.songsRes.error : null;
    final takesError = store.takes.isEmpty && store.takesRes.hasError ? store.takesRes.error : null;

    // Nothing loads: most likely the server is down. One clear message beats five.
    if (songsError != null && store.me.hasError) {
      return ColoredBox(
        color: c.bg,
        child: RefreshIndicator(
          color: c.accent,
          onRefresh: store.refreshAll,
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              child: SizedBox(
                height: box.maxHeight,
                child: ErrorView(error: songsError, onRetry: store.refreshAll),
              ),
            ),
          ),
        ),
      );
    }

    return ColoredBox(
      color: c.bg,
      child: RefreshIndicator(
        color: c.accent,
        onRefresh: store.refreshAll,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.xl, AppSpacing.xl, bottom),
          children: [
            if (_offline(store)) ...[_OfflineBanner(onRetry: store.refreshAll), const SizedBox(height: AppSpacing.lg)],

            // Header: greeting, name, streak.
            Text('${_greeting()},', style: context.text.bodyLarge?.copyWith(color: c.textMuted)),
            const SizedBox(height: 2),
            if (store.user == null && store.me.isPending)
              const Align(alignment: Alignment.centerLeft, child: SkeletonBox(width: 160, height: 36, radius: 10))
            else
              Text(store.userName, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.headlineLarge),
            if (store.streakDays > 0 || store.billingEnabled) ...[
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.sm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (store.streakDays > 0)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.local_fire_department_rounded, size: 16, color: c.accent3),
                        const SizedBox(width: 4),
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '${store.streakDays}',
                                style: monoStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.text),
                              ),
                              const TextSpan(text: '-day streak'),
                            ],
                          ),
                          style: context.text.bodySmall?.copyWith(color: c.textMuted),
                        ),
                      ],
                    ),
                  // Plan / credits only while billing is on (otherwise SongMate is free).
                  if (store.billing case final billing? when billing.enabled)
                    AppBadge(
                      billing.unlimited ? 'Pro' : '${billing.songCredits} songs left',
                      color: c.accent2,
                      icon: billing.unlimited ? Icons.workspace_premium_outlined : Icons.music_note_outlined,
                    ),
                ],
              ),
            ],
            const SizedBox(height: AppSpacing.xl),

            // The two ways in.
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _ActionTile(
                      icon: Icons.search_rounded,
                      title: 'Sing a song',
                      body: 'Find one you love',
                      onTap: () => store.setTab(AppTab.search),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: _ActionTile(
                      icon: Icons.add_rounded,
                      title: 'Create a song',
                      body: 'Start with a thought',
                      onTap: () => store.setTab(AppTab.create),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.xl),

            // Pick up where you left off.
            if (songsLoading || (takesLoading && takesError == null))
              const SkeletonBox(height: 116)
            else if (songsError != null)
              InlineError(error: songsError, onRetry: store.loadSongs)
            else if (pick != null)
              _ContinueCard(
                song: pick.song,
                take: pick.take,
                onTap: () => openSong(context, pick.song),
                onSing: () => pushPage(
                  context,
                  SingStudioScreen(
                    songId: pick.song.id,
                    choice: pick.take?.choice ?? defaultChoiceFor(pick.song, store.profile),
                  ),
                  fullscreen: true,
                ),
              ),
            if (takesError != null && songsError == null) ...[
              if (pick != null) const SizedBox(height: AppSpacing.md),
              InlineError(error: takesError, onRetry: store.loadTakes),
            ],
            const SizedBox(height: AppSpacing.xxl),

            // Your songs.
            if (songsError == null) ...[
              SectionHeader(
                'Your songs',
                action: songs.isEmpty ? null : 'See all',
                onAction: () => store.setTab(AppTab.library),
              ),
              if (songsLoading)
                Row(
                  children: [
                    for (var i = 0; i < 3; i++) ...[
                      if (i > 0) const SizedBox(width: AppSpacing.lg),
                      const Expanded(
                        child: AspectRatio(aspectRatio: 1, child: SkeletonBox(height: double.infinity, radius: 14)),
                      ),
                    ],
                  ],
                )
              else if (songs.isEmpty)
                Text(
                  'Songs you make or find will show up here.',
                  style: context.text.bodyMedium?.copyWith(color: c.textMuted),
                )
              else
                SizedBox(
                  // Cover plus two text lines; scale the text part with the
                  // user's text size so nothing clips.
                  height: _shelfCover + AppSpacing.sm + MediaQuery.textScalerOf(context).scale(50),
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    clipBehavior: Clip.none,
                    itemCount: recent.length,
                    separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.lg),
                    itemBuilder: (context, i) => SongShelfTile(song: recent[i], size: _shelfCover),
                  ),
                ),
              const SizedBox(height: AppSpacing.xxl),
            ],

            // Daily practice: one row that opens the coach.
            _PracticeRow(store: store, onTap: () => pushPage(context, const CoachScreen())),
          ],
        ),
      ),
    );
  }
}

/// How many songs the Home shelf shows (the rest are in the Library).
const _recentCount = 6;

/// The song to pick up: the one from the newest take that can still be sung,
/// else any song that is ready (web Home "Continue singing" / "Ready to sing").
({Song song, Take? take})? _pickUp(AppStore store) {
  final ready = {
    for (final s in store.songs)
      if (s.status == SongStatus.ready) s.id: s,
  };
  if (ready.isEmpty) return null;
  final takes = [...store.takes]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  for (final t in takes) {
    final s = ready[t.songId];
    if (s != null) return (song: s, take: t);
  }
  return (song: store.songs.firstWhere((s) => s.status == SongStatus.ready), take: null);
}

const double _shelfCover = 148;

/// True when the last load failed because the server can't be reached.
bool _offline(AppStore store) => [store.me, store.songsRes].any((r) => r.hasError && r.error!.isUnreachable);

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Notice(
      tone: NoticeTone.warn,
      child: Row(
        children: [
          const Expanded(child: Text(ApiException.unreachableMessage)),
          const SizedBox(width: AppSpacing.sm),
          TextButton(
            onPressed: onRetry,
            style: TextButton.styleFrom(
              foregroundColor: context.colors.text,
              minimumSize: const Size(0, 32),
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}

/// "Continue singing" / "Ready to sing" hero: big cover, title, the last
/// take (or the song's style), and a round play button straight to the studio.
class _ContinueCard extends StatelessWidget {
  const _ContinueCard({required this.song, required this.take, required this.onTap, required this.onSing});

  final Song song;
  final Take? take;
  final VoidCallback onTap;
  final VoidCallback onSing;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = take;
    final score = t?.score?.overall;
    final muted = context.text.bodySmall?.copyWith(color: c.textMuted);
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Row(
        children: [
          SongCover(song: song, size: 84),
          const SizedBox(width: AppSpacing.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t != null ? 'Continue singing' : 'Ready to sing', style: muted),
                const SizedBox(height: 4),
                Text(
                  song.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.titleLarge?.copyWith(height: 1.2),
                ),
                const SizedBox(height: 4),
                if (t == null)
                  Text(songSubtitle(song), maxLines: 2, overflow: TextOverflow.ellipsis, style: muted)
                else
                  Text.rich(
                    TextSpan(
                      style: muted,
                      children: [
                        if (score != null) ...[
                          const TextSpan(text: 'Score '),
                          TextSpan(
                            text: '$score',
                            style: monoStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.score(score)),
                          ),
                          const TextSpan(text: ' · '),
                        ],
                        TextSpan(text: '${choiceLabel[t.choice]} · ${relativeDate(t.createdAt)}'),
                      ],
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Semantics(
            button: true,
            label: 'Sing ${song.title}',
            excludeSemantics: true,
            child: Pressable(
              onTap: onSing,
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle),
                child: Icon(Icons.play_arrow_rounded, color: c.accentInk, size: 28),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One of the two big entry tiles ("Sing a song", "Create a song").
class _ActionTile extends StatelessWidget {
  const _ActionTile({required this.icon, required this.title, required this.body, required this.onTap});

  final IconData icon;
  final String title;
  final String body;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      label: '$title. $body',
      excludeSemantics: true,
      child: AppCard(
        onTap: onTap,
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle),
              child: Icon(icon, color: c.accentInk, size: 22),
            ),
            const SizedBox(height: AppSpacing.xl),
            Text(title, style: context.text.titleLarge?.copyWith(height: 1.15)),
            const SizedBox(height: 4),
            Text(body, style: context.text.bodyMedium?.copyWith(color: c.textMuted)),
          ],
        ),
      ),
    );
  }
}

/// One quiet row for today's practice; the full plan lives in [CoachScreen].
class _PracticeRow extends StatelessWidget {
  const _PracticeRow({required this.store, required this.onTap});

  final AppStore store;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final plan = store.dailyPlan;
    final done = plan.where((e) => e.done ?? false).length;
    final minutes = plan.fold<int>(0, (a, e) => a + e.minutes);
    final subtitle = plan.isNotEmpty
        ? '$done of ${plan.length} done · $minutes min'
        : store.planRes.isPending
        ? 'Loading your plan…'
        : store.planNeedsVoiceTest || store.profile == null
        ? 'Take the 2-minute voice test to get a plan'
        : 'Warm-ups and exercises for your voice';
    return Semantics(
      button: true,
      label: 'Daily practice. $subtitle',
      excludeSemantics: true,
      child: AppCard(
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.lg),
        child: Row(
          children: [
            SizedBox(
              width: 44,
              height: 44,
              child: plan.isEmpty
                  ? DecoratedBox(
                      decoration: BoxDecoration(color: c.accentSoft, shape: BoxShape.circle),
                      child: Icon(Icons.self_improvement_rounded, color: c.accent, size: 24),
                    )
                  : CircularProgressIndicator(
                      value: done / plan.length,
                      strokeWidth: 4,
                      strokeCap: StrokeCap.round,
                      color: c.success,
                      backgroundColor: c.border,
                    ),
            ),
            const SizedBox(width: AppSpacing.lg),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Daily practice', style: context.text.titleMedium),
                  const SizedBox(height: 2),
                  Text(subtitle, style: context.text.bodySmall?.copyWith(color: c.textMuted)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: c.textFaint),
          ],
        ),
      ),
    );
  }
}
