import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api/api_client.dart';
import 'api/api_config.dart';
import 'api/kv_store.dart';
import 'state/app_store.dart';
import 'ui/screens/shell.dart';
import 'ui/screens/welcome_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Re-applied by PaletteSync whenever the theme flips.
  SystemChrome.setSystemUIOverlayStyle(systemBarsFor(AppPalette.light));
  final storage = PrefsKeyValueStore();
  // A server address set in Profile → Server wins over the build's default.
  final savedApi = await storage.get(apiBaseUrlKey);
  final store = AppStore(
    api: ApiClient(baseUrl: defaultApiBaseUrl(savedApi), storage: storage),
    storage: storage,
  );
  // Restores the saved session, then loads songs, takes, plan and progress.
  store.init();
  runApp(SongMateApp(store: store));
}

class SongMateApp extends StatelessWidget {
  const SongMateApp({super.key, required this.store});

  final AppStore store;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      store: store,
      child: Builder(
        builder: (context) => MaterialApp(
          title: 'SongMate',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark),
          themeMode: switch (AppScope.of(context).themeMode) {
            AppThemeMode.system => ThemeMode.system,
            AppThemeMode.light => ThemeMode.light,
            AppThemeMode.dark => ThemeMode.dark,
          },
          // Instant switch: the AppColors getters flip at once, so a lerped
          // ThemeData would briefly disagree with them.
          themeAnimationDuration: Duration.zero,
          builder: (context, child) => PaletteSync(child: child!),
          home: const _Root(),
        ),
      ),
    );
  }
}

/// Shows onboarding until it is completed, then the main tab shell.
class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 450),
      child: !store.booted
          ? ColoredBox(key: const ValueKey('boot'), color: context.colors.bg, child: const SizedBox.expand())
          : store.onboarded
          ? const MainShell(key: ValueKey('shell'))
          : const WelcomeScreen(key: ValueKey('welcome')),
    );
  }
}
