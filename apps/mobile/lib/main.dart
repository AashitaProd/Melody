import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api/api_client.dart';
import 'api/api_config.dart';
import 'api/kv_store.dart';
import 'state/app_store.dart';
import 'ui/screens/shell.dart';
import 'ui/screens/welcome_screen.dart';
import 'ui/theme.dart';
import 'ui/widgets/common.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Re-applied by PaletteSync whenever the theme flips.
  SystemChrome.setSystemUIOverlayStyle(systemBarsFor(UiPalette.light));
  final storage = PrefsKeyValueStore();
  // A server address set in Profile → Server wins over the build's default.
  final savedApi = await storage.get(apiBaseUrlKey);
  final store = AppStore(
    api: ApiClient(baseUrl: defaultApiBaseUrl(savedApi), storage: storage, deviceGuest: true),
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
          title: 'Melody',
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

/// Shows the splash while the store boots (and for at least [_splashMin], so
/// "Melody by Aashita" can be read), then onboarding until it is completed,
/// then the main tab shell.
class _Root extends StatefulWidget {
  const _Root();

  @override
  State<_Root> createState() => _RootState();
}

const _splashMin = Duration(milliseconds: 800);

class _RootState extends State<_Root> {
  bool _splashDone = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(_splashMin, () {
      if (mounted) setState(() => _splashDone = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 450),
      child: !store.booted || !_splashDone
          ? const _Splash(key: ValueKey('boot'))
          : store.onboarded
          ? const MainShell(key: ValueKey('shell'))
          : const WelcomeScreen(key: ValueKey('welcome')),
    );
  }
}

/// The 96px icon exactly where the native launch screen puts it (centred), with
/// "Melody / by Aashita" underneath.
class _Splash extends StatelessWidget {
  const _Splash({super.key});

  static const _mark = 96.0;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Material, not a bare ColoredBox: it gives the text its default style.
    return Material(
      color: c.bg,
      child: Center(
        child: SizedBox(
          width: 280,
          height: _mark,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.topCenter,
            children: [
              const AppMark(size: _mark),
              Positioned(
                top: _mark + 20,
                left: 0,
                right: 0,
                child: Semantics(
                  label: 'Melody by Aashita',
                  excludeSemantics: true,
                  child: Column(
                    children: [
                      Text('Melody', style: displayStyle(fontSize: 30, color: c.text, height: 1.1).copyWith(letterSpacing: -0.6)),
                      const SizedBox(height: 4),
                      Text(
                        'by Aashita',
                        style: context.text.bodyMedium?.copyWith(color: c.textMuted, fontWeight: FontWeight.w500, letterSpacing: 0.3),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
