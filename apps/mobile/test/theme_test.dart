import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:songmate/api/api_client.dart';
import 'package:songmate/api/kv_store.dart';
import 'package:songmate/state/app_store.dart';
import 'package:songmate/ui/theme.dart';

void main() {
  setUpAll(() => useGoogleFonts = false);

  group('theme mode', () {
    test('parse defaults to light', () {
      expect(AppThemeMode.parse(null), AppThemeMode.light);
      expect(AppThemeMode.parse('nonsense'), AppThemeMode.light);
      expect(AppThemeMode.parse('dark'), AppThemeMode.dark);
      expect(AppThemeMode.parse('system'), AppThemeMode.system);
    });

    test('setThemeMode persists and survives a restart', () async {
      final storage = MemoryKeyValueStore();
      AppStore make() => AppStore(
        api: ApiClient(baseUrl: 'http://api.test', httpClient: MockClient((_) async => http.Response('null', 401))),
        storage: storage,
      );
      final store = make();
      expect(store.themeMode, AppThemeMode.light);
      store.setThemeMode(AppThemeMode.dark);
      expect(store.themeMode, AppThemeMode.dark);
      expect(await storage.get(AppStore.themeModeKey), 'dark');
      final restarted = make();
      await restarted.init();
      expect(restarted.themeMode, AppThemeMode.dark);
    });
  });

  group('palette', () {
    test('web tokens', () {
      expect(AppPalette.light.bg, const Color(0xFFF4F1EA));
      expect(AppPalette.light.accent, const Color(0xFFBD3F19));
      expect(AppPalette.dark.bg, const Color(0xFF141210));
      expect(AppPalette.dark.accent, const Color(0xFFF0703F));
    });

    test('buildTheme carries the palette as an extension', () {
      final light = buildTheme(Brightness.light);
      final dark = buildTheme(Brightness.dark);
      expect(light.brightness, Brightness.light);
      expect(light.extension<AppPalette>(), AppPalette.light);
      expect(dark.extension<AppPalette>(), AppPalette.dark);
      expect(light.scaffoldBackgroundColor, AppPalette.light.bg);
    });

    testWidgets('ForceDarkTheme pins a subtree to dark', (tester) async {
      late AppPalette outer, inner;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Builder(
            builder: (context) {
              outer = context.colors;
              return ForceDarkTheme(
                child: Builder(
                  builder: (context) {
                    inner = context.colors;
                    return const SizedBox();
                  },
                ),
              );
            },
          ),
        ),
      );
      expect(outer.isDark, isFalse);
      expect(inner.isDark, isTrue);
    });
  });
}
