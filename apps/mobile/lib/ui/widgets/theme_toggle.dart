import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../state/app_store.dart';
import '../theme.dart';
import 'common.dart';

/// Light/dark switch as a 36px icon button (moon in light, sun in dark),
/// like the web's ThemeToggle. With [withLabel] it also shows
/// "Dark mode" / "Light mode". Tapping picks the opposite of what is showing,
/// so it also leaves "system" mode.
class ThemeModeToggle extends StatelessWidget {
  const ThemeModeToggle({super.key, this.withLabel = false});

  final bool withLabel;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final c = context.colors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final label = dark ? 'Light mode' : 'Dark mode';
    return Semantics(
      button: true,
      label: dark ? 'Switch to light mode' : 'Switch to dark mode',
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.md),
          onTap: () {
            HapticFeedback.selectionClick();
            store.setThemeMode(dark ? AppThemeMode.light : AppThemeMode.dark);
          },
          child: SizedBox(
            height: 36,
            width: withLabel ? null : 36,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: withLabel ? 10 : 0),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined, size: 19, color: c.textMuted),
                  if (withLabel) ...[
                    const SizedBox(width: 8),
                    Text(label, style: context.text.labelLarge?.copyWith(color: c.textMuted)),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Three-way appearance picker (System / Light / Dark) for Profile/Settings.
class ThemeModeSelector extends StatelessWidget {
  const ThemeModeSelector({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    return SegmentedControl<AppThemeMode>(
      segments: const [
        Segment(AppThemeMode.light, 'Light', icon: Icons.light_mode_outlined),
        Segment(AppThemeMode.dark, 'Dark', icon: Icons.dark_mode_outlined),
        Segment(AppThemeMode.system, 'System', icon: Icons.brightness_auto_outlined),
      ],
      selected: store.themeMode,
      onChanged: store.setThemeMode,
    );
  }
}
