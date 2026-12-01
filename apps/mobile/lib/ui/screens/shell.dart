import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../state/app_store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/theme_toggle.dart';
import 'coach_screen.dart';
import 'create_screen.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'profile_screen.dart';

/// Bottom-nav shell: Home, Create, Library, Coach, Profile.
class MainShell extends StatelessWidget {
  const MainShell({super.key});

  static const _tabs = [
    (Icons.home_outlined, Icons.home_outlined, 'Home'),
    (Icons.add_circle_outline_rounded, Icons.add_circle_outline_rounded, 'Create'),
    (Icons.library_music_outlined, Icons.library_music_outlined, 'Library'),
    (Icons.school_outlined, Icons.school_outlined, 'Coach'),
    (Icons.person_outline_rounded, Icons.person_outline_rounded, 'Profile'),
  ];

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final c = context.colors;
    final tab = store.tab;
    return Scaffold(
      extendBody: true,
      appBar: const _TopBar(),
      body: IndexedStack(
        index: tab,
        children: const [HomeScreen(), CreateScreen(), LibraryScreen(), CoachScreen(), ProfileScreen()],
      ),
      // Solid page colour with a hairline top border, like the web's bottom nav.
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: c.bg,
          border: Border(top: BorderSide(color: c.border)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 60,
            child: Row(
              children: [
                for (var i = 0; i < _tabs.length; i++)
                  Expanded(
                    child: _NavItem(
                      icon: _tabs[i].$1,
                      activeIcon: _tabs[i].$2,
                      label: _tabs[i].$3,
                      selected: tab == i,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        store.setTab(i);
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Slim top bar (web `MobileTopBar`): logo on the left, theme toggle on the right.
class _TopBar extends StatelessWidget implements PreferredSizeWidget {
  const _TopBar();

  @override
  Size get preferredSize => const Size.fromHeight(52);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: systemBarsFor(c),
      child: Container(
        decoration: BoxDecoration(
          color: c.bg,
          border: Border(bottom: BorderSide(color: c.border)),
        ),
        child: SafeArea(
          bottom: false,
          child: SizedBox(
            height: 52,
            child: Padding(
              padding: const EdgeInsets.only(left: AppSpacing.lg, right: AppSpacing.sm),
              child: Row(
                children: [
                  Semantics(label: 'SongMate', child: const AppLogo()),
                  const Spacer(),
                  const ThemeModeToggle(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      selected: selected,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(selected ? activeIcon : icon, color: selected ? c.accent : c.textFaint, size: 22),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.fade,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: selected ? c.text : c.textFaint,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
