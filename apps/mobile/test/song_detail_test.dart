import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:songmate/api/api_client.dart';
import 'package:songmate/state/app_store.dart';
import 'package:songmate/ui/screens/song_detail_screen.dart';
import 'package:songmate/ui/theme.dart';
import 'package:songmate/ui/widgets/version_picker.dart';

import 'song_fixtures.dart';

/// Pumps the song page for a generated song the API serves as [song].
Future<void> _pumpDetail(WidgetTester tester, Map<String, dynamic> song) async {
  tester.view.physicalSize = const Size(1200, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final store = AppStore(
    api: ApiClient(
      baseUrl: 'http://api.test',
      httpClient: MockClient((req) async {
        if (req.url.path == '/api/songs/${song['id']}') {
          return http.Response(jsonEncode(song), 200, headers: {'content-type': 'application/json'});
        }
        return http.Response(
          jsonEncode({
            'error': {'code': 'not_found', 'message': 'Not found'},
          }),
          404,
          headers: {'content-type': 'application/json'},
        );
      }),
    ),
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Brightness.light),
      home: AppScope(
        store: store,
        child: SongDetailScreen(songId: song['id'] as String),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a generated solo song offers the same versions as a found one', (tester) async {
    await _pumpDetail(tester, songJson(source: 'ai', parts: ['male', 'male']));
    expect(find.text('Choose your version'), findsOneWidget);
    final picker = tester.widget<VersionPicker>(find.byType(VersionPicker));
    expect(picker.versions.map((v) => v.label), ['Male version', 'Female version']);
    expect(picker.versions.map((v) => v.transpose), [0, genderShiftSemitones]);
    expect(picker.selected.original, isTrue);
  });

  testWidgets('a generated duet offers the male part, the female part and both', (tester) async {
    await _pumpDetail(tester, songJson(source: 'ai', isDuet: true, parts: ['male', 'female']));
    final picker = tester.widget<VersionPicker>(find.byType(VersionPicker));
    expect(picker.versions.map((v) => v.label), ['Male part', 'Female part', 'Both parts']);
  });
}
