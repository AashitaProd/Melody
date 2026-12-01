import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:songmate/api/api_client.dart';

void main() {
  test('audioVariant posts key + rounded tempo and parses the stem URLs', () async {
    late http.Request seen;
    final api = ApiClient(
      baseUrl: 'http://api.test/',
      httpClient: MockClient((req) async {
        seen = req;
        return http.Response(
          jsonEncode({
            'transpose': -2,
            'tempo': 0.9,
            'audio': {
              'instrumental': '/api/media/songs/s1/a-instrumental.k-2.t90.mp3',
              'maleVocal': '/api/media/songs/s1/a-male.k-2.t90.mp3',
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    final audio = await api.audioVariant('s 1', transpose: -2, tempo: 0.9000000001);
    expect(seen.method, 'POST');
    expect(seen.url.toString(), 'http://api.test/api/songs/s%201/audio/variant');
    expect(jsonDecode(seen.body), {'transpose': -2, 'tempo': 0.9});
    expect(audio.instrumental, '/api/media/songs/s1/a-instrumental.k-2.t90.mp3');
    expect(audio.maleVocal, '/api/media/songs/s1/a-male.k-2.t90.mp3');
    expect(audio.femaleVocal, isNull);
  });

  test('audioVariant surfaces server errors as ApiException', () async {
    final api = ApiClient(
      baseUrl: 'http://api.test',
      httpClient: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'error': {'code': 'variants_unavailable', 'message': 'Not available.'},
          }),
          503,
          headers: {'content-type': 'application/json'},
        ),
      ),
    );
    await expectLater(
      api.audioVariant('s1', transpose: 1, tempo: 1),
      throwsA(isA<ApiException>().having((e) => e.code, 'code', 'variants_unavailable')),
    );
  });
}
