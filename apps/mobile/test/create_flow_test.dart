import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:songmate/api/api_client.dart';
import 'package:songmate/core/core.dart';
import 'package:songmate/state/app_store.dart';
import 'package:songmate/state/create_song_form.dart';
import 'package:songmate/ui/screens/create_screen.dart';
import 'package:songmate/ui/theme.dart';

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

const _lyrics = SongLyrics(
  title: '  Baarish ',
  lines: [
    LyricDraftLine(section: SectionKind.verse, text: '  Rain   on the window ', part: Part.male),
    LyricDraftLine(section: SectionKind.verse, text: '   ', part: Part.female),
    LyricDraftLine(section: SectionKind.chorus, text: 'Stay with me', part: Part.female),
  ],
);

void main() {
  group('CreateSongForm.toInput', () {
    test('sends the picked lyrics cleaned up, with the style', () {
      final form = CreateSongForm()
        ..thoughts = ' Monsoon evening and chai '
        ..mood = Mood.nostalgic
        ..genre = Genre.filmiGhazal
        ..language = Language.hindi
        ..tempo = Tempo.slow
        ..rhythm = Rhythm.dadra
        ..light = true
        ..lyrics = _lyrics;
      final j = form.toInput().toJson();
      expect(j['thoughts'], 'Monsoon evening and chai');
      expect(j['mood'], 'nostalgic');
      expect(j['genre'], 'filmiGhazal');
      expect(j['language'], 'hindi');
      expect(j['isDuet'], true);
      expect(j['tempo'], 'slow');
      expect(j['rhythm'], 'dadra');
      expect(j['light'], true);
      expect(j['lyrics'], {
        'title': 'Baarish',
        'lines': [
          {'section': 'verse', 'text': 'Rain on the window', 'part': 'male'},
          {'section': 'chorus', 'text': 'Stay with me', 'part': 'female'},
        ],
      });
      expect(j['instruments'], isEmpty);
      expect(j['ownVoice'], false);
    });

    test('a solo sings every line: parts become both', () {
      final form = CreateSongForm()
        ..thoughts = 'abc'
        ..isDuet = false
        ..lyrics = _lyrics;
      final lines = form.toInput().lyrics!.lines;
      expect(lines.map((l) => l.part), [Part.both, Part.both]);
    });

    test('instruments go in a stable order and stop at the limit', () {
      final form = CreateSongForm()..thoughts = 'abc';
      expect(form.toggleInstrument(Instrument.piano), isTrue);
      expect(form.toggleInstrument(Instrument.tabla), isTrue);
      expect(form.toInput().instruments, [Instrument.tabla, Instrument.piano]);
      expect(form.toggleInstrument(Instrument.piano), isTrue); // off again
      expect(form.toInput().instruments, [Instrument.tabla]);
      for (final i in Instrument.values) {
        if (!form.instruments.contains(i)) form.toggleInstrument(i);
      }
      expect(form.instruments, hasLength(LyricLimits.instrumentsMax));
    });

    test('own voice is only sent when the profile has a recording', () {
      final form = CreateSongForm()
        ..thoughts = 'abc'
        ..ownVoice = true;
      expect(form.toInput().ownVoice, isTrue);
      expect(form.toInput(ownVoiceAllowed: false).ownVoice, isFalse);
    });

    test('without a thought, the title stands in for it', () {
      expect(thoughtsFor('', _lyrics), 'Baarish');
      expect(thoughtsFor(' hi ', const SongLyrics(title: 'Yo', lines: [])), 'Yo');
      expect(
        thoughtsFor(
          '',
          const SongLyrics(
            title: 'Yo',
            lines: [LyricDraftLine(section: SectionKind.verse, text: 'first line', part: Part.both)],
          ),
        ),
        'Yo: first line',
      );
      expect(thoughtsFor('a real thought', _lyrics), 'a real thought');
      final own = CreateSongForm()..lyrics = _lyrics;
      expect(own.toInput().thoughts, 'Baarish');
    });

    test('lyricsProblem', () {
      expect(lyricsProblem(null), isNotNull);
      expect(lyricsProblem(const SongLyrics(title: ' ', lines: [])), 'Give your song a title');
      expect(
        lyricsProblem(
          const SongLyrics(
            title: 'T',
            lines: [LyricDraftLine(section: SectionKind.verse, text: ' ', part: Part.both)],
          ),
        ),
        'Write at least one line',
      );
      expect(lyricsProblem(_lyrics), isNull);
    });

    test('reset starts over', () {
      final form = CreateSongForm()
        ..thoughts = 'abc'
        ..isDuet = false
        ..lyrics = _lyrics
        ..ownVoice = true;
      form.toggleInstrument(Instrument.flute);
      form.reset();
      expect(form.thoughts, '');
      expect(form.isDuet, isTrue);
      expect(form.lyrics, isNull);
      expect(form.instruments, isEmpty);
      expect(form.ownVoice, isFalse);
    });
  });

  group('Create screen', () {
    setUpAll(() => useGoogleFonts = false);

    /// Pumps the Create tab on a store whose API answers suggest with two
    /// suggestions and records the draft body (then refuses it, so the test
    /// stays on the screen).
    Future<List<Map<String, dynamic>>> pumpCreate(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final drafts = <Map<String, dynamic>>[];
      final store = AppStore(
        api: ApiClient(
          baseUrl: 'http://api.test',
          httpClient: MockClient((req) async {
            if (req.url.path == '/api/songs/suggest') {
              return _json({
                'suggestions': [
                  {
                    'title': 'Baarish',
                    'lines': [
                      {'section': 'verse', 'text': 'Rain on the window', 'part': 'male'},
                      {'section': 'chorus', 'text': 'Stay with me', 'part': 'both'},
                    ],
                  },
                  {
                    'title': 'Chai',
                    'lines': [
                      {'section': 'verse', 'text': 'Two cups', 'part': 'female'},
                    ],
                  },
                ],
              });
            }
            if (req.url.path == '/api/songs/draft') {
              drafts.add(jsonDecode(req.body) as Map<String, dynamic>);
              return _json({
                'error': {'code': 'validation_error', 'message': 'Stopped by the test.'},
              }, 400);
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
          home: AppScope(
            store: store,
            child: const Scaffold(body: CreateScreen()),
          ),
        ),
      );
      return drafts;
    }

    Future<void> tapText(WidgetTester tester, String text) async {
      final f = find.text(text);
      await tester.ensureVisible(f);
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    testWidgets('thought → pick a suggestion → style → Create sends those lyrics', (tester) async {
      final drafts = await pumpCreate(tester);
      await tester.enterText(find.byType(TextField).first, 'Monsoon evening and chai');
      await tester.pump();
      await tester.tap(find.text('Write lyrics for me'));
      await tester.pump();
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.text('Pick your lyrics'), findsOneWidget);
      expect(find.text('Baarish'), findsOneWidget);

      await tapText(tester, 'Use these lyrics');
      expect(find.text('How should it sound?'), findsOneWidget);

      await tapText(tester, 'Tabla');
      await tapText(tester, 'Create song');

      expect(drafts, hasLength(1));
      final body = drafts.single;
      expect(body['thoughts'], 'Monsoon evening and chai');
      expect(body['isDuet'], true);
      expect(body['instruments'], ['tabla']);
      expect(body['ownVoice'], false);
      expect((body['lyrics'] as Map)['title'], 'Baarish');
      expect((body['lyrics'] as Map)['lines'], hasLength(2));
      // The refusal is shown, and the flow stays put.
      expect(find.text('Stopped by the test.'), findsOneWidget);
    });

    testWidgets('write my own lyrics: the title stands in for the thought', (tester) async {
      final drafts = await pumpCreate(tester);
      await tapText(tester, "I'll write my own lyrics");
      expect(find.text('Your lyrics'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'Song title'), 'Late night drive');
      await tester.enterText(find.widgetWithText(TextField, 'Write a line…').first, 'Old songs on the radio');
      await tester.pump();
      await tapText(tester, 'Next');
      expect(find.text('How should it sound?'), findsOneWidget);

      await tapText(tester, 'Create song');
      expect(drafts, hasLength(1));
      expect(drafts.single['thoughts'], 'Late night drive');
      expect(drafts.single['lyrics'], {
        'title': 'Late night drive',
        'lines': [
          {'section': 'verse', 'text': 'Old songs on the radio', 'part': anything},
        ],
      });
    });

    testWidgets('"In my voice" is disabled without a voice recording', (tester) async {
      await pumpCreate(tester);
      await tapText(tester, "I'll write my own lyrics");
      await tester.enterText(find.widgetWithText(TextField, 'Song title'), 'Song');
      await tester.enterText(find.widgetWithText(TextField, 'Write a line…').first, 'A line');
      await tester.pump();
      await tapText(tester, 'Next');
      final sw = tester.widget<Switch>(find.byType(Switch));
      expect(sw.onChanged, isNull);
      expect(find.text('Take the voice test'), findsOneWidget);
    });
  });
}
