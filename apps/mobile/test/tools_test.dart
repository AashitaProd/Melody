import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:songmate/api/api_client.dart';
import 'package:songmate/core/core.dart';
import 'package:songmate/state/app_store.dart';
import 'package:songmate/state/tools_controller.dart';
import 'package:songmate/ui/screens/tools/tool_run_screen.dart';
import 'package:songmate/ui/screens/tools/tool_screen.dart';
import 'package:songmate/ui/screens/tools/tools_screen.dart';
import 'package:songmate/ui/theme.dart';
import 'package:songmate/ui/widgets/common.dart' show ChoicePill;
import 'package:songmate/ui/widgets/tools/tool_widgets.dart';

import 'song_fixtures.dart';

const _runA = 'run-00000000-0000-4000-8000-00000000000a';
const _runB = 'run-00000000-0000-4000-8000-00000000000b';
const _runC = 'run-00000000-0000-4000-8000-00000000000c';

Map<String, dynamic> _run({
  String id = _runA,
  String tool = 'master',
  Map<String, dynamic> source = const {'kind': 'song', 'songId': 's1', 'name': 'Tum Hi Ho'},
  String status = 'done',
  int progress = 100,
  String step = 'Done',
  List<Map<String, dynamic>> outputs = const [],
  Map<String, dynamic>? info,
  String? songId,
  String? error,
}) => {
  'id': id,
  'tool': tool,
  'source': source,
  'params': {'preset': 'balanced', 'loudness': 'streaming'},
  'status': status,
  'progress': progress,
  'step': step,
  'outputs': outputs,
  'info': ?info,
  'songId': ?songId,
  'error': ?error,
  'createdAt': '2026-12-01T10:00:00.000Z',
  'updatedAt': '2026-12-01T10:01:00.000Z',
};

const _masterOut = {
  'id': 'master',
  'label': 'Mastered',
  'kind': 'audio',
  'url': '/api/media/tools/a/master.flac',
  'durationMs': 262000,
};

const _masterInfo = {
  'before': {'lufs': -18.24, 'peakDb': -3.1, 'range': 6.2},
  'after': {'lufs': -14.02, 'peakDb': -1.0, 'range': 5.1},
};

const _toolsInfo = {
  'tools': [
    {'id': 'master', 'available': true},
    {'id': 'stems', 'available': true},
    {'id': 'singer', 'available': false, 'reason': 'The voice changer is resting.'},
    {'id': 'future-tool', 'available': true},
  ],
  'voices': [
    {'id': 'aria', 'name': 'Aria', 'description': 'Bright pop voice', 'url': '/api/media/voices/aria.mp3'},
  ],
  'fourStems': false,
};

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

http.Response _notFound() => _json({
  'error': {'code': 'not_found', 'message': 'Not found'},
}, 404);

/// A fake server: answers the tools, songs and runs routes from the maps.
class _Server {
  _Server({List<Map<String, dynamic>>? runs, List<Map<String, dynamic>>? songs})
    : runs = runs ?? [],
      songs = songs ?? [];

  final List<Map<String, dynamic>> runs;
  final List<Map<String, dynamic>> songs;
  final List<http.Request> seen = [];

  /// What `POST /api/tools/runs` answers with.
  Map<String, dynamic>? started;

  late final api = ApiClient(
    baseUrl: 'http://api.test',
    httpClient: MockClient((req) async {
      seen.add(req);
      final path = req.url.path;
      if (req.method == 'GET' && path == '/api/tools') return _json(_toolsInfo);
      if (req.method == 'GET' && path == '/api/songs') return _json(songs);
      if (req.method == 'GET' && path == '/api/tools/runs') return _json({'runs': runs});
      if (req.method == 'POST' && path == '/api/tools/runs') {
        final run = started!;
        runs.insert(0, run);
        return _json(run, 202);
      }
      if (path.startsWith('/api/tools/runs/')) {
        final id = Uri.decodeComponent(path.substring('/api/tools/runs/'.length));
        final i = runs.indexWhere((r) => r['id'] == id);
        if (i < 0) return _notFound();
        if (req.method == 'DELETE') {
          runs.removeAt(i);
          return http.Response('', 204);
        }
        return _json(runs[i]);
      }
      return _notFound();
    }),
  );
}

Future<AppStore> _pump(WidgetTester tester, _Server server, Widget home) async {
  tester.view.physicalSize = const Size(1200, 3200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final store = AppStore(api: server.api);
  await store.loadSongs();
  // As in the app: the store is above the navigator, so pushed pages see it.
  await tester.pumpWidget(
    AppScope(
      store: store,
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(body: home),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return store;
}

String _resolve(String s) => 'http://api.test$s';

void main() {
  setUpAll(() => useGoogleFonts = false);

  group('models', () {
    test('ToolRun reads every field and its source', () {
      final run = ToolRun.fromJson(
        _run(
          outputs: [
            _masterOut,
            {'id': 'midi', 'label': 'Notes', 'kind': 'midi', 'url': '/m.mid'},
          ],
          info: _masterInfo,
        ),
      );
      expect(run.id, _runA);
      expect(run.tool, ToolId.master);
      expect(run.status, ToolRunStatus.done);
      expect(run.status.finished, isTrue);
      expect(run.source, const ToolSongSource('s1'));
      expect(run.source.name, 'Tum Hi Ho');
      expect(run.outputs.map((o) => o.id), ['master', 'midi']);
      expect(run.outputs.first.isAudio, isTrue);
      expect(run.outputs.first.durationMs, 262000);
      expect(run.outputs.last.isMidi, isTrue);
      final m = MasterInfo.tryParse(run.info)!;
      expect(m.before.lufs, closeTo(-18.24, 1e-9));
      expect(m.after.peakDb, -1.0);
    });

    test('a run source made from a run or an upload round-trips', () {
      final r = ToolSource.fromJson({'kind': 'run', 'runId': _runB, 'output': 'vocals'});
      expect(r, const ToolRunSource(_runB, 'vocals'));
      expect(r.toJson(), {'kind': 'run', 'runId': _runB, 'output': 'vocals'});
      final u = ToolSource.fromJson({'kind': 'upload', 'uploadId': 'u1', 'name': 'Demo'});
      expect(u.toJson(), {'kind': 'upload', 'uploadId': 'u1', 'name': 'Demo'});
      expect(ToolRunStatus.parse('running').active, isTrue);
      expect(ToolRunStatus.parse('weird'), ToolRunStatus.failed);
    });

    test('ToolsInfo skips unknown tools and resolves sample addresses', () {
      final info = ToolsInfo.fromJson(_toolsInfo, _resolve);
      expect(info.tools.map((t) => t.id), [ToolId.master, ToolId.stems, ToolId.singer]);
      expect(info.status(ToolId.singer)!.available, isFalse);
      expect(info.status(ToolId.singer)!.reason, 'The voice changer is resting.');
      expect(info.status(ToolId.midi), isNull);
      expect(info.voices.single.url, 'http://api.test/api/media/voices/aria.mp3');
      expect(info.fourStems, isFalse);
    });

    test('MasterInfo needs both measurements', () {
      expect(MasterInfo.tryParse(null), isNull);
      expect(
        MasterInfo.tryParse({
          'before': {'lufs': -10, 'peakDb': 0},
        }),
        isNull,
      );
    });

    test('file helpers', () {
      expect(audioTypeFor('Take 1.M4A'), 'audio/mp4');
      expect(audioTypeFor('notes.txt'), isNull);
      expect(audioTypeFor('noending'), isNull);
      expect(baseName('Demo take.wav'), 'Demo take');
      expect(safeFileName('a/b: "c"?'), 'a b c');
      expect(safeFileName('///'), 'Melody');
      expect(isWholeSong(ToolId.master, 'master'), isTrue);
      expect(isWholeSong(ToolId.singer, 'full'), isTrue);
      expect(isWholeSong(ToolId.singer, 'vocals'), isFalse);
      expect(isWholeSong(ToolId.stems, 'vocals'), isFalse);
    });
  });

  group('sources', () {
    final ready = Song.fromJson(songJson(id: 's1', title: 'Tum Hi Ho', audio: {'full': '/api/media/s1.mp3'}));
    final silent = Song.fromJson(songJson(id: 's2', title: 'No sound yet'));
    final draft = Song.fromJson(songJson(id: 's3', status: 'draft', audio: {'full': '/x.mp3'}));
    final stems = ToolRun.fromJson(
      _run(
        id: _runA,
        tool: 'stems',
        outputs: [
          {'id': 'vocals', 'label': 'Vocals', 'kind': 'audio', 'url': '/v.flac', 'durationMs': 1000},
          {'id': 'music', 'label': 'Music', 'kind': 'audio', 'url': '/m.flac'},
        ],
      ),
    );
    // Made from the vocals above, so it comes from the same song.
    final notes = ToolRun.fromJson(
      _run(
        id: _runB,
        tool: 'midi',
        source: {'kind': 'run', 'runId': _runA, 'output': 'vocals', 'name': 'Tum Hi Ho (Vocals)'},
        outputs: [
          {'id': 'midi', 'label': 'Notes', 'kind': 'midi', 'url': '/n.mid'},
        ],
      ),
    );
    final working = ToolRun.fromJson(_run(id: _runC, status: 'running', progress: 40, outputs: [_masterOut]));

    test('finished songs with sound, and the sound files of finished runs', () {
      final c = buildSourceChoices([ready, silent, draft], [stems, notes, working], resolve: _resolve);
      expect(c.songs.map((s) => s.name), ['Tum Hi Ho']);
      expect(c.songs.single.url, 'http://api.test/api/media/s1.mp3');
      expect(c.songs.single.durationMs, 262000);
      expect(c.results.map((s) => s.name), ['Tum Hi Ho (Vocals)', 'Tum Hi Ho (Music)']);
      expect(c.results.map((s) => s.source), [
        const ToolRunSource(_runA, 'vocals'),
        const ToolRunSource(_runA, 'music'),
      ]);
      expect(c.results.first.url, 'http://api.test/v.flac');
      expect(c.results.first.song?.id, 's1');
      expect(c.results.last.durationMs, 0);
      expect(c.find(const ToolSongSource('s1'))?.name, 'Tum Hi Ho');
      expect(c.find(const ToolRunSource(_runC, 'master')), isNull);
    });

    test('the song a run started from is found through the runs in between', () {
      expect(originSong(notes, [stems, notes], [ready])?.id, 's1');
      expect(originSong(notes, [notes], [ready]), isNull);
      final upload = ToolRun.fromJson(_run(source: {'kind': 'upload', 'uploadId': 'u1'}));
      expect(originSong(upload, [upload], [ready]), isNull);
      expect(resultName(upload, 'Mastered'), 'My recording (Mastered)');
    });
  });

  group('ToolsController', () {
    test('loads, adds a started run first and drops a deleted one', () async {
      final server = _Server(runs: [_run()]);
      final tools = ToolsController(server.api);
      await Future.wait([tools.loadInfo(), tools.loadRuns()]);
      expect(tools.info!.status(ToolId.master)!.available, isTrue);
      expect(tools.runs!.single.id, _runA);
      expect(tools.anyActive, isFalse);

      server.started = _run(id: _runB, tool: 'stems', status: 'queued', progress: 0, step: 'Waiting');
      final run = await tools.start(ToolId.stems, const ToolSongSource('s1'), {'parts': 2});
      final body = jsonDecode(server.seen.last.body) as Map<String, dynamic>;
      expect(body, {
        'tool': 'stems',
        'source': {'kind': 'song', 'songId': 's1'},
        'params': {'parts': 2},
      });
      expect(run.status.active, isTrue);
      expect(tools.runs!.map((r) => r.id), [_runB, _runA]);
      expect(tools.anyActive, isTrue);

      await tools.delete(_runB);
      expect(tools.runs!.map((r) => r.id), [_runA]);
      // Gone already is fine.
      await tools.delete(_runB);
    });

    test('one per store', () {
      final store = AppStore(api: _Server().api);
      expect(identical(ToolsController.of(store), ToolsController.of(store)), isTrue);
    });
  });

  group('ToolsScreen', () {
    testWidgets('lists the tools, says why one is off, and shows the results', (tester) async {
      final server = _Server(
        runs: [
          _run(outputs: [_masterOut]),
          _run(id: _runB, tool: 'stems', status: 'failed', error: 'Too short'),
        ],
      );
      await _pump(tester, server, const ToolsScreen());
      expect(find.text('Tools'), findsOneWidget);
      expect(find.text('Final polish'), findsWidgets);
      expect(find.text('Even, clear and as loud as other songs'), findsOneWidget);
      // Unavailable: the reason replaces the short line.
      expect(find.text('Change singer'), findsOneWidget);
      expect(find.text('The voice changer is resting.'), findsOneWidget);
      expect(find.text('The same song in another voice'), findsNothing);

      expect(find.text('Your results'), findsOneWidget);
      expect(find.byType(ToolRunRow), findsNWidgets(2));
      expect(find.textContaining("Didn't work"), findsOneWidget);

      // Tapping an unavailable tool does nothing; an available one opens it.
      await tester.tap(find.text('Change singer'));
      await tester.pumpAndSettle();
      expect(find.byType(ToolScreen), findsNothing);
      await tester.tap(find.text('Split vocals and music').first);
      await tester.pumpAndSettle();
      expect(find.byType(ToolScreen), findsOneWidget);
      expect(find.text('Get the singing and the music as separate files.'), findsOneWidget);
    });

    testWidgets('empty and error states', (tester) async {
      await _pump(tester, _Server(), const ToolsScreen());
      expect(find.text('Nothing yet'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());

      final broken = ApiClient(
        baseUrl: 'http://api.test',
        httpClient: MockClient(
          (_) async => _json({
            'error': {'code': 'internal', 'message': 'Broken'},
          }, 500),
        ),
      );
      tester.view.physicalSize = const Size(1200, 3200);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        AppScope(
          store: AppStore(api: broken),
          child: MaterialApp(
            theme: buildTheme(Brightness.light),
            home: const Scaffold(body: ToolsScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text("Couldn't load your results"), findsOneWidget);
      expect(find.text('Broken'), findsWidgets);
    });

    testWidgets('a working result shows its step and is checked again', (tester) async {
      ToolsScreen.pollEvery = const Duration(seconds: 1);
      addTearDown(() => ToolsScreen.pollEvery = const Duration(seconds: 4));
      final server = _Server(
        runs: [_run(status: 'running', progress: 40, step: 'Measuring loudness')],
      );
      tester.view.physicalSize = const Size(1200, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        AppScope(
          store: AppStore(api: server.api),
          child: MaterialApp(
            theme: buildTheme(Brightness.light),
            home: const Scaffold(body: ToolsScreen()),
          ),
        ),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.textContaining('Measuring loudness · 40%'), findsOneWidget);
      final before = server.seen.where((r) => r.url.path == '/api/tools/runs').length;
      server.runs[0] = _run(outputs: [_masterOut]);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 50));
      expect(server.seen.where((r) => r.url.path == '/api/tools/runs').length, before + 1);
      await tester.pumpAndSettle();
      expect(find.textContaining('Measuring loudness'), findsNothing);
      // Nothing works any more: no more checks.
      await tester.pump(const Duration(seconds: 3));
      expect(server.seen.where((r) => r.url.path == '/api/tools/runs').length, before + 1);
    });
  });

  group('ToolScreen and ToolRunScreen', () {
    testWidgets('picks a song, polishes it and shows the result', (tester) async {
      final server = _Server(
        songs: [
          songJson(id: 's1', title: 'Tum Hi Ho', audio: {'full': '/api/media/s1.mp3'}),
        ],
      );
      server.started = _run(outputs: [_masterOut], info: _masterInfo);
      await _pump(tester, server, const ToolScreen(tool: ToolId.master));
      expect(find.text('Polish'), findsOneWidget);
      // Nothing chosen: the form isn't there yet.
      expect(find.text('Balanced'), findsNothing);
      await tester.tap(find.text('Tum Hi Ho'));
      await tester.pumpAndSettle();
      expect(find.text('Change'), findsOneWidget);
      await tester.tap(find.text('Punchy'));
      await tester.tap(find.text('Loud'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Polish'));
      await tester.pumpAndSettle();

      final post = server.seen.firstWhere((r) => r.method == 'POST');
      expect(jsonDecode(post.body), {
        'tool': 'master',
        'source': {'kind': 'song', 'songId': 's1', 'name': 'Tum Hi Ho'},
        'params': {'preset': 'punchy', 'loudness': 'loud'},
      });
      expect(find.byType(ToolRunScreen), findsOneWidget);
      expect(find.text('Mastered'), findsOneWidget);
      expect(find.text('−18.2 LUFS'), findsOneWidget);
      expect(find.text('−14.0 LUFS'), findsOneWidget);
      expect(find.text('MP3'), findsOneWidget);
      expect(find.text('FLAC'), findsOneWidget);

      // Another tool can work on this result; "Save as a song" is offered for a whole song.
      await tester.tap(find.text('Use it in another tool'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ChoicePill, 'Save as a song'), findsOneWidget);
      expect(find.widgetWithText(ChoicePill, 'Remix'), findsOneWidget);
      expect(find.widgetWithText(ChoicePill, 'Final polish'), findsNothing);
      await tester.tap(find.text('Turn into notes'));
      await tester.pumpAndSettle();
      expect(find.text('Tum Hi Ho (Mastered)'), findsWidgets);
      expect(find.text('The sung melody'), findsOneWidget);
    });

    testWidgets('a guest is asked to sign in before using a recording', (tester) async {
      await _pump(tester, _Server(), const ToolScreen(tool: ToolId.stems));
      expect(find.text('No finished songs yet. Create one, or use a recording.'), findsOneWidget);
      await tester.tap(find.text('My recording'));
      await tester.pumpAndSettle();
      expect(find.text('Sign in to use your own recordings.'), findsOneWidget);
    });

    testWidgets('a source that is gone says so', (tester) async {
      await _pump(tester, _Server(), const ToolScreen(tool: ToolId.remix, source: ToolSongSource('gone')));
      expect(find.text('That song or result is no longer there. Pick another one.'), findsOneWidget);
    });

    testWidgets('a failed run explains and offers to try again', (tester) async {
      final server = _Server(
        runs: [_run(status: 'failed', error: 'The audio was too quiet.')],
      );
      await _pump(tester, server, const ToolRunScreen(runId: _runA));
      expect(find.text('The audio was too quiet.'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('Delete result'), findsOneWidget);
    });

    testWidgets('a note result opens the note editor; a saved song can be opened', (tester) async {
      final server = _Server(
        runs: [
          _run(
            tool: 'song',
            songId: 's9',
            info: {'notes': 42, 'edited': true},
            outputs: [
              {'id': 'midi', 'label': 'Notes', 'kind': 'midi', 'url': '/n.mid'},
            ],
          ),
        ],
      );
      await _pump(tester, server, const ToolRunScreen(runId: _runA));
      expect(find.text('It is in your songs on Sing now.'), findsOneWidget);
      expect(find.text('Open the song'), findsOneWidget);
      expect(find.text('42 notes, edited'), findsOneWidget);
      expect(find.text('Listen and edit'), findsOneWidget);
      expect(find.text('MIDI file'), findsOneWidget);
    });

    testWidgets('a missing run says it is not found; deleting goes back', (tester) async {
      final server = _Server(
        runs: [
          _run(outputs: [_masterOut]),
        ],
      );
      await _pump(tester, server, const ToolRunScreen(runId: _runB));
      expect(find.text('Result not found'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());

      final store = await _pump(tester, server, const Text('home'));
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      nav.push(MaterialPageRoute<void>(builder: (_) => const ToolRunScreen(runId: _runA)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete result'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.byType(ToolRunScreen), findsNothing);
      expect(server.runs, isEmpty);
      expect(ToolsController.of(store).runs, isEmpty);
    });
  });
}
