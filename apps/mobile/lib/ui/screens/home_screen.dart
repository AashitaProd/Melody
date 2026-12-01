import 'package:flutter/material.dart';

import '../../core/core.dart';
import '../../state/app_store.dart';
import '../tabs.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/song_rows.dart';
import 'coach_screen.dart';
import 'song_detail_screen.dart';

/// Home tab: a greeting, one primary action (continue singing, or create a
/// song), your songs as a shelf, and a single daily-practice entry.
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
    final last = store.lastTake;
    final lastSong = last == null ? null : store.songById(last.songId);
    final bottom = AppSpacing.xxl + MediaQuery.paddingOf(context).bottom;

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
            Text(_greeting(), style: context.text.bodyLarge?.copyWith(color: c.textMuted)),
            const SizedBox(height: 2),
            Text(store.userName, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.headlineLarge),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.local_fire_department_rounded, size: 16, color: c.accent3),
                    const SizedBox(width: 4),
                    Text('${store.streakDays}-day streak', style: context.text.bodySmall?.copyWith(color: c.textMuted)),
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
            const SizedBox(height: AppSpacing.xl),

            // The one primary action.
            if (last != null && lastSong != null)
              _ContinueCard(
                song: lastSong,
                take: last,
                onTap: () => pushPage(context, SongDetailScreen(songId: lastSong.id)),
              )
            else
              PrimaryButton(
                label: 'Create a song',
                icon: Icons.add_rounded,
                onPressed: () => store.setTab(AppTab.create),
              ),
            const SizedBox(height: AppSpacing.xxl),

            // Your songs.
            SectionHeader(
              'Your songs',
              action: store.songs.isEmpty ? null : 'See all',
              onAction: () => store.setTab(AppTab.library),
            ),
            if (store.songs.isEmpty && store.songsRes.isPending)
              const LoadingView(compact: true)
            else if (store.songs.isEmpty && store.songsRes.hasError)
              ErrorView(error: store.songsRes.error!, compact: true, onRetry: store.loadSongs)
            else if (store.songs.isEmpty)
              Text(
                'Songs you make or find will show up here.',
                style: context.text.bodyMedium?.copyWith(color: c.textMuted),
              )
            else
              SizedBox(
                // Cover plus two text lines; scale the text part with the
                // user's text size so nothing clips.
                height: _shelfCover + AppSpacing.sm + MediaQuery.textScalerOf(context).scale(44),
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  clipBehavior: Clip.none,
                  itemCount: store.songs.length,
                  separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.lg),
                  itemBuilder: (context, i) => SongShelfTile(song: store.songs[i], size: _shelfCover),
                ),
              ),
            const SizedBox(height: AppSpacing.xxl),

            // Daily practice: one row that opens the coach.
            _PracticeRow(store: store, onTap: () => pushPage(context, const CoachScreen())),
          ],
        ),
      ),
    );
  }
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

/// "Continue singing" hero: big cover, title, last take, a round play button.
class _ContinueCard extends StatelessWidget {
  const _ContinueCard({required this.song, required this.take, required this.onTap});

  final Song song;
  final Take take;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final score = take.score?.overall;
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
                Text('Continue singing', style: context.text.bodySmall?.copyWith(color: c.textMuted)),
                const SizedBox(height: 4),
                Text(
                  song.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.titleLarge?.copyWith(height: 1.2),
                ),
                const SizedBox(height: 4),
                Text.rich(
                  TextSpan(
                    style: context.text.bodySmall?.copyWith(color: c.textMuted),
                    children: [
                      if (score != null) ...[
                        TextSpan(
                          text: '$score',
                          style: monoStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.score(score)),
                        ),
                        const TextSpan(text: ' · '),
                      ],
                      TextSpan(text: '${choiceLabel[take.choice]} · ${relativeDate(take.createdAt)}'),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle),
            child: Icon(Icons.play_arrow_rounded, color: c.accentInk, size: 28),
          ),
        ],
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
