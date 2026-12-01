import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:songmate/api/api_client.dart';
import 'package:songmate/core/core.dart';
import 'package:songmate/state/app_store.dart';

import 'song_fixtures.dart';

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

void main() {
  group('catalog search', () {
    test('GETs /api/catalog/search with the trimmed query and parses the hits', () async {
      late http.Request seen;
      final api = ApiClient(
        baseUrl: 'http://api.test',
        httpClient: MockClient((req) async {
          seen = req;
          return _json([
            {
              'videoId': 'vid1',
              'title': 'Tum Hi Ho',
              'artist': 'Arijit Singh',
              'originalTitle': 'Tum Hi Ho - Aashiqui 2',
              'durationMs': 262000,
              'thumbnailUrl': 'https://i.ytimg.com/vi/vid1/hqdefault.jpg',
            },
            {'videoId': 'vid2', 'title': 'Kesariya'},
          ]);
        }),
      );
      final hits = await api.searchCatalog('  tum hi ho ');
      expect(seen.method, 'GET');
      expect(seen.url.path, '/api/catalog/search');
      expect(seen.url.queryParameters, {'q': 'tum hi ho'});
      expect(hits, hasLength(2));
      expect(hits.first.videoId, 'vid1');
      expect(hits.first.artist, 'Arijit Singh');
      expect(hits.first.durationMs, 262000);
      expect(hits.last.artist, '');
      expect(hits.last.thumbnailUrl, '');
    });

    test('503 catalog_unavailable surfaces as ApiException', () async {
      final api = ApiClient(
        baseUrl: 'http://api.test',
        httpClient: MockClient(
          (_) async => _json({
            'error': {'code': 'catalog_unavailable', 'message': 'Song search is not set up.'},
          }, 503),
        ),
      );
      await expectLater(
        api.searchCatalog('kesariya'),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'catalog_unavailable')),
      );
    });

    test('the store skips queries under 2 characters', () async {
      var calls = 0;
      final store = AppStore(
        api: ApiClient(
          baseUrl: 'http://api.test',
          httpClient: MockClient((_) async {
            calls++;
            return _json([]);
          }),
        ),
      );
      expect(await store.searchCatalog(' a '), isEmpty);
      expect(calls, 0);
      await store.searchCatalog('ab');
      expect(calls, 1);
    });
  });

  group('catalog import', () {
    test('POSTs the videoId and parses the generating song and job id', () async {
      late http.Request seen;
      final api = ApiClient(
        baseUrl: 'http://api.test',
        httpClient: MockClient((req) async {
          seen = req;
          return _json({'song': songJson(status: 'generating'), 'jobId': 'job-9'}, 201);
        }),
      );
      final r = await api.importCatalogSong('vid1');
      expect(seen.method, 'POST');
      expect(seen.url.path, '/api/catalog/songs');
      expect(jsonDecode(seen.body), {'videoId': 'vid1'});
      expect(r.jobId, 'job-9');
      expect(r.song.status, SongStatus.generating);
      expect(r.song.source, SongSource.catalog);
      expect(r.song.catalog?.videoId, 'vid1');
    });

    test('the store keeps the imported song and finds it by video id', () async {
      final store = AppStore(
        api: ApiClient(
          baseUrl: 'http://api.test',
          httpClient: MockClient((_) async => _json({'song': songJson(status: 'generating'), 'jobId': 'j'}, 201)),
        ),
      );
      expect(store.catalogSongFor('vid1'), isNull);
      await store.importCatalogSong('vid1');
      expect(store.catalogSongFor('vid1')?.id, 's1');
      expect(store.catalogSongFor('other'), isNull);
    });
  });

  group('lyric suggestions', () {
    test('POSTs the idea and parses the suggestions', () async {
      late http.Request seen;
      final api = ApiClient(
        baseUrl: 'http://api.test',
        httpClient: MockClient((req) async {
          seen = req;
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
        }),
      );
      final list = await api.suggestLyrics(
        thoughts: 'Monsoon evening',
        mood: Mood.romantic,
        genre: Genre.bollywood,
        language: Language.hinglish,
        isDuet: true,
        count: 9,
      );
      expect(seen.method, 'POST');
      expect(seen.url.path, '/api/songs/suggest');
      expect(jsonDecode(seen.body), {
        'thoughts': 'Monsoon evening',
        'mood': 'romantic',
        'genre': 'bollywood',
        'language': 'hinglish',
        'isDuet': true,
        'count': 5, // clamped to 4..5
      });
      expect(list.map((s) => s.title), ['Baarish', 'Chai']);
      expect(list.first.lines.first.part, Part.male);
      expect(list.first.lines.last.section, SectionKind.chorus);
    });
  });
}
