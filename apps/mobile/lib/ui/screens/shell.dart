import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../state/app_store.dart';
import '../tabs.dart';
import '../theme.dart';
import 'create_screen.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'profile_screen.dart';
import 'search_screen.dart';
import 'tools/tools_screen.dart';

/// Bottom-nav shell: Home, Search, Create, Tools, Library, Profile (see [AppTab]).
class MainShell extends StatelessWidget {
  const MainShell({super.key});

  static const _tabs = [
    (AppTab.home, Icons.home_outlined, Icons.home_rounded, 'Home'),
    (AppTab.search, Icons.search_rounded, Icons.search_rounded, 'Search'),
    (AppTab.create, Icons.add_circle_outline_rounded, Icons.add_circle_rounded, 'Create'),
    (AppTab.tools, Icons.tune_rounded, Icons.tune_rounded, 'Tools'),
    (AppTab.library, Icons.library_music_outlined, Icons.library_music_rounded, 'Library'),
    (AppTab.profile, Icons.person_outline_rounded, Icons.person_rounded, 'Profile'),
  ];

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final c = context.colors;
    final tab = store.tab;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: systemBarsFor(c),
      child: Scaffold(
        backgroundColor: c.bg,
        body: SafeArea(
          bottom: false,
          child: IndexedStack(
            index: tab,
            children: const [HomeScreen(), SearchScreen(), CreateScreen(), ToolsScreen(), LibraryScreen(), ProfileScreen()],
          ),
        ),
        // Page-coloured bar with a hairline on top, like Apple Music's tab bar.
        bottomNavigationBar: DecoratedBox(
          decoration: BoxDecoration(
            color: c.bg,
            border: Border(top: BorderSide(color: c.separator, width: 0.5)),
          ),
          child: SafeArea(
            top: false,
            child: SizedBox(
              height: 58,
              child: Row(
                children: [
                  for (final t in _tabs)
                    Expanded(
                      child: _NavItem(
                        icon: t.$2,
                        activeIcon: t.$3,
                        label: t.$4,
                        selected: tab == t.$1,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          store.setTab(t.$1);
                        },
                      ),
                    ),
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
    final color = selected ? c.accent : c.textFaint;
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(selected ? activeIcon : icon, color: color, size: 25),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.fade,
              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: color),
            ),
          ],
        ),
      ),
    );
  }
}
