import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:songmate/api/api_client.dart';
import 'package:songmate/core/note_edit.dart';
import 'package:songmate/state/app_store.dart';
import 'package:songmate/state/tools_controller.dart';
import 'package:songmate/ui/screens/notes/notes_screen.dart';
import 'package:songmate/ui/screens/notes/piano_roll.dart';
import 'package:songmate/ui/theme.dart';

Map<String, dynamic> _run() => {
  'id': 'run_1',
  'tool': 'midi',
  'source': {'kind': 'upload', 'uploadId': 'up_1', 'name': 'Humming'},
  'params': <String, dynamic>{},
  'status': 'done',
  'progress': 100,
  'step': '',
  'outputs': [
    {'id': 'midi', 'label': 'Notes', 'kind': 'midi', 'url': 'http://api.test/m.mid'},
  ],
  'createdAt': '2026-12-01T10:00:00.000Z',
  'updatedAt': '2026-12-01T10:00:00.000Z',
};

const _notes = {
  'bpm': 96,
  'notes': [
    {'midi': 60, 'startMs': 0, 'durMs': 500, 'velocity': 90},
    {'midi': 64, 'startMs': 500, 'durMs': 500, 'velocity': 90},
    {'midi': 67, 'startMs': 1000, 'durMs': 500, 'velocity': 90},
  ],
};

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

http.Response _notFound() => _json({
  'error': {'code': 'not_found', 'message': 'Not found'},
}, 404);

/// The store of the last [_pump].
late AppStore _store;

/// Opens the editor from a page with a button, so it can be left again.
Future<List<http.Request>> _pump(WidgetTester tester, {bool missing = false}) async {
  tester.view.physicalSize = const Size(360, 740);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final seen = <http.Request>[];
  final store = AppStore(
    api: ApiClient(
      baseUrl: 'http://api.test',
      httpClient: MockClient((req) async {
        seen.add(req);
        if (missing) return _notFound();
        final path = req.url.path;
        if (path == '/api/tools/runs/run_1') return _json(_run());
        if (path == '/api/tools/runs/run_1/outputs/midi/notes') {
          return req.method == 'PUT' ? _json(_run()) : _json(_notes);
        }
        return _notFound();
      }),
    ),
  );
  _store = store;
  await tester.pumpWidget(
    AppScope(
      store: store,
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const NotesScreen(runId: 'run_1', output: 'midi'),
                  ),
                ),
                child: const Text('Open notes'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open notes'));
  await tester.pumpAndSettle();
  return seen;
}

PianoRoll _roll(WidgetTester tester) => tester.widget<PianoRoll>(find.byType(PianoRoll));

void main() {
  setUpAll(() => useGoogleFonts = false);

  testWidgets('loads the run and its notes', (tester) async {
    final seen = await _pump(tester);
    expect(
      seen.map((r) => '${r.method} ${r.url.path}'),
      containsAll(['GET /api/tools/runs/run_1', 'GET /api/tools/runs/run_1/outputs/midi/notes']),
    );
    expect(find.text('Humming'), findsOneWidget);
    expect(find.text('96 bpm'), findsOneWidget);
    final roll = _roll(tester);
    expect(roll.state.notes.map((n) => n.midi), [60, 64, 67]);
    expect(roll.state.bpm, 96);
    // Nothing to save yet.
    expect(find.text('Save'), findsNothing);
  });

  testWidgets('an edit can be saved, and is undone with Undo', (tester) async {
    final seen = await _pump(tester);
    _roll(tester).onAction(const SelectAll());
    await tester.pump();
    expect(find.text('3 selected'), findsOneWidget);
    _roll(tester).onAction(const MoveNotes(dMidi: 2));
    await tester.pump();
    expect(_roll(tester).state.notes.map((n) => n.midi), [62, 66, 69]);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final put = seen.lastWhere((r) => r.method == 'PUT');
    expect(put.url.path, '/api/tools/runs/run_1/outputs/midi/notes');
    final body = jsonDecode(put.body) as Map<String, dynamic>;
    expect(body['bpm'], 96);
    expect((body['notes'] as List).map((n) => (n as Map)['midi']), [62, 66, 69]);
    expect(find.text('Saved'), findsOneWidget);
    expect(find.text('Save'), findsNothing);
    // The Tools pages see the saved run.
    expect(ToolsController.of(_store).runById('run_1'), isNotNull);

    await tester.tap(find.byTooltip('Undo'));
    await tester.pump();
    expect(_roll(tester).state.notes.map((n) => n.midi), [60, 64, 67]);
    expect(find.text('Save'), findsOneWidget);
  });

  testWidgets('leaving with unsaved changes asks first', (tester) async {
    await _pump(tester);
    _roll(tester).onAction(const SelectAll());
    _roll(tester).onAction(const RemoveNotes());
    await tester.pump();
    expect(_roll(tester).state.notes, isEmpty);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Leave without saving?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.byType(PianoRoll), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Leave'));
    await tester.pumpAndSettle();
    expect(find.byType(PianoRoll), findsNothing);
    expect(find.text('Open notes'), findsOneWidget);
  });

  testWidgets('fingers on the roll: erase a note, select with a box, seek on the ruler', (tester) async {
    await _pump(tester);
    final rect = tester.getRect(find.byType(PianoRoll));
    // The roll opens centred on the middle pitch (64) and shows C1..C8 at 22 px a row, 120 px a second.
    final gridH = rect.height - 28;
    final scrollY = (108 - 64) * 22 - gridH / 2;
    Offset at(double ms, num midi) =>
        Offset(rect.left + 46 + ms * 0.12, rect.top + 28 + (108 - midi) * 22 - scrollY + 11);

    await tester.tap(find.text('Erase'));
    await tester.pump();
    await tester.tapAt(at(750, 64));
    await tester.pump();
    expect(_roll(tester).state.notes.map((n) => n.midi), [60, 67]);

    await tester.tap(find.text('Select'));
    await tester.pump();
    final g = await tester.startGesture(at(40, 69));
    await tester.pump(const Duration(milliseconds: 700));
    await g.moveTo(at(1450, 58));
    await tester.pump();
    await g.up();
    await tester.pump();
    expect(_roll(tester).state.selected.length, 2);
    expect(find.text('2 selected'), findsOneWidget);

    await tester.tapAt(Offset(rect.left + 46 + 1500 * 0.12, rect.top + 14));
    await tester.pump();
    expect(find.text('0:01'), findsOneWidget);
  });

  testWidgets('notes that are gone say so', (tester) async {
    await _pump(tester, missing: true);
    expect(find.text('Notes not found'), findsOneWidget);
  });
}
