import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:songmate/api/api_client.dart';
import 'package:songmate/core/core.dart';
import 'package:songmate/state/app_store.dart';
import 'package:songmate/ui/theme.dart';
import 'package:songmate/ui/widgets/picture/picture_design.dart';
import 'package:songmate/ui/widgets/song/lyric_picture.dart';
import 'package:songmate/ui/widgets/song/lyric_picture_screen.dart';

import 'song_fixtures.dart';

LyricPictureSpec _spec({Offset? position, BackdropType backdrop = BackdropType.none, double size = 100}) => LyricPictureSpec(
  shape: PictureShape.portrait,
  title: 'Tum Hi Ho',
  sections: const [
    ['Tum hi ho', 'Ab tum hi ho'],
  ],
  lineIds: const [
    ['l0', 'l1'],
  ],
  accent: const Color(0xFFE8344A),
  accent2: const Color(0xFF5856D6),
  position: position,
  backdrop: backdrop,
  size: size,
  marks: const [PictureMark(line: 'l0', start: 0, end: 3, bold: true, color: Color(0xFFFFD54A))],
);

({bool fits, Rect? rect}) _paint(LyricPictureSpec p) {
  Rect? rect;
  final recorder = ui.PictureRecorder();
  final fits = paintLyricPicture(Canvas(recorder), p, onLyrics: (r) => rect = r);
  recorder.endRecording().dispose();
  return (fits: fits, rect: rect);
}

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

Map<String, dynamic> _song({Map<String, dynamic>? picture}) => {
  ...songJson(source: 'ai', parts: ['male', 'male']),
  'archived': false,
  'picture': picture,
};

/// Pumps the picture maker for a two-line song; returns the requests the API saw.
Future<List<http.Request>> _pumpEditor(WidgetTester tester, {Map<String, dynamic>? picture}) async {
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
        if (req.method == 'GET' && path == '/api/songs/s1') return _json(_song(picture: picture));
        if (req.method == 'PUT' && path == '/api/songs/s1/picture') {
          return _json(_song(picture: (jsonDecode(req.body) as Map)['picture'] as Map<String, dynamic>?));
        }
        if (req.method == 'PUT' && path == '/api/songs/s1/archive') return _json({..._song(), 'archived': true});
        if (req.method == 'GET' && path == '/api/songs') return _json(<Object>[]);
        return _json({
          'error': {'code': 'not_found', 'message': 'Not found'},
        }, 404);
      }),
    ),
  );
  final song = Song.fromJson(_song());
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Brightness.light),
      home: AppScope(
        store: store,
        child: Navigator(
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => LyricPictureScreen(song: song))),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return seen;
}

void main() {
  setUpAll(() => useGoogleFonts = false);

  group('words', () {
    test('a selection snaps to whole words, Devanagari included', () {
      expect(snapToWords('तुम ही हो', 1, 2), (0, 3));
      expect(snapToWords('तुम ही हो', 2, 5), (0, 6));
      expect(snapToWords('Tum hi ho', 3, 4), isNull);
      expect(snapToWords('Tum hi ho', 5, 5), (4, 6));
      expect(snapToWords('دل کی بات', 0, 9), (0, 9));
    });

    test('marks merge, toggle and clear by character runs', () {
      var marks = editMarks(const [], 'l0', 'Tum hi ho', 0, 6, const SetBold(true));
      expect(marks.map((m) => (m.start, m.end, m.bold)), [(0, 6, true)]);
      marks = editMarks(marks, 'l0', 'Tum hi ho', 4, 9, const SetColor(Color(0xFFFF0000)));
      expect(marks.map((m) => (m.start, m.end, m.bold, m.color != null)), [(0, 4, true, false), (4, 6, true, true), (6, 9, false, true)]);
      expect(marksAll(marks, 'l0', 0, 6, (m) => m.bold), isTrue);
      expect(marksAll(marks, 'l0', 0, 9, (m) => m.bold), isFalse);
      marks = editMarks(marks, 'l0', 'Tum hi ho', 0, 9, const ClearStyle());
      expect(marks, isEmpty);
    });
  });

  group('design', () {
    test('round-trips through JSON, in the web app shape, and stays small', () {
      const d = PictureDesign(
        shape: 'story',
        lines: ['l0'],
        to: 'Meera',
        position: Offset(0.3, 0.7),
        font: 'kalam',
        size: 80,
        color: Color(0xFFFFD54A),
        backdrop: BackdropType.opaque,
        marks: [PictureMark(line: 'l0', start: 0, end: 3, italic: true)],
        photo: true,
        extra: {'kind': 'video'},
      );
      final json = d.toJson();
      final back = PictureDesign.fromJson(jsonDecode(jsonEncode(json)) as Map<String, dynamic>);
      expect(back.toJson(), json);
      expect(d.jsonBytes, lessThan(16 * 1024));
      expect(json['v'], 1);
      expect(json['kind'], 'video');
      expect(json['font'], 'kalam');
      expect(json['size'], 80);
      expect(json['color'], '#ffd54a');
      expect(json['pos'], {'x': 0.3, 'y': 0.7});
      expect(json['backdrop'], 'opaque');
      expect(json['backdropColor'], '#111114');
      expect(json['marks'], [
        {'line': 'l0', 'start': 0, 'end': 3, 'italic': true},
      ]);
    });

    test('a missing or odd design takes the defaults', () {
      final d = PictureDesign.fromJson({
        'pos': {'x': 'left'},
        'size': 9999,
        'color': 'nope',
        'blur': 'x',
        'marks': [
          {'line': 'l0', 'start': 5, 'end': 2},
          {'line': 'l0', 'start': 0, 'end': 2, 'color': 'auto'},
          'junk',
        ],
      });
      expect(d.position, isNull);
      expect(d.size, pictureMaxSize);
      expect(d.color, isNull);
      expect(d.blur, 20);
      expect(d.marks, isEmpty);
      expect(d.backdrop, BackdropType.none);
      expect(PictureDesign.fromJson(const {}).toJson(), const PictureDesign().toJson());
    });

    test('fonts follow the script of the lyrics', () {
      expect(scriptOf(['तुम ही हो']), LyricScript.devanagari);
      expect(scriptOf(['دل کی بات']), LyricScript.urdu);
      expect(scriptOf(['Tum hi ho']), LyricScript.latin);
      expect(pictureFont(null, LyricScript.devanagari).id, 'noto-deva');
      expect(pictureFont('playfair', LyricScript.urdu).id, 'naskh');
      expect(pictureFont('kalam', LyricScript.latin).id, 'kalam');
    });
  });

  group('painting', () {
    test('the words go where they were dragged, inside the frame', () {
      final centred = _paint(_spec()).rect!;
      final moved = _paint(_spec(position: const Offset(0.5, 0.2))).rect!;
      expect(moved.center.dy, lessThan(centred.center.dy));
      final far = _paint(_spec(position: const Offset(1, 1))).rect!;
      expect(far.right, lessThanOrEqualTo(1080));
      expect(far.bottom, lessThanOrEqualTo(1350));
      final c = clampLyricCentre(const Offset(0, 0), const Size(400, 200), 1080, 1350);
      expect(c.dx * 1080 - 200, greaterThanOrEqualTo(0));
      expect(c.dy * 1350 - 100, greaterThanOrEqualTo(0));
    });

    test('the opaque panel sits around the words; Size shrinks them', () {
      final plain = _paint(_spec(position: const Offset(0.5, 0.5))).rect!;
      final panel = _paint(_spec(position: const Offset(0.5, 0.5), backdrop: BackdropType.opaque)).rect!;
      expect(panel.width, greaterThan(plain.width));
      expect(panel.height, greaterThan(plain.height));
      final smaller = _paint(_spec(size: 60)).rect!;
      expect(smaller.width, lessThan(plain.width));
      expect(_paint(_spec(size: 60)).fits, isTrue);
    });
  });

  group('editor', () {
    testWidgets('a saved draft comes back when the screen opens', (tester) async {
      await _pumpEditor(
        tester,
        picture: {
          'shape': 'square',
          'to': 'Meera',
          'lines': ['l1'],
          'v': 1,
          'font': 'playfair',
          'color': '#ffd54a',
          'photo': true,
        },
      );
      expect(find.textContaining('Your saved draft is back'), findsOneWidget);
      expect(find.textContaining('Choose your photo again'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Meera'), findsOneWidget);
      expect(find.text('1 line'), findsOneWidget);
      // Nothing changed since: nothing to save.
      expect(find.text('Draft saved'), findsOneWidget);
    });

    testWidgets('Font opens one sheet with Style, Size and Colour', (tester) async {
      await _pumpEditor(tester);
      await tester.tap(find.text('Font'));
      await tester.pumpAndSettle();
      expect(find.text('Style'), findsOneWidget);
      expect(find.text('Size'), findsOneWidget);
      expect(find.text('Colour'), findsOneWidget);
      expect(find.text('Elegant'), findsOneWidget);
      await tester.tap(find.text('Size'));
      await tester.pumpAndSettle();
      expect(find.text('As big as fits'), findsOneWidget);
      await tester.tap(find.text('Colour'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Colour #ffd54a'));
      await tester.pumpAndSettle();
      expect(find.text('Save draft'), findsOneWidget);
    });

    testWidgets('Filters sit in a menu: Blur, Light and Opaque', (tester) async {
      await _pumpEditor(tester);
      await tester.tap(find.text('Filters'));
      await tester.pumpAndSettle();
      expect(find.text('Blur (choose a photo first)'), findsOneWidget);
      expect(find.text('Light'), findsOneWidget);
      await tester.tap(find.text('Opaque panel'));
      await tester.pumpAndSettle();
      expect(find.text('A solid panel behind the words.'), findsOneWidget);
      expect(find.text('Save draft'), findsOneWidget);
    });

    testWidgets('style a word bold, drag the words, save the draft', (tester) async {
      final seen = await _pumpEditor(tester);
      await tester.tap(find.text('Style words'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Line').first);
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Bold'));
      await tester.pump();

      final preview = find.byKey(const ValueKey('picture-preview'));
      final box = tester.getRect(preview);
      await tester.dragFrom(box.center, Offset(0, -box.height * 0.25));
      await tester.pumpAndSettle();
      expect(find.text('Centre'), findsOneWidget);

      await tester.ensureVisible(find.text('Save draft'));
      await tester.tap(find.text('Save draft'));
      await tester.pumpAndSettle();
      final put = seen.lastWhere((r) => r.method == 'PUT' && r.url.path == '/api/songs/s1/picture');
      final picture = (jsonDecode(put.body) as Map)['picture'] as Map;
      expect(picture['marks'], [
        {'line': 'l0', 'start': 0, 'end': 4, 'bold': true},
      ]);
      expect((picture['pos'] as Map)['y'] as num, lessThan(0.5));
      expect(picture['v'], 1);
      expect(picture.containsKey('photo'), isTrue);
      expect(find.textContaining('Draft saved. It opens'), findsOneWidget);
      expect(find.text('Draft saved'), findsOneWidget);
    });

    testWidgets('Archive asks first, then says where the song went', (tester) async {
      final seen = await _pumpEditor(tester);
      await tester.ensureVisible(find.text('Archive song'));
      await tester.tap(find.text('Archive song'));
      await tester.pumpAndSettle();
      expect(find.text('Archive this song?'), findsOneWidget);
      expect(find.textContaining('Song history › Archived'), findsOneWidget);
      await tester.tap(find.text('Archive'));
      await tester.pumpAndSettle();
      final put = seen.singleWhere((r) => r.url.path == '/api/songs/s1/archive');
      expect(jsonDecode(put.body), {'archived': true});
      expect(find.byType(LyricPictureScreen), findsNothing);
      expect(find.textContaining('It\'s in Create › Song history › Archived'), findsOneWidget);
    });
  });
}
