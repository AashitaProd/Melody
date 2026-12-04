import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/core.dart';
import '../../state/app_store.dart';
import '../theme.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import '../widgets/range_strip.dart';
import '../widgets/song_rows.dart';
import '../tabs.dart';
import 'auth_screen.dart';
import 'coach_screen.dart';
import 'settings_screen.dart';
import 'voice_test_screen.dart';

/// Profile tab: who you are, your voice profile, progress and coach. App
/// settings (account, appearance, privacy, server) live in [SettingsScreen],
/// behind the gear.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _deleting = false;
  bool _deleted = false;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final c = context.colors;
    final profile = store.profile;
    final progress = store.progress;
    final last14 = progress.length > 14 ? progress.sublist(progress.length - 14) : progress;
    final bottomPad = AppSpacing.xxl + MediaQuery.paddingOf(context).bottom;

    final progressRes = store.progressRes;
    return ColoredBox(
      color: c.bg,
      child: RefreshIndicator(
        color: c.accent,
        backgroundColor: c.card,
        onRefresh: store.refreshAll,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.xl, AppSpacing.xl, bottomPad),
          children: [
            // The plan badge only shows while billing is on.
            _Header(
              name: store.signedIn ? store.userName : 'Guest singer',
              plan: store.billingEnabled ? store.plan : null,
              profile: profile,
              streak: store.streakDays,
              onSettings: () => pushPage(context, const SettingsScreen()),
            ),
            if (_deleted && profile == null) ...[
              const SizedBox(height: AppSpacing.xl),
              const Notice(child: Text('Your voice profile was deleted.')),
            ],
            if (!store.signedIn) ...[
              const SizedBox(height: AppSpacing.xl),
              _GuestCard(
                onSignIn: () => pushPage(context, const AuthScreen()),
                onSignUp: () => pushPage(context, const AuthScreen(signUp: true)),
              ),
            ],
            const SizedBox(height: AppSpacing.xxl),
            const SectionHeader('Your voice'),
            if (profile == null)
              AppCard(
                child: EmptyState(
                  icon: Icons.graphic_eq_rounded,
                  title: 'No voice profile yet',
                  message:
                      'Take the 1-minute voice test so Melody can pick keys, parts and exercises for your voice.',
                  action: PrimaryButton(
                    label: 'Take voice test',
                    icon: Icons.mic_none_rounded,
                    expand: false,
                    onPressed: () => pushPage(context, const VoiceTestScreen()),
                  ),
                ),
              )
            else
              _VoiceCard(
                profile: profile,
                recorded: store.hasVoiceRecording,
                consentUpload: store.consentUploadState,
                onRetryConsent: store.retryConsentUpload,
                onRetake: () => pushPage(context, const VoiceTestScreen()),
              ),
            const SizedBox(height: AppSpacing.xxl),
            ListGroup(
              dividerIndent: settingsRowIndent,
              children: [
                GroupRow(
                  icon: Icons.self_improvement_rounded,
                  title: 'Daily practice',
                  subtitle: 'Warm-ups and exercises from your coach',
                  onTap: () => pushPage(context, const CoachScreen()),
                ),
                GroupRow(
                  icon: Icons.settings_outlined,
                  title: 'Settings',
                  subtitle: 'Account and appearance',
                  onTap: () => pushPage(context, const SettingsScreen()),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xxl),
            const SectionHeader('Progress', subtitle: 'Last 14 days'),
            if (progressRes.isPending && progress.isEmpty)
              const AppCard(child: LoadingView(label: 'Loading your progress…', compact: true))
            else if (progressRes.hasError && progress.isEmpty)
              AppCard(
                child: ErrorView(
                  error: progressRes.error!,
                  compact: true,
                  title: "Couldn't load your progress",
                  onRetry: store.loadProgress,
                ),
              )
            else if (last14.isEmpty)
              AppCard(
                child: Row(
                  children: [
                    Expanded(
                      child: Text('No practice yet.', style: context.text.bodyMedium?.copyWith(color: c.textMuted)),
                    ),
                    TextButton(
                      onPressed: () => store.setTab(AppTab.library),
                      style: TextButton.styleFrom(foregroundColor: c.accent, visualDensity: VisualDensity.compact),
                      child: const Text('Pick a song to sing'),
                    ),
                  ],
                ),
              )
            else
              _ProgressCard(points: last14, streak: store.streakDays),
            if (profile != null) ...[
              const SizedBox(height: AppSpacing.xxl),
              SettingsGroup(
                title: 'Your voice data',
                note: store.hasVoiceRecording
                    ? 'Your voice profile is used to pick keys and coach you. Your recording is used only to make songs in your voice when you choose that option.'
                    : 'Your voice profile is used to pick keys and coach you.',
                children: [
                  GroupRow(
                    icon: Icons.shield_outlined,
                    title: 'How Melody uses your voice',
                    onTap: () => showPrivacySheet(context),
                  ),
                  GroupRow(
                    icon: Icons.delete_outline_rounded,
                    title: _deleting ? 'Deleting voice data…' : 'Delete voice data',
                    color: c.danger,
                    onTap: _deleting ? null : () => _confirmDelete(context),
                    trailing: const SizedBox.shrink(),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final store = AppScope.read(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete voice data?'),
        content: const Text(
          'This removes your voice profile, range and voice recording. '
          'Your songs and takes stay, including songs already made in your voice.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'Delete',
              style: TextStyle(color: ctx.colors.danger, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    HapticFeedback.heavyImpact();
    setState(() => _deleting = true);
    try {
      await store.deleteVoiceData();
      if (mounted) setState(() => _deleted = true);
    } on ApiException catch (e) {
      if (context.mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.name,
    required this.plan,
    required this.profile,
    required this.streak,
    required this.onSettings,
  });

  final String name;
  final VoidCallback onSettings;

  /// Null hides the plan badge (billing off).
  final String? plan;
  final VoiceProfile? profile;
  final int streak;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final p = profile;
    return Row(
      children: [
        Container(
          width: 64,
          height: 64,
          alignment: Alignment.center,
          decoration: BoxDecoration(shape: BoxShape.circle, color: c.accentSoft),
          child: Text(
            name.isEmpty ? '?' : name[0].toUpperCase(),
            style: displayStyle(fontSize: 26, fontWeight: FontWeight.w700, color: c.accent),
          ),
        ),
        const SizedBox(width: AppSpacing.lg),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(name, overflow: TextOverflow.ellipsis, style: context.text.headlineMedium),
                  ),
                  if (plan case final plan?) ...[
                    const SizedBox(width: AppSpacing.sm),
                    AppBadge(plan == 'pro' ? 'Pro' : capitalize(plan), color: plan == 'pro' ? c.accent : c.textMuted),
                  ],
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Flexible(
                    child: Text(
                      p == null
                          ? 'Voice profile not set'
                          : '${voiceTypeRanges[p.voiceType]!.label} · ${midiToName(p.lowestMidi)}–${midiToName(p.highestMidi)}',
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodyMedium?.copyWith(color: c.textMuted),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Icon(Icons.local_fire_department_rounded, size: 15, color: c.accent3),
                  const SizedBox(width: 2),
                  Text('$streak', style: monoStyle(fontSize: 13, color: c.textMuted)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        IconButton(
          onPressed: onSettings,
          tooltip: 'Settings',
          icon: Icon(Icons.settings_outlined, color: c.textMuted),
        ),
      ],
    );
  }
}

/// Shown to guests: their work isn't kept on an account yet.
class _GuestCard extends StatelessWidget {
  const _GuestCard({required this.onSignIn, required this.onSignUp});

  final VoidCallback onSignIn;
  final VoidCallback onSignUp;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text("You're using Melody as a guest", style: context.text.titleMedium),
          const SizedBox(height: 4),
          Text(
            'Create an account to keep your songs, takes and voice profile.',
            style: context.text.bodySmall?.copyWith(color: c.textMuted),
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: GhostButton(label: 'Sign in', height: 46, color: c.accent, onPressed: onSignIn),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: PrimaryButton(label: 'Sign up', height: 46, onPressed: onSignUp),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _VoiceCard extends StatelessWidget {
  const _VoiceCard({
    required this.profile,
    required this.recorded,
    required this.onRetake,
    this.consentUpload,
    this.onRetryConsent,
  });

  final VoiceProfile profile;

  /// The voice test's recording is on the profile, so songs can be sung in this voice.
  final bool recorded;
  final VoidCallback onRetake;

  /// Upload of the consent recording from this session's voice test.
  final TakeUploadState? consentUpload;
  final VoidCallback? onRetryConsent;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final p = profile;
    final span = p.highestMidi - p.lowestMidi;
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  voiceTypeRanges[p.voiceType]!.label,
                  style: displayStyle(fontSize: 32, color: c.text, height: 1.1),
                ),
              ),
              if (p.consentVerified) AppBadge('Verified', color: c.success, icon: Icons.verified_outlined),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${midiToName(p.lowestMidi)} – ${midiToName(p.highestMidi)}',
                  style: monoStyle(fontSize: 14, color: c.text),
                ),
                const TextSpan(text: ' · '),
                TextSpan(
                  text: '$span',
                  style: monoStyle(fontSize: 14, color: c.textMuted),
                ),
                const TextSpan(text: ' semitones'),
              ],
            ),
            style: context.text.bodyMedium?.copyWith(color: c.textMuted),
          ),
          const SizedBox(height: 2),
          Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'Comfort zone '),
                TextSpan(
                  text: '${midiToName(p.comfortLowMidi)} – ${midiToName(p.comfortHighMidi)}',
                  style: monoStyle(fontSize: 12.5, color: c.textFaint),
                ),
              ],
            ),
            style: context.text.bodySmall?.copyWith(color: c.textFaint),
          ),
          const SizedBox(height: AppSpacing.lg),
          RangeStrip(
            low: p.lowestMidi,
            high: p.highestMidi,
            comfortLow: p.comfortLowMidi,
            comfortHigh: p.comfortHighMidi,
            height: 64,
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Updated ${relativeDate(p.updatedAt)}',
                  style: context.text.bodySmall?.copyWith(color: c.textFaint),
                ),
              ),
              TextButton(
                onPressed: onRetake,
                style: TextButton.styleFrom(foregroundColor: c.accent, visualDensity: VisualDensity.compact),
                child: const Text('Retake test'),
              ),
            ],
          ),
          if (consentUpload == TakeUploadState.uploading) ...[
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 1.8, color: c.textMuted)),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Saving your consent recording…',
                    style: context.text.bodySmall?.copyWith(color: c.textMuted),
                  ),
                ),
              ],
            ),
          ] else if (consentUpload == TakeUploadState.failed) ...[
            const SizedBox(height: AppSpacing.md),
            Notice(
              tone: NoticeTone.warn,
              child: Row(
                children: [
                  const Expanded(child: Text("We couldn't save your consent recording.")),
                  TextButton(
                    onPressed: onRetryConsent,
                    style: TextButton.styleFrom(
                      foregroundColor: c.accent,
                      minimumSize: const Size(0, 32),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          ] else ...[
            const SizedBox(height: AppSpacing.md),
            Divider(height: 1, thickness: 0.5, color: c.separator),
            const SizedBox(height: AppSpacing.md),
            _OwnVoiceRow(recorded: recorded, onRecord: onRetake),
          ],
        ],
      ),
    );
  }
}

/// Whether songs can be sung in the user's own voice, or a way to record it.
class _OwnVoiceRow extends StatelessWidget {
  const _OwnVoiceRow({required this.recorded, required this.onRecord});

  final bool recorded;
  final VoidCallback onRecord;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final row = Row(
      children: [
        Icon(Icons.record_voice_over_outlined, size: 22, color: recorded ? c.accent : c.textMuted),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(recorded ? 'Own voice' : 'Record your voice', style: context.text.titleSmall),
              Text(
                recorded ? 'Songs can be sung in your voice' : 'So songs can be sung in your voice',
                style: context.text.bodySmall?.copyWith(color: c.textMuted),
              ),
            ],
          ),
        ),
        if (recorded)
          AppBadge('Recorded', color: c.success, icon: Icons.check_rounded)
        else
          Icon(Icons.chevron_right_rounded, color: c.textFaint, size: 20),
      ],
    );
    if (recorded) return row;
    return InkWell(onTap: onRecord, borderRadius: BorderRadius.circular(AppRadius.md), child: row);
  }
}

/// One progress card: three small numbers and the accuracy chart.
class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.points, required this.streak});

  final List<ProgressPoint> points;
  final int streak;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final minutes = points.fold<int>(0, (s, p) => s + p.minutes);
    final accuracy = points.isEmpty ? null : points.last.accuracy;
    final delta = points.length < 2 ? null : points.last.accuracy - points.first.accuracy;
    Widget stat(String label, String value, {Color? color, String? note}) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: monoStyle(fontSize: 26, fontWeight: FontWeight.w700, color: color ?? c.text),
          ),
          const SizedBox(height: 2),
          Text(
            note == null ? label : '$label · $note',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.text.bodySmall?.copyWith(color: c.textMuted),
          ),
        ],
      ),
    );
    return AppCard(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              stat(
                'Accuracy',
                accuracy == null ? '–' : '$accuracy',
                color: accuracy == null ? null : c.score(accuracy),
                note: delta == null ? null : '${delta >= 0 ? '+' : ''}$delta',
              ),
              stat('Minutes', '$minutes'),
              stat('Day streak', '$streak'),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          AccuracyChart(points: points, height: 150),
        ],
      ),
    );
  }
}
