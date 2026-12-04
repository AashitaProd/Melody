import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart' show PlayerState;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:songmate/api/api_client.dart';
import 'package:songmate/audio/wav_player.dart';
import 'package:songmate/core/core.dart';
import 'package:songmate/state/app_store.dart';
import 'package:songmate/ui/tabs.dart';
import 'package:songmate/ui/theme.dart';
import 'package:songmate/ui/widgets/common.dart' show genreLabel;
import 'package:songmate/ui/widgets/style_picker.dart';

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

ApiClient _api(http.Response Function() samples, {void Function(http.Request)? onRequest}) => ApiClient(
  baseUrl: 'http://api.test',
  httpClient: MockClient((req) async {
    onRequest?.call(req);
    return req.url.path == '/api/style-samples'
        ? samples()
        : _json({
            'error': {'code': 'not_found', 'message': 'no'},
          }, 404);
  }),
);

const _samples = {
  'samples': {
    'pop': {'happy': '/api/media/style-samples/pop-happy.mp3?v=1', 'sad': '/api/media/style-samples/pop-sad.mp3?v=1'},
    'house': {'happy': '/api/media/style-samples/house-happy.mp3?v=1'},
    'ghazal': {'sad': '/api/media/style-samples/ghazal-sad.mp3?v=1'},
  },
};

const _popHappy = 'http://api.test/api/media/style-samples/pop-happy.mp3?v=1';
const _houseHappy = 'http://api.test/api/media/style-samples/house-happy.mp3?v=1';

/// Remembers what it was asked to play; [current] is the URL that sounds now.
class _FakePlayer implements WavPlayer {
  final _done = StreamController<void>.broadcast();
  String? _loadedUrl;
  String? current;
  bool disposed = false;

  /// The next loads wait for this, or fail.
  Completer<void>? gate;
  bool fails = false;

  void finish() {
    current = null;
    _done.add(null);
  }

  @override
  bool get takesFocus => true;
  @override
  bool get isLoaded => _loadedUrl != null;
  @override
  Stream<void> get onComplete => _done.stream;
  @override
  Stream<PlayerState> get onStateChanged => const Stream.empty();
  @override
  Future<bool> loadUrl(String url) async {
    final g = gate;
    if (g != null) await g.future;
    if (fails) return false;
    _loadedUrl = url;
    return true;
  }

  @override
  Future<void> playFrom(Duration position) async => current = _loadedUrl;
  @override
  Future<void> stop() async => current = null;
  @override
  Future<void> dispose() async {
    current = null;
    disposed = true;
  }

  @override
  Future<void> load(Uint8List wav) async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> seek(Duration position) async {}
  @override
  Future<void> setVolume(double v) async {}
  @override
  Future<Duration?> position() async => null;
}

void main() {
  group('ApiClient.styleSamples', () {
    test('GETs the list, makes the paths playable and drops unknown styles and moods', () async {
      late http.Request seen;
      final api = _api(
        () => _json({
          'samples': {
            'pop': {'happy': '/api/media/style-samples/pop-happy.mp3?v=1', 'bored': '/x.mp3'},
            'futureStyle': {'happy': '/y.mp3'},
            'jazz': {'calm': 'http://localhost:8787/api/media/style-samples/jazz-calm.mp3?v=2'},
          },
        }),
        onRequest: (r) => seen = r,
      );
      final s = await api.styleSamples();
      expect(seen.method, 'GET');
      expect(seen.url.path, '/api/style-samples');
      expect(s, {
        Genre.pop: {Mood.happy: _popHappy},
        // A server address the phone can't reach becomes the one this client uses.
        Genre.jazz: {Mood.calm: 'http://api.test/api/media/style-samples/jazz-calm.mp3?v=2'},
      });
    });

    test('an empty list is fine; a server error is an ApiException', () async {
      expect(await _api(() => _json({'samples': <String, dynamic>{}})).styleSamples(), isEmpty);
      await expectLater(
        _api(
          () => _json({
            'error': {'code': 'internal', 'message': 'Broken'},
          }, 500),
        ).styleSamples(),
        throwsA(isA<ApiException>()),
      );
    });

    test('the store asks once, and again only after a failure', () async {
      var calls = 0;
      final store = AppStore(
        api: _api(
          () => ++calls == 1
              ? _json({
                  'error': {'code': 'internal', 'message': 'Broken'},
                }, 500)
              : _json(_samples),
        ),
      );
      await expectLater(store.styleSamples(), throwsA(isA<ApiException>()));
      expect((await store.styleSamples())[Genre.house], {Mood.happy: _houseHappy});
      await store.styleSamples();
      expect(calls, 2);
    });
  });

  group('StylePicker', () {
    late _FakePlayer player;
    late AppStore store;
    late List<Genre> chosen;
    late ValueNotifier<Mood> mood;

    setUpAll(() => useGoogleFonts = false);
    setUp(() {
      player = _FakePlayer();
      StylePicker.createPlayer = () => player;
      chosen = [];
      mood = ValueNotifier(Mood.happy);
    });
    tearDown(() => StylePicker.createPlayer = WavPlayer.new);

    Future<void> pump(WidgetTester tester, {http.Response Function()? samples, int? tab = AppTab.create}) async {
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      store = AppStore(api: _api(samples ?? () => _json(_samples)))..tab = AppTab.create;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: AppScope(
            store: store,
            child: Scaffold(
              body: SingleChildScrollView(
                child: ValueListenableBuilder(
                  valueListenable: mood,
                  builder: (_, m, _) => StylePicker(selected: Genre.pop, mood: m, tab: tab, onChanged: chosen.add),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tapTip(WidgetTester tester, String tooltip) async {
      await tester.tap(find.byTooltip(tooltip));
      await tester.pumpAndSettle();
    }

    Future<void> tapText(WidgetTester tester, String text) async {
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    testWidgets('opens on the chosen style\'s music type; "All" shows every style', (tester) async {
      await pump(tester);
      expect(find.text('House'), findsOneWidget);
      expect(find.text(genreLabel[Genre.ghazal]!), findsNothing);
      await tapText(tester, 'All');
      for (final g in Genre.values) {
        expect(find.text(genreLabel[g]!), findsWidgets, reason: g.name);
      }
    });

    testWidgets('only styles with a sample in this mood can be played', (tester) async {
      await pump(tester);
      await tapText(tester, 'All');
      expect(find.byIcon(Icons.play_arrow_rounded), findsNWidgets(2));
      mood.value = Mood.sad;
      await tester.pumpAndSettle();
      expect(find.byTooltip('Play Pop sample'), findsOneWidget);
      expect(find.byTooltip('Play ${genreLabel[Genre.ghazal]} sample'), findsOneWidget);
      expect(find.byTooltip('Play House sample'), findsNothing);
    });

    testWidgets('plays, switches and stops without choosing; tapping the name chooses', (tester) async {
      await pump(tester);
      await tapTip(tester, 'Play Pop sample');
      expect(player.current, _popHappy);
      await tapTip(tester, 'Play House sample');
      expect(player.current, _houseHappy);
      expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
      await tapTip(tester, 'Stop House sample');
      expect(player.current, isNull);
      expect(find.byIcon(Icons.pause_rounded), findsNothing);
      expect(chosen, isEmpty);
      await tapText(tester, 'House');
      expect(chosen, [Genre.house]);
      expect(player.current, isNull);
    });

    testWidgets('a sample that ends can be played again', (tester) async {
      await pump(tester);
      await tapTip(tester, 'Play Pop sample');
      player.finish();
      await tester.pumpAndSettle();
      await tapTip(tester, 'Play Pop sample');
      expect(player.current, _popHappy);
    });

    testWidgets('stopped while loading: it never starts', (tester) async {
      await pump(tester);
      final gate = player.gate = Completer<void>();
      await tapTip(tester, 'Play Pop sample');
      await tapTip(tester, 'Stop Pop sample');
      gate.complete();
      await tester.pumpAndSettle();
      expect(player.current, isNull);
      expect(find.byIcon(Icons.pause_rounded), findsNothing);
    });

    testWidgets('a sample that fails to load says so', (tester) async {
      await pump(tester);
      player.fails = true;
      await tapTip(tester, 'Play Pop sample');
      expect(find.text("That sample couldn't be played. Try again in a moment."), findsOneWidget);
      expect(find.byIcon(Icons.pause_rounded), findsNothing);
    });

    testWidgets('a new music type, mood, tab or page stops it', (tester) async {
      await pump(tester);
      Future<void> play() async {
        await tapTip(tester, 'Play Pop sample');
        expect(player.current, _popHappy);
      }

      void expectStopped(String why) {
        expect(player.current, isNull, reason: why);
        expect(find.byIcon(Icons.pause_rounded), findsNothing, reason: why);
      }

      await play();
      await tapText(tester, 'All');
      expectStopped('music type');

      await play();
      mood.value = Mood.sad;
      await tester.pumpAndSettle();
      expectStopped('mood');
      mood.value = Mood.happy;
      await tester.pumpAndSettle();

      await play();
      store.setTab(AppTab.home);
      await tester.pumpAndSettle();
      expectStopped('tab');
      store.setTab(AppTab.create);
      await tester.pumpAndSettle();

      await play();
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Other page')))));
      await tester.pumpAndSettle();
      expect(player.current, isNull, reason: 'page');
      nav.pop();
      await tester.pumpAndSettle();
      expectStopped('page');

      await play();
      await tester.pumpWidget(const SizedBox());
      expect(player.disposed, isTrue);
    });

    testWidgets('on a pushed page (no tab) a tab change does not stop it', (tester) async {
      await pump(tester, tab: null);
      store.setTab(AppTab.tools);
      await tester.pumpAndSettle();
      await tapTip(tester, 'Play Pop sample');
      expect(player.current, _popHappy);
      store.setTab(AppTab.home);
      await tester.pumpAndSettle();
      expect(player.current, _popHappy);
    });

    testWidgets('without the sample list it is a plain style picker', (tester) async {
      await pump(
        tester,
        samples: () => _json({
          'error': {'code': 'internal', 'message': 'Broken'},
        }, 500),
      );
      expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);
      await tapText(tester, 'Disco');
      expect(chosen, [Genre.disco]);
    });
  });
}
