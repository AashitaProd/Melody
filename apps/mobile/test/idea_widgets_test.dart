import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:songmate/api/api_client.dart';
import 'package:songmate/audio/dictation.dart';
import 'package:songmate/state/app_store.dart';
import 'package:songmate/ui/screens/create_screen.dart';
import 'package:songmate/ui/screens/idea_history_screen.dart';
import 'package:songmate/ui/theme.dart';

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

/// A mic that "hears" loud speech whenever the test says so.
class _FakeMic implements DictationMic {
  StreamController<Uint8List>? _ctrl;
  bool allowed = true;

  void speak() {
    final b = ByteData(3200);
    for (var i = 0; i < 1600; i++) {
      b.setInt16(i * 2, i.isEven ? 8000 : -8000, Endian.little);
    }
    for (var k = 0; k < 4; k++) {
      _ctrl?.add(b.buffer.asUint8List());
    }
  }

  @override
  Future<bool> hasPermission() async => allowed;
  @override
  Future<Stream<Uint8List>> start(int sampleRate) async => (_ctrl = StreamController<Uint8List>()).stream;
  @override
  Future<void> stop() async {
    unawaited(_ctrl?.close());
  }
  @override
  Future<void> dispose() async {}
}

const _suggestions = {
  'suggestions': [
    {
      'title': 'Baarish',
      'lines': [
        {'section': 'verse', 'text': 'Rain on the window', 'part': 'male'},
      ],
    },
    {
      'title': 'Chai',
      'lines': [
        {'section': 'verse', 'text': 'Two cups', 'part': 'female'},
      ],
    },
  ],
};

void main() {
  setUpAll(() => useGoogleFonts = false);
  late _FakeMic mic;
  late List<http.Request> transcribed;
  late http.Response Function() transcribeAnswer;

  setUp(() {
    mic = _FakeMic();
    Dictation.createMic = () => mic;
    Dictation.serverCantTranscribe = false;
    transcribed = [];
    transcribeAnswer = () => _json({'text': 'mujhe tumhari yaad aati hai'});
  });
  tearDown(() {
    Dictation.createMic = RecordDictationMic.new;
    Dictation.serverCantTranscribe = false;
  });

  Future<AppStore> pumpCreate(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = AppStore(
      api: ApiClient(
        baseUrl: 'http://api.test',
        httpClient: MockClient((req) async {
          if (req.url.path == '/api/transcribe') {
            transcribed.add(req);
            return transcribeAnswer();
          }
          if (req.url.path == '/api/songs/suggest') return _json(_suggestions);
          return _json({
            'error': {'code': 'not_found', 'message': 'Not found'},
          }, 404);
        }),
      ),
    );
    // As in the app: the store sits above the navigator, so pushed pages see it.
    await tester.pumpWidget(
      AppScope(
        store: store,
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: const Scaffold(body: CreateScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return store;
  }

  /// Taps the mic: it then listens (and ticks), so the screen never settles.
  Future<void> startSpeaking(WidgetTester tester) async {
    await tester.ensureVisible(find.byTooltip('Speak your idea, in any language'));
    await tester.tap(find.byTooltip('Speak your idea, in any language'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  testWidgets('the idea is saved as it is typed, and opens again from History', (tester) async {
    final store = await pumpCreate(tester);
    expect(find.text('New idea'), findsNothing);
    await tester.enterText(find.byType(TextField).first, 'Monsoon evening and chai');
    await tester.pumpAndSettle();
    expect(find.text('Saved on this device'), findsOneWidget);
    expect(store.ideas.ideas.single.form['thoughts'], 'Monsoon evening and chai');

    await tap(tester, find.text('New idea'));
    expect(find.text('Monsoon evening and chai'), findsNothing);
    expect(store.createIdea.form.thoughts, '');

    await tap(tester, find.text('History'));
    expect(find.text('Your ideas'), findsOneWidget);
    expect(find.text('These ideas are only on this device. Sign in to keep them in your account.'), findsOneWidget);
    await tap(tester, find.text('Monsoon evening and chai'));
    expect(find.byType(IdeaHistoryScreen), findsNothing);
    expect(find.widgetWithText(TextField, 'Monsoon evening and chai'), findsOneWidget);
  });

  testWidgets('History: search, and delete after asking', (tester) async {
    final store = await pumpCreate(tester);
    for (final t in ['Late-night drives with you', 'First rain of the year']) {
      store.createIdea
        ..newIdea()
        ..setThoughts(t);
    }
    store.createIdea.newIdea();
    await tester.pumpAndSettle();
    await tap(tester, find.text('History'));
    expect(find.text('Late-night drives with you'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Search ideas and lyrics'), 'rain');
    await tester.pumpAndSettle();
    expect(find.text('Late-night drives with you'), findsNothing);
    expect(find.text('First rain of the year'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Search ideas and lyrics'), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('Nothing found'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Search ideas and lyrics'), '');
    await tester.pumpAndSettle();

    await tap(tester, find.byTooltip('Delete').first);
    expect(find.text('Delete this idea?'), findsOneWidget);
    await tap(tester, find.text('Cancel'));
    expect(store.ideas.ideas, hasLength(2));
    await tap(tester, find.byTooltip('Delete').first);
    await tap(tester, find.widgetWithText(TextButton, 'Delete'));
    expect(store.ideas.ideas, hasLength(1));
  });

  testWidgets('speaking the idea writes it into the box', (tester) async {
    final store = await pumpCreate(tester);
    await tester.enterText(find.byType(TextField).first, 'An idea:');
    await tester.pumpAndSettle();
    await startSpeaking(tester);
    expect(find.byTooltip('Done speaking'), findsOneWidget);
    // Nothing to create while listening.
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, 'New idea')).onPressed, isNull);
    mic.speak();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byTooltip('Done speaking'));
    await tester.pumpAndSettle();
    expect(transcribed.single.headers['content-type'], 'audio/wav');
    expect(store.createIdea.form.thoughts, 'An idea: mujhe tumhari yaad aati hai');
    expect(find.byTooltip('Speak your idea, in any language'), findsOneWidget);
  });

  testWidgets('silence is not sent', (tester) async {
    await pumpCreate(tester);
    await startSpeaking(tester);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byTooltip('Done speaking'));
    await tester.pumpAndSettle();
    expect(transcribed, isEmpty);
    expect(find.text("We didn't hear anything. Check your mic and try again."), findsOneWidget);
  });

  testWidgets('a server without a transcriber hides the mic and says why', (tester) async {
    transcribeAnswer = () => _json({
      'error': {
        'code': 'transcribe_not_configured',
        'message': 'Speaking your idea is not set up on this server yet. Please type it instead.',
      },
    }, 503);
    await pumpCreate(tester);
    await startSpeaking(tester);
    mic.speak();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byTooltip('Done speaking'));
    await tester.pumpAndSettle();
    expect(find.text('Speaking your idea is not set up on this server yet. Please type it instead.'), findsOneWidget);
    expect(find.byTooltip('Speak your idea, in any language'), findsNothing);
    expect(find.text('Try again'), findsNothing);
  });

  testWidgets('without mic permission it says how to allow it', (tester) async {
    mic.allowed = false;
    await pumpCreate(tester);
    await tap(tester, find.byTooltip('Speak your idea, in any language'));
    expect(find.textContaining('Melody needs your microphone'), findsOneWidget);
    expect(find.text('Open settings'), findsOneWidget);
  });

  testWidgets('"New ideas" keeps the earlier lyrics, and one can be brought back', (tester) async {
    final store = await pumpCreate(tester);
    await tester.enterText(find.byType(TextField).first, 'Monsoon evening and chai');
    await tester.pumpAndSettle();
    await tap(tester, find.text('Write lyrics for me'));
    expect(find.text('Pick your lyrics'), findsOneWidget);
    expect(find.textContaining('Earlier lyrics'), findsNothing);

    await tap(tester, find.text('New ideas'));
    expect(store.createIdea.form.older, hasLength(2));
    await tap(tester, find.text('Earlier lyrics (2)'));
    await tap(tester, find.text('Bring back').first);
    expect(store.createIdea.form.older, hasLength(1));
    expect(store.createIdea.form.suggestions, hasLength(3));

    // Back to the idea, then "Write lyrics for me" again goes to the same answers.
    await tap(tester, find.text('Back'));
    await tap(tester, find.text('Write lyrics for me'));
    expect(store.createIdea.form.suggestions, hasLength(3));
  });

  testWidgets('a Hindi idea picks Hindi until the user chooses a language', (tester) async {
    final store = await pumpCreate(tester);
    await tap(tester, find.text('English'));
    expect(store.createIdea.form.language.name, 'english');
    await tester.enterText(find.byType(TextField).first, 'mujhe tumhari yaad aati hai');
    await tester.pumpAndSettle();
    expect(store.createIdea.form.language.name, 'english');
  });
}
