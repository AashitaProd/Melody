import 'package:flutter/material.dart';

import '../../../core/core.dart';
import '../../../state/app_store.dart';
import '../../theme.dart';
import '../common.dart';

/// The part a song opens with in the studio when nothing was picked yet
/// (web `defaultChoice`): a solo song is sung solo, a duet by the part that
/// suits the voice profile.
SingChoice defaultChoiceFor(Song song, VoiceProfile? profile) =>
    song.isDuet ? suggestedChoice(profile) : SingChoice.solo;

/// Short absolute date, e.g. "Nov 4" (web `formatDate`).
String shortDate(String iso) {
  final d = DateTime.tryParse(iso);
  if (d == null) return iso.length >= 10 ? iso.substring(0, 10) : iso;
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final u = d.toUtc();
  return '${months[u.month - 1]} ${u.day}';
}

/// A quiet placeholder block that gently pulses while content loads
/// (web `Skeleton`).
class SkeletonBox extends StatefulWidget {
  const SkeletonBox({super.key, this.width, this.height = 16, this.radius = UiRadius.card});

  final double? width;
  final double height;
  final double radius;

  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Reduced motion (and widget tests with animations off): a still block.
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final box = Container(
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(widget.radius)),
    );
    return Semantics(
      label: 'Loading',
      child: still
          ? box
          : FadeTransition(
              opacity: Tween<double>(begin: 1, end: 0.55).animate(CurvedAnimation(parent: _pulse, curve: Curves.easeInOut)),
              child: box,
            ),
    );
  }
}

/// A one-line error inside a page section with a Retry link (web
/// `InlineError`): used where the rest of the page still works.
class InlineError extends StatefulWidget {
  const InlineError({super.key, required this.error, this.onRetry});

  final Object error;
  final Future<void> Function()? onRetry;

  @override
  State<InlineError> createState() => _InlineErrorState();
}

class _InlineErrorState extends State<InlineError> {
  bool _busy = false;

  Future<void> _retry() async {
    setState(() => _busy = true);
    try {
      await widget.onRetry!();
    } catch (_) {
      // The caller's resource keeps the new error.
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Notice(
      tone: NoticeTone.error,
      child: Row(
        children: [
          Expanded(child: Text(errorText(widget.error))),
          if (widget.onRetry != null) ...[
            const SizedBox(width: AppSpacing.sm),
            TextButton.icon(
              onPressed: _busy ? null : _retry,
              style: TextButton.styleFrom(
                foregroundColor: c.accent,
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                visualDensity: VisualDensity.compact,
              ),
              icon: _busy
                  ? SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: c.accent))
                  : const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Retry'),
            ),
          ],
        ],
      ),
    );
  }
}
