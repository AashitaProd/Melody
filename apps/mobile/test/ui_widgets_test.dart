import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:songmate/api/api_client.dart';
import 'package:songmate/api/kv_store.dart';
import 'package:songmate/core/core.dart';
import 'package:songmate/state/app_store.dart';
import 'package:songmate/ui/screens/generating_screen.dart';
import 'package:songmate/ui/screens/shell.dart';
import 'package:songmate/ui/tabs.dart';
import 'package:songmate/ui/theme.dart';
import 'package:songmate/ui/widgets/common.dart';
import 'package:songmate/ui/widgets/song_rows.dart';

Song _song({
  String title = 'Monsoon Letters',
  SongSource source = SongSource.ai,
  CatalogInfo? catalog,
  bool ownVoice = false,
  bool isDuet = false,
}) => Song(
  id: 's1',
  title: title,
  thoughts: '',
  mood: Mood.values.first,
  genre: Genre.values.first,
  language: Language.english,
  bpm: 92,
  key: 'G major',
  durationMs: 180000,
  isDuet: isDuet,
  source: source,
  catalog: catalog,
  ownVoice: ownVoice,
  createdAt: '2026-11-30T10:00:00Z',
  coverGradient: const ['#FF4F81', '#9B6BFF'],
  lines: const [],
  status: SongStatus.ready,
);

const _catalog = CatalogInfo(
  videoId: 'abc',
  artist: 'Lata Mangeshkar',
  originalTitle: 'Lag Jaa Gale (Official)',
  thumbnailUrl: 'https://img.example/abc.jpg',
);

Widget _app(Widget child, {Brightness brightness = Brightness.light, AppStore? store}) {
  final app = MaterialApp(
    theme: buildTheme(brightness),
    home: Scaffold(body: child),
  );
  return store == null ? app : AppScope(store: store, child: app);
}

AppStore _offlineStore() => AppStore(
  api: ApiClient(baseUrl: 'http://api.test', httpClient: MockClient((_) async => http.Response('null', 401))),
  storage: MemoryKeyValueStore(),
);

void main() {
  setUpAll(() => useGoogleFonts = false);

  group('songSubtitle', () {
    test('a found song shows its artist', () {
      expect(songSubtitle(_song(source: SongSource.catalog, catalog: _catalog)), 'Lata Mangeshkar');
    });

    test('a new song shows its style', () {
      final s = _song();
      expect(songSubtitle(s), styleLabel(s));
    });

    test('a found song without an artist falls back to its style', () {
      const noArtist = CatalogInfo(videoId: 'x', artist: '', originalTitle: '', thumbnailUrl: '');
      final s = _song(source: SongSource.catalog, catalog: noArtist);
      expect(songSubtitle(s), styleLabel(s));
    });
  });

  group('SongCover', () {
    testWidgets('a found song loads its thumbnail over the colour tile', (tester) async {
      await tester.pumpWidget(
        _app(
          SongCover(
            song: _song(source: SongSource.catalog, catalog: _catalog),
            size: 80,
          ),
        ),
      );
      final image = tester.widget<Image>(find.byType(Image));
      expect((image.image as NetworkImage).url, _catalog.thumbnailUrl);
      // Until the first frame arrives the colour tile (with the initial) shows.
      expect(find.text('M'), findsOneWidget);
    });

    testWidgets('a new song draws the colour tile only', (tester) async {
      await tester.pumpWidget(_app(SongCover(song: _song(), size: 80)));
      expect(find.byType(Image), findsNothing);
      expect(find.text('M'), findsOneWidget);
    });
  });

  group('SongRow', () {
    testWidgets('shows the artist and the own-voice label', (tester) async {
      await tester.pumpWidget(
        _app(
          SongRow(
            song: _song(source: SongSource.catalog, catalog: _catalog, ownVoice: true),
            onTap: () {},
          ),
        ),
      );
      expect(find.text('Monsoon Letters'), findsOneWidget);
      expect(find.text('Lata Mangeshkar'), findsOneWidget);
      expect(find.text('In your voice'), findsOneWidget);
    });

    testWidgets('renders in dark mode too', (tester) async {
      await tester.pumpWidget(
        _app(
          SongRow(song: _song(isDuet: true), onTap: () {}),
          brightness: Brightness.dark,
        ),
      );
      expect(find.textContaining('Duet'), findsOneWidget);
      expect(find.text('In your voice'), findsNothing);
    });
  });

  group('generation steps', () {
    List<String> titles(Song s) => generationSteps(s).map((e) => e.$2).toList();

    test('a new song is composed, voiced and split', () {
      expect(titles(_song()), ['Composing music', 'Recording AI voices', 'Splitting parts']);
    });

    test('a found song is downloaded, then split', () {
      expect(titles(_song(source: SongSource.catalog, catalog: _catalog)), ['Downloading the song', 'Splitting parts']);
    });

    test('own-voice songs end by singing it in your voice', () {
      expect(titles(_song(ownVoice: true)).last, 'Singing it in your voice');
    });

    test('step index follows the job order, even for unlisted steps', () {
      final found = generationSteps(_song(source: SongSource.catalog, catalog: _catalog));
      expect(generationStepIndex(found, JobStep.downloading), 0);
      expect(generationStepIndex(found, JobStep.splittingParts), 1);
      expect(generationStepIndex(found, JobStep.done), 2);
      final mine = generationSteps(_song(ownVoice: true));
      expect(generationStepIndex(mine, JobStep.convertingVoice), 3);
    });
  });

  group('MainShell', () {
    testWidgets('has Home, Sing, Create, Tools and Profile tabs, no Library or Coach', (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final store = _offlineStore();
      await tester.pumpWidget(
        AppScope(
          store: store,
          child: MaterialApp(theme: buildTheme(Brightness.light), home: const MainShell()),
        ),
      );
      await tester.pump();
      for (final label in ['Home', 'Sing', 'Create', 'Tools', 'Profile']) {
        expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
      }
      expect(find.bySemanticsLabel('Coach'), findsNothing);
      expect(find.bySemanticsLabel('Library'), findsNothing);

      await tester.tap(find.bySemanticsLabel('Sing'));
      await tester.pump();
      expect(store.tab, AppTab.search);
      await tester.tap(find.bySemanticsLabel('Profile'));
      await tester.pump();
      expect(store.tab, AppTab.profile);
    });
  });
}
