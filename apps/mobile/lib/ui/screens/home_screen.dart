import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/core.dart';
import '../../state/app_store.dart';
import '../theme.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import '../widgets/create_song_tiles.dart';
import 'song_detail_screen.dart';
import 'voice_test_screen.dart';

/// Home tab: greeting, create CTA, continue singing, today's plan, songs, progress.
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
    final plan = store.dailyPlan;
    final doneCount = plan.where((e) => e.done ?? false).length;
    final bottom = 96 + MediaQuery.paddingOf(context).bottom;

    return ColoredBox(
      color: c.bg,
      child: RefreshIndicator(
        onRefresh: store.refreshAll,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.xl, AppSpacing.lg, bottom),
          children: [
            if (_offline(store)) ...[_OfflineBanner(onRetry: store.refreshAll), const SizedBox(height: AppSpacing.lg)],
            // Header (web: "Good morning," / name / streak).
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${_greeting()},', style: context.text.bodyMedium?.copyWith(color: c.textMuted)),
                      const SizedBox(height: 2),
                      Text(
                        store.userName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.headlineMedium,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                PrimaryButton(
                  label: 'New song',
                  icon: Icons.add_rounded,
                  height: 38,
                  expand: false,
                  onPressed: () => store.setTab(1),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Tooltip(
                  message: '${store.streakDays}-day streak',
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.local_fire_department_outlined, size: 16, color: c.accent3),
                      const SizedBox(width: 5),
                      Text(
                        '${store.streakDays}',
                        style: monoStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: c.text),
                      ),
                      Text('-day streak', style: context.text.bodyMedium?.copyWith(color: c.textMuted)),
                    ],
                  ),
                ),
                // Plan / credits only while billing is on (otherwise SongMate is free).
                if (store.billing case final billing? when billing.enabled)
                  Tooltip(
                    message: billing.unlimited ? 'SongMate Pro' : '${billing.songCredits} free songs left',
                    child: AppBadge(
                      billing.unlimited ? 'Pro' : '${billing.songCredits} songs left',
                      color: c.accent2,
                      icon: billing.unlimited ? Icons.workspace_premium_outlined : Icons.music_note_outlined,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.xl),

            // Continue singing.
            if (last != null && lastSong != null) ...[
              _ContinueCard(
                song: lastSong,
                take: last,
                onTap: () => pushPage(context, SongDetailScreen(songId: lastSong.id)),
              ),
              const SizedBox(height: AppSpacing.md),
            ],

            // Today's plan.
            AppCard(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text("Today's plan", style: context.text.bodySmall?.copyWith(color: c.textMuted)),
                            const SizedBox(height: 4),
                            if (plan.isNotEmpty)
                              Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(
                                      text: '$doneCount/${plan.length}',
                                      style: monoStyle(fontSize: 19, fontWeight: FontWeight.w600, color: c.text),
                                    ),
                                    TextSpan(text: ' done', style: context.text.titleLarge),
                                  ],
                                ),
                              )
                            else
                              Text(
                                store.planNeedsVoiceTest ? 'Not set up yet' : 'Nothing yet',
                                style: context.text.titleLarge,
                              ),
                          ],
                        ),
                      ),
                      if (plan.isNotEmpty) ...[
                        Text(
                          '${plan.fold<int>(0, (a, e) => a + e.minutes)} min',
                          style: monoStyle(fontSize: 12, color: c.textFaint),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        SizedBox(
                          width: 36,
                          height: 36,
                          child: CircularProgressIndicator(
                            value: doneCount / plan.length,
                            strokeWidth: 3,
                            strokeCap: StrokeCap.round,
                            color: c.success,
                            backgroundColor: c.border,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (plan.isEmpty)
                    store.planRes.isPending
                        ? const LoadingView(compact: true)
                        : store.planNeedsVoiceTest
                        ? _VoiceTestPrompt(onTap: () => pushPage(context, const VoiceTestScreen()))
                        : store.planRes.hasError
                        ? ErrorView(error: store.planRes.error!, compact: true, onRetry: store.loadPlan)
                        : Text('No exercises today.', style: context.text.bodyMedium?.copyWith(color: c.textMuted))
                  else ...[
                    for (final e in plan.take(4))
                      _PlanRow(
                        exercise: e,
                        onToggle: () {
                          HapticFeedback.selectionClick();
                          store.toggleExercise(e.id).catchError((Object err) {
                            if (context.mounted) showError(context, err);
                          });
                        },
                        onTap: () => store.setTab(3),
                      ),
                    const SizedBox(height: AppSpacing.md),
                    GhostButton(
                      label: 'Open coach',
                      icon: Icons.arrow_forward_rounded,
                      height: 40,
                      onPressed: () => store.setTab(3),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),

            // Progress.
            _ProgressCard(points: store.progress, onTap: () => store.setTab(4)),
            const SizedBox(height: AppSpacing.xxl),

            // My songs.
            SectionHeader('My songs', action: 'See all', onAction: () => store.setTab(2)),
            SizedBox(
              // Android's fonts sit taller than the web's; scale with the
              // user's text size so the badge row never clips.
              height: MediaQuery.textScalerOf(context).scale(100),
              child: store.songs.isEmpty && store.songsRes.isPending
                  ? const LoadingView(compact: true)
                  : store.songs.isEmpty && store.songsRes.hasError
                  ? ErrorView(error: store.songsRes.error!, compact: true, onRetry: store.loadSongs)
                  : ListView.separated(
                      scrollDirection: Axis.horizontal,
                      clipBehavior: Clip.none,
                      itemCount: store.songs.length + 1,
                      separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.md),
                      itemBuilder: (context, i) => i < store.songs.length
                          ? _SongCard(song: store.songs[i])
                          : _NewSongTile(empty: store.songs.isEmpty, onTap: () => store.setTab(1)),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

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

class _VoiceTestPrompt extends StatelessWidget {
  const _VoiceTestPrompt({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Your daily plan is built from your voice profile. Take the 2-minute voice test to get one.',
          style: context.text.bodyMedium?.copyWith(color: c.textMuted),
        ),
        const SizedBox(height: AppSpacing.md),
        GhostButton(label: 'Take the voice test', icon: Icons.mic_none_rounded, height: 40, onPressed: onTap),
      ],
    );
  }
}

/// "Continue singing" (web HomeScreen): cover, title, meta, last take.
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.graphic_eq_rounded, size: 14, color: c.textMuted),
              const SizedBox(width: 6),
              Text('Continue singing', style: context.text.bodySmall?.copyWith(color: c.textMuted)),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              SongCover(song: song, size: 72),
              const SizedBox(width: AppSpacing.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.headlineSmall?.copyWith(height: 1.15),
                    ),
                    const SizedBox(height: 4),
                    Text.rich(
                      TextSpan(
                        style: context.text.bodySmall?.copyWith(color: c.textMuted),
                        children: [
                          TextSpan(text: '${genreLabel[song.genre]} · '),
                          TextSpan(
                            text: song.key,
                            style: monoStyle(fontSize: 12, color: c.textMuted),
                          ),
                          const TextSpan(text: ' · '),
                          TextSpan(
                            text: formatMs(song.durationMs),
                            style: monoStyle(fontSize: 12, color: c.textMuted),
                          ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 6),
                    Text.rich(
                      TextSpan(
                        style: context.text.bodySmall?.copyWith(color: c.textMuted),
                        children: [
                          if (score != null) ...[
                            TextSpan(
                              text: 'Last take ',
                              style: TextStyle(color: c.text),
                            ),
                            TextSpan(
                              text: '$score',
                              style: monoStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.score(score)),
                            ),
                            const TextSpan(text: ' · '),
                          ],
                          TextSpan(text: '${choiceLabel[take.choice]} · ${relativeDate(take.createdAt)}'),
                        ],
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle),
                child: Icon(Icons.play_arrow_rounded, color: c.accentInk, size: 26),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PlanRow extends StatelessWidget {
  const _PlanRow({required this.exercise, required this.onToggle, required this.onTap});

  final Exercise exercise;
  final VoidCallback onToggle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final done = exercise.done ?? false;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Pressable(
              onTap: onToggle,
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: Icon(
                  done ? Icons.check_circle_rounded : Icons.circle_outlined,
                  size: 22,
                  color: done ? c.success : c.textFaint,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                exercise.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.bodyMedium?.copyWith(
                  color: done ? c.textMuted : c.text,
                  decoration: done ? TextDecoration.lineThrough : null,
                  decorationColor: c.textMuted,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Text('${exercise.minutes} min', style: monoStyle(fontSize: 12, color: c.textFaint)),
          ],
        ),
      ),
    );
  }
}

/// Compact song card for the horizontal "My songs" row (web: cover, title,
/// genre · date, status / duet badges).
class _SongCard extends StatelessWidget {
  const _SongCard({required this.song});
  final Song song;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AppCard(
      onTap: () => openSong(context, song),
      padding: const EdgeInsets.all(AppSpacing.md),
      child: SizedBox(
        width: 220,
        child: Row(
          children: [
            SongCover(song: song, size: 56),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleMedium),
                  const SizedBox(height: 2),
                  Text(
                    '${genreLabel[song.genre]} · ${relativeDate(song.createdAt)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.bodySmall?.copyWith(color: c.textMuted),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      if (song.status != SongStatus.ready) ...[StatusBadge(song.status), const SizedBox(width: 6)],
                      song.isDuet ? AppBadge('Duet', color: c.both) : const AppBadge('Solo'),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Last tile of the "My songs" row: start a new song.
class _NewSongTile extends StatelessWidget {
  const _NewSongTile({required this.empty, required this.onTap});

  final bool empty;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AppCard(
      onTap: onTap,
      color: c.bg,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: SizedBox(
        width: empty ? 220 : 140,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.add_rounded, size: 18, color: c.textMuted),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                empty ? 'Create your first song' : 'New song',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.labelLarge?.copyWith(color: c.textMuted, fontWeight: FontWeight.w500),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.points, required this.onTap});

  final List<ProgressPoint> points;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final current = points.isEmpty ? 0 : points.last.accuracy;
    final base = points.length < 2 ? current : points[points.length > 7 ? points.length - 7 : 0].accuracy;
    final delta = current - base;
    final up = delta >= 0;
    return AppCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Pitch accuracy', style: context.text.bodySmall?.copyWith(color: c.textMuted)),
                    const SizedBox(height: 4),
                    Text(
                      points.isEmpty ? '–' : '$current%',
                      style: monoStyle(fontSize: 24, fontWeight: FontWeight.w600, color: c.text),
                    ),
                  ],
                ),
              ),
              if (points.length > 1)
                AppBadge(
                  '${up ? '+' : ''}$delta this week',
                  color: up ? c.success : c.warning,
                  icon: up ? Icons.trending_up_rounded : Icons.trending_down_rounded,
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          AccuracyChart(points: points, compact: true, height: 84),
        ],
      ),
    );
  }
}
