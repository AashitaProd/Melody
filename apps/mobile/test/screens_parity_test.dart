import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:songmate/api/api_client.dart';
import 'package:songmate/core/core.dart';
import 'package:songmate/state/app_store.dart';
import 'package:songmate/ui/screens/catalog_song_screen.dart';
import 'package:songmate/ui/screens/coach_screen.dart';
import 'package:songmate/ui/screens/home_screen.dart';
import 'package:songmate/ui/screens/search_screen.dart';
import 'package:songmate/ui/screens/take_review_screen.dart';
import 'package:songmate/ui/tabs.dart';
import 'package:songmate/ui/theme.dart';

import 'song_fixtures.dart';

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

http.Response _error(String code, int status, [String message = 'Nope']) => _json({
  'error': {'code': code, 'message': message},
}, status);

Map<String, dynamic> _me({Map<String, dynamic>? profile, int streak = 0}) => {
  'user': {
    'id': 'u1',
    'email': null,
    'displayName': 'Asha',
    'plan': 'free',
    'songCredits': 0,
    'streakDays': streak,
    'isGuest': true,
  },
  'voiceProfile': profile,
};

const _profile = {
  'userId': 'u1',
  'lowestMidi': 48,
  'highestMidi': 72,
  'comfortLowMidi': 52,
  'comfortHighMidi': 67,
  'voiceType': 'tenor',
  'stability': 70,
  'accuracy': 70,
  'consentVerified': true,
  'updatedAt': '2026-12-01T00:00:00.000Z',
};

Map<String, dynamic> _take({String id = 't1', String songId = 's1', Map<String, dynamic>? score}) => {
  'id': id,
  'songId': songId,
  'choice': 'solo',
  'createdAt': '2026-12-02T10:00:00.000Z',
  'durationMs': 30000,
  'score': ?score,
};

/// A test server: [routes] maps `METHOD /path` to a response; anything else
/// is a 404. Every request is recorded in [calls].
class _Server {
  _Server(this.routes);

  final Map<String, http.Response Function(http.Request req)> routes;
  final calls = <String>[];

  late final store = AppStore(
    api: ApiClient(
      baseUrl: 'http://api.test',
      httpClient: MockClient((req) async {
        final key = '${req.method} ${req.url.path}';
        calls.add(key);
        final route = routes[key];
        return route != null ? route(req) : _error('not_found', 404, 'Not found');
      }),
    ),
  );
}

Future<void> _pump(WidgetTester tester, _Server server, Widget screen, {bool load = true}) async {
  tester.view.physicalSize = const Size(1000, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Brightness.light),
      home: AppScope(
        store: server.store,
        child: Scaffold(body: screen),
      ),
    ),
  );
  if (load) unawaited(server.store.refreshAll());
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => useGoogleFonts = false);

  group('Home', () {
    testWidgets('offers both ways in and a ready song when nothing was sung yet', (tester) async {
      final server = _Server({
        'GET /api/me': (_) => _json(_me()),
        'GET /api/songs': (_) => _json([songJson(source: 'ai')]),
        'GET /api/takes': (_) => _json([]),
        'GET /api/progress': (_) => _json([]),
      });
      await _pump(tester, server, const HomeScreen());

      expect(find.text('Sing a song'), findsOneWidget);
      expect(find.text('Create a song'), findsOneWidget);
      expect(find.text('Ready to sing'), findsOneWidget);
      expect(find.textContaining('-day streak'), findsNothing); // no streak yet

      await tester.tap(find.text('Sing a song'));
      expect(server.store.tab, AppTab.search);
    });

    testWidgets('continues the song of the newest take', (tester) async {
      final server = _Server({
        'GET /api/me': (_) => _json(_me(streak: 3)),
        'GET /api/songs': (_) => _json([songJson(source: 'ai')]),
        'GET /api/takes': (_) => _json([_take()]),
        'GET /api/progress': (_) => _json([]),
      });
      await _pump(tester, server, const HomeScreen());

      expect(find.text('Continue singing'), findsOneWidget);
      expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
      expect(find.textContaining('-day streak', findRichText: true), findsOneWidget);
    });

    testWidgets('shows one error when nothing loads', (tester) async {
      final server = _Server({});
      // Every route 500s.
      server.routes.addAll({
        for (final r in ['GET /api/me', 'GET /api/songs', 'GET /api/takes', 'GET /api/progress'])
          r: (_) => _error('internal', 500, 'Server error'),
      });
      await _pump(tester, server, const HomeScreen());

      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('Your songs'), findsNothing);
      expect(find.text('Sing a song'), findsNothing);
    });
  });

  group('Search', () {
    Future<void> search(WidgetTester tester, String q) async {
      await tester.enterText(find.byType(TextField), q);
      await tester.pump(SearchScreen.debounce + const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
    }

    testWidgets('a server without song search says so', (tester) async {
      final server = _Server({
        'GET /api/songs': (_) => _json([]),
        'GET /api/catalog/search': (_) => _error('catalog_unavailable', 503),
      });
      await _pump(tester, server, const SearchScreen());
      await search(tester, 'tum hi ho');
      expect(
        find.text('Searching all songs isn’t on yet, so only your songs were searched for “tum hi ho”.'),
        findsOneWidget,
      );
    });

    testWidgets('a passing search failure can be retried', (tester) async {
      final server = _Server({
        'GET /api/songs': (_) => _json([]),
        'GET /api/catalog/search': (_) => _error('catalog_unavailable', 502),
      });
      await _pump(tester, server, const SearchScreen());
      await search(tester, 'tum hi ho');
      expect(find.text("Search isn't working right now"), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('songs found earlier are listed once per video', (tester) async {
      final server = _Server({
        'GET /api/songs': (_) => _json([
          songJson(id: 'a', status: 'draft'),
          songJson(id: 'b'),
        ]),
      });
      await _pump(tester, server, const SearchScreen());
      expect(find.text('Your songs'), findsOneWidget);
      expect(find.text('Tum Hi Ho'), findsOneWidget);
    });

    testWidgets('with no songs yet: no filters, a hint, and what was sung', (tester) async {
      final server = _Server({
        'GET /api/songs': (_) => _json([]),
        'GET /api/takes': (_) => _json([]),
      });
      await _pump(tester, server, const SearchScreen());
      expect(find.text('Search for a song above. The songs you pick show up here.'), findsOneWidget);
      expect(find.text('Duets'), findsNothing);
      expect(find.text('Recently sung'), findsOneWidget);
      expect(find.text('Every time you sing, your take and its score are kept here.'), findsOneWidget);
    });

    testWidgets('the Duets filter explains an empty result', (tester) async {
      final server = _Server({
        'GET /api/songs': (_) => _json([songJson(source: 'ai')]),
        'GET /api/takes': (_) => _json([]),
      });
      await _pump(tester, server, const SearchScreen());
      expect(find.text('Made with AI'), findsOneWidget);
      await tester.tap(find.text('Duets'));
      await tester.pumpAndSettle();
      expect(find.text('No duets yet.'), findsOneWidget);
    });

    testWidgets('a search is remembered, and picking it searches again', (tester) async {
      final server = _Server({
        'GET /api/songs': (_) => _json([]),
        'GET /api/takes': (_) => _json([]),
        'GET /api/catalog/search': (_) => _json([]),
      });
      await _pump(tester, server, const SearchScreen());
      await tester.enterText(find.byType(TextField), 'kesariya');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(server.store.recentSearches, ['kesariya']);

      await tester.enterText(find.byType(TextField), '');
      await tester.pumpAndSettle();
      expect(find.text('Recent searches'), findsOneWidget);
      await tester.tap(find.text('kesariya'));
      await tester.pumpAndSettle();
      expect(find.text('All songs'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(server.store.recentSearches, isEmpty);
      expect(find.text('Recent searches'), findsNothing);
    });
  });

  group('Catalog song', () {
    testWidgets('a failed import is not retried until asked', (tester) async {
      final server = _Server({
        'GET /api/songs': (_) => _json([songJson(status: 'draft')]),
      });
      await _pump(tester, server, const CatalogSongScreen(songId: 's1'));

      expect(find.text("Couldn't get this song ready"), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('Find another song'), findsOneWidget);
      expect(server.calls, isNot(contains('POST /api/catalog/songs')));
    });

    testWidgets('a video that can never be a song offers no retry', (tester) async {
      final server = _Server({
        'GET /api/songs': (_) => _json([]),
        'POST /api/catalog/songs': (_) => _error('validation_error', 422, 'This video is too long to sing.'),
      });
      await _pump(
        tester,
        server,
        const CatalogSongScreen(
          hit: CatalogHit(
            videoId: 'vid9',
            title: 'Very long mix',
            artist: 'Someone',
            originalTitle: 'Very long mix',
            durationMs: 0,
            thumbnailUrl: '',
          ),
        ),
      );

      expect(find.text('This video is too long to sing.'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      expect(find.text('Find another song'), findsOneWidget);
    });
  });

  group('Take review', () {
    testWidgets('a missing take says so and links to Sing', (tester) async {
      final server = _Server({});
      await _pump(tester, server, const TakeReviewScreen(takeId: 'gone'), load: false);
      expect(find.text('Take not found'), findsOneWidget);
      expect(find.text('Go to Sing'), findsOneWidget);
    });

    testWidgets('an unscored take still offers the recording and Sing again', (tester) async {
      final server = _Server({
        'GET /api/takes/t1': (_) => _json(_take()),
        'GET /api/songs/s1': (_) => _json(songJson(source: 'ai')),
      });
      await _pump(tester, server, const TakeReviewScreen(takeId: 't1'), load: false);
      expect(find.text('No score for this take'), findsOneWidget);
      expect(find.text('This take was not scored. Try singing it again.'), findsOneWidget);
      expect(find.text('Sing again'), findsOneWidget);
      expect(find.text('Line by line'), findsNothing);
    });

    testWidgets('lines without notes are not listed as missed', (tester) async {
      final song = songJson(source: 'ai', parts: ['male', 'male']);
      (song['lines'] as List)[0]['notes'] = [
        {'midi': 60, 'startMs': 0, 'durMs': 500},
      ];
      final server = _Server({
        'GET /api/takes/t1': (_) => _json(
          _take(
            score: {
              'overall': 80,
              'pitch': 80,
              'timing': 80,
              'stability': 80,
              'lines': [
                {'lineId': 'l0', 'accuracy': 82, 'timing': 90, 'avgCentsOff': 5, 'verdict': 'good'},
                {'lineId': 'l1', 'accuracy': 0, 'timing': 0, 'avgCentsOff': 0, 'verdict': 'missed'},
              ],
              'trickySpots': ['l1'],
              'tips': ['Breathe before the chorus.'],
            },
          ),
        ),
        'GET /api/songs/s1': (_) => _json(song),
      });
      await _pump(tester, server, const TakeReviewScreen(takeId: 't1'), load: false);
      expect(find.text('Nice take!'), findsOneWidget);
      expect(find.text('Line 0'), findsOneWidget);
      expect(find.text('Line 1'), findsNothing);
      expect(find.text('Tricky spots'), findsNothing);
    });
  });

  group('Coach', () {
    testWidgets('without a voice profile it asks for the voice test first', (tester) async {
      final server = _Server({
        'GET /api/me': (_) => _json(_me()),
        'GET /api/songs': (_) => _json([]),
        'GET /api/takes': (_) => _json([]),
        'GET /api/progress': (_) => _json([]),
        'GET /api/coach/plan': (_) => _error('no_voice_profile', 409),
      });
      await _pump(tester, server, const CoachScreen());
      expect(find.text('Find your voice first'), findsOneWidget);
      expect(find.text('Take the voice test'), findsOneWidget);
      expect(find.text('Match the note'), findsNothing);
    });

    testWidgets('shows the plan, Match the note and an empty tricky-spots hint', (tester) async {
      final server = _Server({
        'GET /api/me': (_) => _json(_me(profile: _profile)),
        'GET /api/songs': (_) => _json([]),
        'GET /api/takes': (_) => _json([]),
        'GET /api/progress': (_) => _json([]),
        'GET /api/coach/plan': (_) => _json([
          {'id': 'e1', 'kind': 'warmup', 'title': 'Lip trills', 'description': 'Buzz your lips.', 'minutes': 2},
          {
            'id': 'e2',
            'kind': 'pitch',
            'title': 'Match pitch',
            'description': 'Hold the note.',
            'minutes': 3,
            'done': true,
          },
        ]),
      });
      await _pump(tester, server, const CoachScreen());
      expect(find.text('Lip trills'), findsOneWidget);
      expect(find.text('Buzz your lips.'), findsOneWidget);
      expect(find.text('Hold the note.'), findsNothing); // done: description hidden
      expect(find.text('Match the note'), findsOneWidget);
      expect(find.textContaining('No tricky spots yet'), findsOneWidget);
    });
  });
}
