import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:songmate/api/api_client.dart';
import 'package:songmate/api/kv_store.dart';
import 'package:songmate/state/app_store.dart';
import 'package:songmate/ui/screens/auth_screen.dart';
import 'package:songmate/ui/screens/welcome_screen.dart';
import 'package:songmate/ui/theme.dart';
import 'package:songmate/ui/widgets/common.dart';

/// "Melody by Aashita" before the app proper (welcome, sign-in); just "Melody" inside it.
Future<void> _pump(WidgetTester tester, Widget child) async {
  // A small phone (320pt wide), so a too-wide header overflows and fails the test.
  tester.view.physicalSize = const Size(960, 1800);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final store = AppStore(api: ApiClient(baseUrl: 'http://api.test'), storage: MemoryKeyValueStore());
  await tester.pumpWidget(
    AppScope(
      store: store,
      child: MaterialApp(theme: buildTheme(Brightness.light), home: child),
    ),
  );
  await tester.pump();
}

void main() {
  setUpAll(() => useGoogleFonts = false);

  testWidgets('welcome shows Melody by Aashita', (tester) async {
    await _pump(tester, const WelcomeScreen());
    expect(find.text('Melody'), findsOneWidget);
    expect(find.text('by Aashita'), findsOneWidget);
    expect(find.bySemanticsLabel('Melody by Aashita'), findsOneWidget);
  });

  testWidgets('sign-in shows Melody by Aashita', (tester) async {
    await _pump(tester, const AuthScreen());
    expect(find.text('Melody'), findsOneWidget);
    expect(find.text('by Aashita'), findsOneWidget);
  });

  testWidgets('inside the app the logo is just Melody', (tester) async {
    await _pump(tester, const Scaffold(body: Center(child: AppLogo())));
    expect(find.text('Melody'), findsOneWidget);
    expect(find.text('by Aashita'), findsNothing);
    expect(find.byType(AppMark), findsOneWidget);
  });
}
