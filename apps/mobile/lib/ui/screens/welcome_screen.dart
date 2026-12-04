import 'package:flutter/material.dart';

import '../../core/core.dart';
import '../../state/app_store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/theme_toggle.dart';
import 'auth_screen.dart';
import 'voice_test_screen.dart';

/// First-run intro: what SongMate does, then into the voice test.
/// Mirrors the web landing page (apps/web/src/app/page.tsx).
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: IntrinsicHeight(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: AppSpacing.sm),
                    Row(
                      children: [
                        // Takes the room left by the buttons; shrinks on very narrow phones.
                        const Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FittedBox(fit: BoxFit.scaleDown, child: AppLogo(byline: true)),
                          ),
                        ),
                        TextButton(
                          onPressed: () => AppScope.read(context).completeOnboarding(),
                          child: const Text('Skip for now'),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        const ThemeModeToggle(),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xxl),
                    Text(
                      'Turn your thoughts into a song, then sing it as a duet.',
                      style: context.text.displaySmall?.copyWith(fontSize: 34, height: 1.05),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    Text(
                      'Type a feeling. Melody writes the song, sings the other part with you, '
                      'and scores your pitch and timing against your own vocal range.',
                      style: context.text.bodyLarge?.copyWith(color: c.textMuted, height: 1.5),
                    ),
                    const SizedBox(height: AppSpacing.xl),
                    const _SampleTake(),
                    const SizedBox(height: AppSpacing.xl),
                    const _Step(
                      label: 'write',
                      title: 'Say what\'s on your mind',
                      text: 'A sentence is enough. Pick a mood, a genre and a language.',
                    ),
                    const _Step(
                      label: 'sing',
                      title: 'Sing the duet with an AI partner',
                      text: 'Take the male or female part. Your partner sings the rest.',
                    ),
                    const _Step(
                      label: 'coach',
                      title: 'Get coached on every take',
                      text: 'A score, a verdict for every line and a short practice plan.',
                      last: true,
                    ),
                    const Spacer(),
                    const SizedBox(height: AppSpacing.xl),
                    PrimaryButton(
                      label: 'Get started',
                      icon: Icons.arrow_forward_rounded,
                      onPressed: () => pushPage(context, const VoiceTestScreen(onboarding: true)),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      'Starts with a 1-minute voice test to find your range.',
                      textAlign: TextAlign.center,
                      style: context.text.bodySmall?.copyWith(color: c.textFaint),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Center(
                      child: TextButton(
                        onPressed: () => pushPage(context, const AuthScreen()),
                        child: Text.rich(
                          TextSpan(
                            text: 'I already have an account · ',
                            children: [
                              TextSpan(
                                text: 'Sign in',
                                style: TextStyle(color: c.accent),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A small, static take summary (the web landing's "Feedback on every
/// line" card): song + scores header, then a few line verdicts.
class _SampleTake extends StatelessWidget {
  const _SampleTake();

  static const _lines = [
    ('Tu jo paas ho, sab kuch haseen', Part.both, Verdict.great, 92),
    ('Every moment feels like a dream', Part.female, Verdict.sharp, 71),
    ('Saath chalein hum, door kahin', Part.both, Verdict.late, 64),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final meta = monoStyle(fontSize: 11.5, color: c.textMuted);
    return Container(
      decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(AppRadius.lg)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    text: 'Saath Chalein',
                    style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                    children: [
                      TextSpan(
                        text: '  · take 3 · female part',
                        style: TextStyle(color: c.textMuted, fontWeight: FontWeight.w400),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                Text.rich(
                  TextSpan(
                    style: meta,
                    children: [
                      const TextSpan(text: 'overall '),
                      TextSpan(
                        text: '78',
                        style: TextStyle(color: c.text),
                      ),
                      const TextSpan(text: '   pitch 74   timing 86'),
                    ],
                  ),
                ),
              ],
            ),
          ),
          for (final (line, part, verdict, score) in _lines)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.separator, width: 0.5)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(color: c.part(part), shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      line,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Text(
                    verdict.name,
                    style: monoStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: c.verdict(verdict)),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 30,
                    child: Text('$score%', textAlign: TextAlign.right, style: meta),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// One row of the "how it works" list: mono label, title, muted body,
/// separated by hairlines.
class _Step extends StatelessWidget {
  const _Step({required this.label, required this.title, required this.text, this.last = false});

  final String label;
  final String title;
  final String text;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final line = BorderSide(color: c.border);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        border: Border(top: line, bottom: last ? line : BorderSide.none),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 56,
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(label, style: monoStyle(fontSize: 11.5, color: c.textMuted)),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.text.titleMedium),
                const SizedBox(height: 2),
                Text(text, style: context.text.bodySmall?.copyWith(color: c.textMuted, height: 1.45)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
