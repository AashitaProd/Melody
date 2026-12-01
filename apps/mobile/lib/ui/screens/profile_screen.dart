import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/core.dart';
import '../../state/app_store.dart';
import '../theme.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import '../widgets/range_strip.dart';
import '../widgets/theme_toggle.dart';
import 'auth_screen.dart';
import 'voice_test_screen.dart';

/// Profile tab: voice profile, progress, plan and settings.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  // Local-only settings for the preview.
  bool _notifications = true;
  bool _headphonesReminder = true;
  bool _deleting = false;
  bool _signingOut = false;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final c = context.colors;
    final profile = store.profile;
    final progress = store.progress;
    final last14 = progress.length > 14 ? progress.sublist(progress.length - 14) : progress;
    final totalMin = last14.fold<int>(0, (s, p) => s + p.minutes);
    final accDelta = last14.length < 2 ? 0 : last14.last.accuracy - last14.first.accuracy;
    final bottomPad = 60 + MediaQuery.paddingOf(context).bottom + AppSpacing.xl;

    final progressRes = store.progressRes;
    return ColoredBox(
      color: c.bg,
      child: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: c.accent,
          backgroundColor: c.card,
          onRefresh: store.refreshAll,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.xl, AppSpacing.lg, bottomPad),
            children: [
              // The plan badge and Plan section only show while billing is on.
              _Header(
                name: store.userName,
                plan: store.billingEnabled ? store.plan : null,
                profile: profile,
                streak: store.streakDays,
              ),
              const SizedBox(height: AppSpacing.xl),
              _AccountCard(
                signedIn: store.signedIn,
                email: store.email,
                busy: _signingOut,
                onSignIn: () => pushPage(context, const AuthScreen()),
                onSignUp: () => pushPage(context, const AuthScreen(signUp: true)),
                onSignOut: () => _confirmSignOut(context),
              ),
              const SizedBox(height: AppSpacing.lg),
              if (profile == null)
                AppCard(
                  child: EmptyState(
                    icon: Icons.graphic_eq_rounded,
                    title: 'No voice profile yet',
                    message:
                        'Take the 1-minute voice test so SongMate can pick keys, parts and exercises for your voice.',
                    action: PrimaryButton(
                      label: 'Take voice test',
                      icon: Icons.mic_none_rounded,
                      expand: false,
                      onPressed: () => pushPage(context, const VoiceTestScreen()),
                    ),
                  ),
                )
              else ...[
                _VoiceCard(
                  profile: profile,
                  consentUpload: store.consentUploadState,
                  onRetryConsent: store.retryConsentUpload,
                  onRetake: () => pushPage(context, const VoiceTestScreen()),
                ),
                const SizedBox(height: AppSpacing.lg),
                _StatGrid(
                  stats: [
                    ('Pitch accuracy', '${profile.accuracy}', '/100', c.score(profile.accuracy)),
                    ('Stability', '${profile.stability}', '/100', c.score(profile.stability)),
                    ('Streak', '${store.streakDays}', ' days', null),
                    ('Practised', '$totalMin', ' min / 2 wks', null),
                  ],
                ),
              ],
              const SizedBox(height: AppSpacing.xxl),
              SectionHeader(
                'Last 14 days',
                subtitle: '$totalMin min practised · accuracy ${accDelta >= 0 ? '+' : ''}$accDelta',
              ),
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
              else ...[
                AppCard(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.sm, AppSpacing.lg, AppSpacing.lg, AppSpacing.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(left: AppSpacing.sm, bottom: AppSpacing.md),
                        child: _ChartHead(
                          title: 'Pitch accuracy',
                          value: last14.isEmpty ? '–' : '${last14.last.accuracy}',
                          unit: '/100',
                        ),
                      ),
                      // Too few points shows a text hint: line it up with the title.
                      Padding(
                        padding: EdgeInsets.only(left: last14.length < 2 ? AppSpacing.sm : 0),
                        child: AccuracyChart(points: last14, height: 170),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                AppCard(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, AppSpacing.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _ChartHead(title: 'Practice minutes', value: '$totalMin', unit: ' min'),
                      const SizedBox(height: AppSpacing.md),
                      MinutesChart(points: last14, height: 110),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.xxl),
              if (store.billingEnabled && store.billing != null) ...[
                const SectionHeader('Plan'),
                _PlanCard(billing: store.billing!),
                const SizedBox(height: AppSpacing.xxl),
              ],
              const SectionHeader('Settings'),
              AppCard(
                padding: EdgeInsets.zero,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('Appearance', style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                          const SizedBox(height: 2),
                          Text('Saved on this device.', style: context.text.bodySmall?.copyWith(color: c.textMuted)),
                          const SizedBox(height: AppSpacing.md),
                          const ThemeModeSelector(),
                        ],
                      ),
                    ),
                    _RowDivider(),
                    _SwitchRow(
                      icon: Icons.headphones_outlined,
                      title: 'Headphones reminder',
                      subtitle: 'Remind me before singing sessions',
                      value: _headphonesReminder,
                      onChanged: (v) => setState(() => _headphonesReminder = v),
                    ),
                    _RowDivider(),
                    _SwitchRow(
                      icon: Icons.notifications_none_rounded,
                      title: 'Daily practice reminder',
                      subtitle: 'A nudge to keep your streak',
                      value: _notifications,
                      onChanged: (v) => setState(() => _notifications = v),
                    ),
                    _RowDivider(),
                    _LinkRow(
                      icon: Icons.mic_none_rounded,
                      title: 'Retake voice test',
                      onTap: () => pushPage(context, const VoiceTestScreen()),
                    ),
                    _RowDivider(),
                    _LinkRow(
                      icon: Icons.shield_outlined,
                      title: 'Privacy',
                      subtitle: 'Pitch is detected on your phone; your voice profile is saved to your account',
                      onTap: () => _showPrivacy(context),
                    ),
                    _RowDivider(),
                    _LinkRow(
                      icon: Icons.dns_outlined,
                      title: 'Server',
                      subtitle: store.api.baseUrl,
                      onTap: () => _editServer(context),
                    ),
                    if (profile != null) ...[
                      _RowDivider(),
                      _LinkRow(
                        icon: Icons.delete_outline_rounded,
                        title: _deleting ? 'Deleting voice data…' : 'Delete my voice data',
                        color: c.danger,
                        onTap: _deleting ? () {} : () => _confirmDelete(context),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
              Center(
                child: Text('SongMate preview · v0.1', style: context.text.bodySmall?.copyWith(color: c.textFaint)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmSignOut(BuildContext context) async {
    final store = AppScope.read(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text(
          'Your songs, takes and voice profile stay on your account. Sign in again to get them back.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Sign out')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    setState(() => _signingOut = true);
    try {
      await store.signOut();
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Signed out. You can keep going as a guest.')));
      }
    } on ApiException catch (e) {
      if (context.mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  /// Lets testers point the app at another API (e.g. a new tunnel address).
  /// The address is used from the next launch.
  Future<void> _editServer(BuildContext context) async {
    final store = AppScope.read(context);
    final ctrl = TextEditingController(text: store.api.baseUrl);
    String? error;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          title: const Text('Server address'),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: InputDecoration(hintText: 'https://….trycloudflare.com', errorText: error),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await store.saveApiBaseUrl(null);
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: const Text('Reset'),
            ),
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            TextButton(
              onPressed: () async {
                try {
                  await store.saveApiBaseUrl(ctrl.text);
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } on FormatException catch (e) {
                  setDialog(() => error = e.message);
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (saved == true && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Saved. Close and reopen SongMate to connect to it.')));
    }
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final store = AppScope.read(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete voice data?'),
        content: const Text(
          'This removes your voice profile, range and consent recording. '
          'Your songs and takes stay. You can retake the voice test any time.',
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
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Voice data deleted.')));
      }
    } on ApiException catch (e) {
      if (context.mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  void _showPrivacy(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Your voice, your data', style: ctx.text.titleLarge),
              const SizedBox(height: AppSpacing.md),
              for (final t in const [
                'Pitch is detected on your phone while a singing screen is open.',
                'Your voice profile (range, voice type and scores) is saved on the SongMate server so your coach plan follows you.',
                'Your consent-phrase recording is saved with it to prove the profile is yours, and is deleted with your voice data.',
                'You can delete your voice data any time from Profile.',
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Icon(Icons.check_circle_outline_rounded, color: ctx.colors.success, size: 16),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(t, style: ctx.text.bodyMedium?.copyWith(color: ctx.colors.textMuted)),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.name, required this.plan, required this.profile, required this.streak});

  final String name;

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
          width: 56,
          height: 56,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: c.accentSoft,
            border: Border.all(color: c.tint(c.accent, 25)),
          ),
          child: Text(
            name.isEmpty ? '?' : name[0].toUpperCase(),
            style: displayStyle(fontSize: 22, fontWeight: FontWeight.w700, color: c.accent),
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
                    child: Text(name, overflow: TextOverflow.ellipsis, style: context.text.headlineSmall),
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
                  Icon(Icons.local_fire_department_outlined, size: 15, color: c.accent3),
                  const SizedBox(width: 2),
                  Text('$streak days', style: monoStyle(fontSize: 12.5, color: c.textMuted)),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({
    required this.signedIn,
    required this.email,
    required this.busy,
    required this.onSignIn,
    required this.onSignUp,
    required this.onSignOut,
  });

  final bool signedIn;
  final String? email;
  final bool busy;
  final VoidCallback onSignIn;
  final VoidCallback onSignUp;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (signedIn) {
      return AppCard(
        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.sm, AppSpacing.md),
        child: Row(
          children: [
            Icon(Icons.verified_user_outlined, color: c.success, size: 20),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Signed in', style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                  Text(
                    email ?? '',
                    overflow: TextOverflow.ellipsis,
                    style: context.text.bodySmall?.copyWith(color: c.textMuted),
                  ),
                ],
              ),
            ),
            TextButton.icon(
              onPressed: busy ? null : onSignOut,
              style: TextButton.styleFrom(foregroundColor: c.text),
              icon: const Icon(Icons.logout_rounded, size: 16),
              label: Text(busy ? 'Signing out…' : 'Sign out'),
            ),
          ],
        ),
      );
    }
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'You\'re using SongMate as a guest',
            style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            'Create an account to keep your songs, takes and voice profile.',
            style: context.text.bodySmall?.copyWith(color: c.textMuted),
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: GhostButton(label: 'Sign in', icon: Icons.login_rounded, height: 44, onPressed: onSignIn),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: PrimaryButton(
                  label: 'Sign up',
                  icon: Icons.person_add_alt_outlined,
                  height: 44,
                  onPressed: onSignUp,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _VoiceCard extends StatelessWidget {
  const _VoiceCard({required this.profile, required this.onRetake, this.consentUpload, this.onRetryConsent});

  final VoiceProfile profile;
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
                child: Text('Your voice', style: context.text.bodySmall?.copyWith(color: c.textMuted)),
              ),
              if (p.consentVerified) AppBadge('Verified', color: c.success, icon: Icons.verified_outlined),
            ],
          ),
          const SizedBox(height: 4),
          Text(voiceTypeRanges[p.voiceType]!.label, style: displayStyle(fontSize: 36, color: c.text, height: 1.1)),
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
              GhostButton(label: 'Retake', icon: Icons.refresh_rounded, height: 36, expand: false, onPressed: onRetake),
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
          ],
        ],
      ),
    );
  }
}

/// 2×2 stat tiles joined by hairlines (web `grid gap-px bg-line`).
class _StatGrid extends StatelessWidget {
  const _StatGrid({required this.stats});

  /// (label, value, unit, value colour).
  final List<(String, String, String, Color?)> stats;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget tile((String, String, String, Color?) s) => Container(
      color: c.card,
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            s.$1,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.text.bodySmall?.copyWith(color: c.textMuted),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: s.$2,
                    style: monoStyle(fontSize: 24, fontWeight: FontWeight.w600, color: s.$4 ?? c.text),
                  ),
                  TextSpan(
                    text: s.$3,
                    style: context.text.bodySmall?.copyWith(color: c.textMuted, fontWeight: FontWeight.w500),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    final rows = <Widget>[];
    for (var i = 0; i < stats.length; i += 2) {
      if (i > 0) rows.add(const SizedBox(height: 1));
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: tile(stats[i])),
              const SizedBox(width: 1),
              Expanded(child: i + 1 < stats.length ? tile(stats[i + 1]) : ColoredBox(color: c.card)),
            ],
          ),
        ),
      );
    }
    return Container(
      decoration: BoxDecoration(
        color: c.border,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: c.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: rows),
    );
  }
}

/// Chart card heading: title + "Last 14 days" on the left, mono value on the right.
class _ChartHead extends StatelessWidget {
  const _ChartHead({required this.title, required this.value, required this.unit});

  final String title;
  final String value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
              Text('Last 14 days', style: context.text.bodySmall?.copyWith(color: c.textMuted)),
            ],
          ),
        ),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: value,
                style: monoStyle(fontSize: 22, fontWeight: FontWeight.w600, color: c.text),
              ),
              TextSpan(text: unit),
            ],
          ),
          style: context.text.bodySmall?.copyWith(color: c.textMuted, fontWeight: FontWeight.w500),
        ),
      ],
    );
  }
}

class _RowDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Divider(height: 1, thickness: 1, color: context.colors.border);
}

/// Plan and credits. Only shown while billing is on. Payments aren't live
/// yet, so the upgrade button is disabled and shows no price.
class _PlanCard extends StatelessWidget {
  const _PlanCard({required this.billing});

  final BillingInfo billing;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (billing.isPro || billing.unlimited) {
      return AppCard(
        child: Row(
          children: [
            IconBadge(Icons.workspace_premium_outlined, color: c.accent3),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('SongMate Pro', style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                  Text('Unlimited songs', style: context.text.bodySmall?.copyWith(color: c.textMuted)),
                ],
              ),
            ),
          ],
        ),
      );
    }
    final credits = billing.songCredits;
    final reset = billing.creditsResetAt;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(
                      TextSpan(
                        children: [
                          const TextSpan(text: 'Free plan · '),
                          TextSpan(
                            text: '$credits',
                            style: monoStyle(fontSize: 15, fontWeight: FontWeight.w600),
                          ),
                          const TextSpan(text: ' left'),
                        ],
                      ),
                      style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${billing.dailyFreeCredits} free songs a day'
                      '${reset != null ? ', next top-up ${formatResetTime(reset)}' : ''}',
                      style: context.text.bodySmall?.copyWith(color: c.textMuted),
                    ),
                  ],
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < billing.dailyFreeCredits.clamp(1, 10); i++)
                    Container(
                      margin: const EdgeInsets.only(left: 4),
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: i < credits ? c.accent : c.border),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          // No checkout yet (payments aren't integrated): the plan only changes on the server.
          GhostButton(label: 'Upgrade to Pro (coming soon)', onPressed: null, color: c.textFaint),
        ],
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      type: MaterialType.transparency,
      child: SwitchListTile(
        value: value,
        onChanged: (v) {
          HapticFeedback.selectionClick();
          onChanged(v);
        },
        contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        secondary: Icon(icon, color: c.textMuted, size: 20),
        title: Text(title, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle, style: context.text.bodySmall?.copyWith(color: c.textMuted)),
      ),
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({required this.icon, required this.title, required this.onTap, this.subtitle, this.color});

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Transparent Material so the tap ripple paints above the card's colour.
    return Material(
      type: MaterialType.transparency,
      child: ListTile(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        leading: Icon(icon, color: color ?? c.textMuted, size: 20),
        title: Text(
          title,
          style: context.text.titleSmall?.copyWith(color: color ?? c.text, fontWeight: FontWeight.w600),
        ),
        subtitle: subtitle == null
            ? null
            : Text(subtitle!, style: context.text.bodySmall?.copyWith(color: c.textMuted)),
        trailing: Icon(Icons.chevron_right_rounded, color: color ?? c.textFaint, size: 20),
      ),
    );
  }
}
