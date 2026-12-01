import 'package:flutter/material.dart';

import '../../audio/mic_pitch.dart';
import '../theme.dart';
import 'common.dart';

/// Card shown when the microphone is denied or unavailable.
class MicBlockedCard extends StatelessWidget {
  const MicBlockedCard({super.key, required this.result, required this.onRetry, this.onSkip});

  final MicStartResult result;
  final VoidCallback onRetry;
  final VoidCallback? onSkip;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final denied = result == MicStartResult.denied;
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconBadge(Icons.mic_off_rounded, color: c.warning, size: 48),
          const SizedBox(height: AppSpacing.lg),
          Text(
            denied ? 'SongMate needs your mic' : 'Microphone not available',
            style: context.text.titleLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            denied
                ? 'We only listen while this screen is open, to detect your pitch. '
                      'Allow microphone access in Settings, then try again.'
                : 'We couldn\'t start the microphone. Check that no other app is using it and try again.',
            style: context.text.bodyMedium?.copyWith(color: c.textMuted),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.xl),
          if (denied) ...[
            PrimaryButton(label: 'Open settings', icon: Icons.settings_outlined, onPressed: MicPitchStream.openSettings),
            const SizedBox(height: AppSpacing.md),
          ],
          GhostButton(label: 'Try again', icon: Icons.refresh_rounded, onPressed: onRetry),
          if (onSkip != null) ...[
            const SizedBox(height: AppSpacing.sm),
            TextButton(
              onPressed: onSkip,
              child: Text('Skip for now', style: TextStyle(color: c.textMuted)),
            ),
          ],
        ],
      ),
    );
  }
}

/// Small "use headphones" hint row.
class OnboardingHint extends StatelessWidget {
  const OnboardingHint({super.key, required this.icon, required this.text, this.color});

  final IconData icon;
  final String text;

  /// Defaults to the muted text colour.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final color = this.color ?? context.colors.textMuted;
    return Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: context.text.bodySmall?.copyWith(color: color))),
      ],
    );
  }
}
