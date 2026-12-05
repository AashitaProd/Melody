import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:songmate/api/api_client.dart';
import 'package:songmate/state/app_store.dart';
import 'package:songmate/ui/screens/history_screen.dart';
import 'package:songmate/ui/theme.dart';
import 'package:songmate/ui/widgets/create_flow_widgets.dart' show PromptSummary;

import 'song_fixtures.dart';

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

Map<String, dynamic> _gen(String id, {String kind = 'lyrics', bool archived = false, String? createdAt, String? songId}) => {
  'id': id,
  'kind': kind,
  'prompt': kind == 'lyrics'
      ? {'thoughts': 'Monsoon evening $id', 'mood': 'romantic', 'genre': 'bollywood', 'language': 'hindi', 'isDuet': true}
      : {'thoughts': 'Yaadein $id', 'theme': 'love', 'style': 'classic', 'language': 'urdu', 'lines': 2, 'ghazal': false, 'penName': ''},
  'output': {
    'suggestions': kind == 'lyrics'
        ? [
            {
              'title': 'Baarish $id',
              'lines': [
                {'section': 'verse', 'text': 'Boondon mein tum', 'part': 'male'},
                {'section': 'chorus', 'text': 'Saawan aaya', 'part': 'both'},
              ],
            },
          ]
        : [
            {
              'title': 'Yaad',
              'lines': ['Pehli misra', 'Doosri misra'],
            },
          ],
  },
  'songId': songId,
  'archived': archived,
  'createdAt': createdAt ?? '2026-12-04T10:00:00.000Z',
};

Future<List<http.Request>> _pump(
  WidgetTester tester, {
  HistoryKind kind = HistoryKind.songs,
  bool archived = false,
  http.Response Function(http.Request req)? history,
}) async {
  tester.view.physicalSize = const Size(1200, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final seen = <http.Request>[];
  final store = AppStore(
    api: ApiClient(
      baseUrl: 'http://api.test',
      httpClient: MockClient((req) async {
        seen.add(req);
        final path = req.url.path;
        if (path == '/api/history') {
          if (history != null) return history(req);
          final only = req.url.queryParameters['archived'] == 'only';
          final kind = req.url.queryParameters['kind'];
          final all = [
            _gen('g1', archived: only),
            _gen('g2', kind: 'shayari', archived: only),
          ];
          return _json({'generations': all.where((g) => kind == null || g['kind'] == kind).toList()});
        }
        if (req.method == 'PUT' && path.startsWith('/api/history/')) return _json({'ok': true});
        if (req.method == 'GET' && path == '/api/songs') {
          final only = req.url.queryParameters['archived'] == 'only';
          return _json([if (only) {...songJson(id: 's9', title: 'Old song', source: 'ai'), 'archived': true}]);
        }
        if (req.method == 'PUT' && path == '/api/songs/s9/archive') {
          return _json({...songJson(id: 's9', title: 'Old song', source: 'ai'), 'archived': false});
        }
        return _json({
          'error': {'code': 'not_found', 'message': 'Not found'},
        }, 404);
      }),
    ),
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Brightness.light),
      home: AppScope(store: store, child: HistoryScreen(kind: kind, archived: archived)),
    ),
  );
  await tester.pumpAndSettle();
  return seen;
}

void main() {
  setUpAll(() => useGoogleFonts = false);

  testWidgets('shows what was asked next to what came back, newest first, and opens up', (tester) async {
    await _pump(tester);
    expect(find.text('Song history'), findsOneWidget);
    expect(find.text('Monsoon evening g1'), findsOneWidget);
    expect(find.text('Hindi · Romantic · Bollywood · Duet'), findsOneWidget);
    expect(find.text('Yaadein g2'), findsNothing);
    expect(find.text('Baarish g1'), findsOneWidget); // the compact "You got" line
    expect(find.text('Boondon mein tum'), findsNothing);

    await tester.tap(find.text('Monsoon evening g1'));
    await tester.pumpAndSettle();
    expect(find.text('Boondon mein tum'), findsOneWidget);
    expect(find.text('Chorus'), findsOneWidget);
  });

  testWidgets('song history asks the server for songs only', (tester) async {
    final seen = await _pump(tester);
    expect(seen.firstWhere((r) => r.url.path == '/api/history').url.queryParameters['kind'], 'lyrics');
  });

  testWidgets('shayari history is its own page', (tester) async {
    final seen = await _pump(tester, kind: HistoryKind.shayari);
    expect(seen.firstWhere((r) => r.url.path == '/api/history').url.queryParameters['kind'], 'shayari');
    expect(find.text('Shayari history'), findsOneWidget);
    expect(find.text('Monsoon evening g1'), findsNothing);
    expect(find.text('Yaadein g2'), findsOneWidget);
    expect(find.text('Urdu · Love · Classic · 2 lines'), findsOneWidget);
  });

  testWidgets('archiving a generation takes it out of the list', (tester) async {
    final seen = await _pump(tester);
    await tester.tap(find.text('Archive').first);
    await tester.pumpAndSettle();
    final put = seen.lastWhere((r) => r.method == 'PUT');
    expect(put.url.path, '/api/history/g1/archive');
    expect(jsonDecode(put.body), {'archived': true});
    expect(find.text('Monsoon evening g1'), findsNothing);
    expect(find.text('Archived. Find it under Archived.'), findsOneWidget);
  });

  testWidgets('the Archived view lists archived songs and writing, with Unarchive', (tester) async {
    final seen = await _pump(tester, archived: true);
    expect(seen.any((r) => r.url.path == '/api/history' && r.url.queryParameters['archived'] == 'only'), isTrue);
    expect(find.text('Old song'), findsOneWidget);
    expect(find.text('Archived songs · 1'), findsOneWidget);
    expect(find.text('Unarchive'), findsNWidgets(2));
    await tester.tap(find.text('Unarchive').first);
    await tester.pumpAndSettle();
    final put = seen.lastWhere((r) => r.method == 'PUT');
    expect(put.url.path, '/api/songs/s9/archive');
    expect(jsonDecode(put.body), {'archived': false});
    expect(find.text('Old song'), findsNothing);
  });

  testWidgets('Load more asks for the page before the last one shown', (tester) async {
    final seen = await _pump(
      tester,
      history: (req) {
        final before = req.url.queryParameters['before'];
        if (before != null) return _json({'generations': [_gen('older', createdAt: '2026-11-01T00:00:00.000Z')]});
        return _json({
          'generations': [
            for (var i = 0; i < ApiClient.historyPageSize; i++)
              _gen('p$i', createdAt: '2026-12-01T00:${(59 - i % 60).toString().padLeft(2, '0')}:00.000Z'),
          ],
        });
      },
    );
    await tester.scrollUntilVisible(find.text('Load more'), 600);
    await tester.tap(find.text('Load more'));
    await tester.pumpAndSettle();
    expect(seen.last.url.queryParameters['before'], isNotNull);
    await tester.scrollUntilVisible(find.text('Monsoon evening older'), 600);
    expect(find.text('Monsoon evening older'), findsOneWidget);
    expect(find.text('Load more'), findsNothing);
  });

  testWidgets('the shared guest is asked to sign in', (tester) async {
    await _pump(
      tester,
      history: (_) => _json({
        'error': {'code': 'sign_in_required', 'message': 'Sign in to see your history.'},
      }, 403),
    );
    expect(find.text('Sign in to see your history'), findsOneWidget);
  });

  testWidgets('the prompt summary is one line until tapped', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: const Scaffold(
          body: PromptSummary(thoughts: 'Late-night drives with you', options: ['Hindi', 'Romantic', 'Duet']),
        ),
      ),
    );
    expect(find.text('Late-night drives with you'), findsOneWidget);
    expect(find.text('Hindi · Romantic · Duet'), findsOneWidget);
    expect(tester.widget<Text>(find.text('Late-night drives with you')).maxLines, 1);
    await tester.tap(find.text('Late-night drives with you'));
    await tester.pump();
    expect(tester.widget<Text>(find.text('Late-night drives with you')).maxLines, isNull);
  });
}
